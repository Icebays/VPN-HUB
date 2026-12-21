import Foundation
import HevSocks5Tunnel
import NetworkExtension
import Vpnhubcore

/// Runs sing-box (Vpnhubcore, local SOCKS inbound) and hev-socks5-tunnel,
/// which moves packets between the utun device and that SOCKS port.
///
/// A pause keeps the tunnel up and runs the core with a config that sends
/// everything direct (as Surfshark does), so iOS keeps the VPN on, the
/// app can disconnect or resume at any time, and the pause ends here at
/// its time even with the app closed. The app reads `pause.json` in the
/// App Group to know the tunnel is paused.
final class PacketTunnelProvider: NEPacketTunnelProvider {
  private var tunnelThread: Thread?
  private let mtu = 1500
  private var resumeTimer: DispatchSourceTimer?
  private let queue = DispatchQueue(label: "vpnhub.pause")

  private var appGroup: String {
    Bundle.main.object(forInfoDictionaryKey: "VPNHubAppGroup") as? String ?? "group.com.icebays.vpnhub"
  }

  override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
    guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
      completionHandler(Self.error("App Group \(appGroup) 未設定"))
      return
    }
    guard let config = try? String(contentsOf: dir.appendingPathComponent("config.json"), encoding: .utf8) else {
      completionHandler(Self.error("沒有設定檔，請先在 App 內匯入訂閱"))
      return
    }
    let port = Self.mixedPort(config)
    // A fresh start is never paused.
    try? FileManager.default.removeItem(at: dir.appendingPathComponent("pause.json"))

    var err: NSError?
    if !VpnhubcoreStart(config, dir.appendingPathComponent("core").path, &err) {
      completionHandler(Self.error("核心啟動失敗：\(err?.localizedDescription ?? "unknown")"))
      return
    }

    let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
    let v4 = NEIPv4Settings(addresses: ["172.19.0.1"], subnetMasks: ["255.255.255.252"])
    v4.includedRoutes = [NEIPv4Route.default()]
    settings.ipv4Settings = v4
    let v6 = NEIPv6Settings(addresses: ["fdfe:dcba:9876::1"], networkPrefixLengths: [126])
    v6.includedRoutes = [NEIPv6Route.default()]
    settings.ipv6Settings = v6
    // Any address routed into the tunnel works: sing-box hijacks DNS.
    let dns = NEDNSSettings(servers: ["172.19.0.2"])
    dns.matchDomains = [""]
    settings.dnsSettings = dns
    settings.mtu = NSNumber(value: mtu)

    setTunnelNetworkSettings(settings) { [weak self] error in
      guard let self else { return }
      if let error {
        var e: NSError?
        VpnhubcoreStop(&e)
        completionHandler(error)
        return
      }
      let fd = VpnhubcoreTunnelFD()
      if fd < 0 {
        var e: NSError?
        VpnhubcoreStop(&e)
        completionHandler(Self.error("找不到 utun 介面"))
        return
      }
      self.startTunnel(fd: fd, port: port)
      completionHandler(nil)
    }
  }

  override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
    resumeTimer?.cancel()
    resumeTimer = nil
    if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
      try? FileManager.default.removeItem(at: dir.appendingPathComponent("pause.json"))
    }
    hev_socks5_tunnel_quit()
    tunnelThread = nil
    var err: NSError?
    VpnhubcoreStop(&err)
    completionHandler()
  }

  /// Messages from the app:
  /// - "reload": it saved a new profile (ports rotated, or the end of a
  ///   pause). Swap the core and keep the tunnel, so the VPN does not go down.
  /// - "pause:<ms>": go direct until that time (ms since 1970; 0: until
  ///   the app says "reload").
  override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)? = nil) {
    let msg = String(data: messageData, encoding: .utf8) ?? ""
    queue.async {
      let reply: String
      if msg == "reload" {
        reply = self.resume()
      } else if msg.hasPrefix("pause:") {
        reply = self.pause(until: Double(msg.dropFirst(6)) ?? 0)
      } else {
        reply = "error:unknown message"
      }
      completionHandler?(reply.data(using: .utf8))
    }
  }

  /// Runs the core with the saved profile again; ends a pause.
  private func resume() -> String {
    resumeTimer?.cancel()
    resumeTimer = nil
    guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup),
      let config = try? String(contentsOf: dir.appendingPathComponent("config.json"), encoding: .utf8)
    else { return "error:沒有設定檔" }
    try? FileManager.default.removeItem(at: dir.appendingPathComponent("pause.json"))
    return swap(to: config, dir: dir)
  }

  private func pause(until ms: Double) -> String {
    guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup),
      let config = try? String(contentsOf: dir.appendingPathComponent("config.json"), encoding: .utf8),
      let direct = Self.directConfig(config)
    else { return "error:沒有設定檔" }
    let state = try? JSONSerialization.data(withJSONObject: ["until": ms])
    try? state?.write(to: dir.appendingPathComponent("pause.json"), options: .atomic)
    let reply = swap(to: direct, dir: dir)
    if reply != "ok" {
      try? FileManager.default.removeItem(at: dir.appendingPathComponent("pause.json"))
      _ = swap(to: config, dir: dir)
      return reply
    }
    resumeTimer?.cancel()
    resumeTimer = nil
    if ms > 0 {
      let t = DispatchSource.makeTimerSource(queue: queue)
      t.schedule(deadline: .now() + max(ms / 1000 - Date().timeIntervalSince1970, 0))
      t.setEventHandler { [weak self] in _ = self?.resume() }
      t.resume()
      resumeTimer = t
    }
    return "ok"
  }

  private func swap(to config: String, dir: URL) -> String {
    var err: NSError?
    VpnhubcoreStop(&err)
    var startErr: NSError?
    if VpnhubcoreStart(config, dir.appendingPathComponent("core").path, &startErr) {
      return "ok"
    }
    return "error:\(startErr?.localizedDescription ?? "unknown")"
  }

  /// The profile with every connection sent direct: same inbound (the
  /// SOCKS port hev-socks5-tunnel uses), DNS by the system, no proxies.
  static func directConfig(_ config: String) -> String? {
    guard let data = config.data(using: .utf8),
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    var out: [String: Any] = [
      "log": json["log"] ?? ["level": "warn"],
      "inbounds": json["inbounds"] ?? [],
      "dns": ["servers": [["type": "local", "tag": "system"]], "final": "system"],
      "outbounds": [["type": "direct", "tag": "direct"]],
      "route": [
        "rules": [["action": "sniff"], ["protocol": "dns", "action": "hijack-dns"]],
        "final": "direct",
        "default_domain_resolver": "system",
      ],
    ]
    // Keep the local controller the app reads traffic from.
    if let exp = json["experimental"] as? [String: Any], let api = exp["clash_api"] {
      out["experimental"] = ["clash_api": api]
    }
    guard let bytes = try? JSONSerialization.data(withJSONObject: out) else { return nil }
    return String(data: bytes, encoding: .utf8)
  }

  private func startTunnel(fd: Int32, port: Int) {
    // Small task stacks keep the extension under the iOS memory limit.
    let yaml = """
      tunnel:
        mtu: \(mtu)
      socks5:
        port: \(port)
        address: 127.0.0.1
        udp: 'udp'
      misc:
        task-stack-size: 24576
        log-level: warn
      """
    let thread = Thread {
      let bytes = Array(yaml.utf8)
      _ = bytes.withUnsafeBufferPointer { buf in
        hev_socks5_tunnel_main_from_str(buf.baseAddress, UInt32(buf.count), fd)
      }
    }
    thread.name = "hev-socks5-tunnel"
    thread.start()
    tunnelThread = thread
  }

  private static func mixedPort(_ config: String) -> Int {
    guard let data = config.data(using: .utf8),
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let inbounds = json["inbounds"] as? [[String: Any]]
    else { return 2080 }
    for ib in inbounds where (ib["type"] as? String) == "mixed" || (ib["type"] as? String) == "socks" {
      if let p = ib["listen_port"] as? Int { return p }
    }
    return 2080
  }

  private static func error(_ msg: String) -> NSError {
    NSError(domain: "VPNHub", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])
  }
}
