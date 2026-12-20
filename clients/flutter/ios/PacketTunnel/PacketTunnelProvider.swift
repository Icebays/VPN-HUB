import Foundation
import HevSocks5Tunnel
import NetworkExtension
import Vpnhubcore

/// Runs sing-box (Vpnhubcore, local SOCKS inbound) and hev-socks5-tunnel,
/// which moves packets between the utun device and that SOCKS port.
final class PacketTunnelProvider: NEPacketTunnelProvider {
  private var tunnelThread: Thread?
  private let mtu = 1500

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
    hev_socks5_tunnel_quit()
    tunnelThread = nil
    var err: NSError?
    VpnhubcoreStop(&err)
    completionHandler()
  }

  /// "reload": the app saved a new profile (ports rotated...). Swap the
  /// core and keep the tunnel, so the VPN does not go down.
  override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)? = nil) {
    guard String(data: messageData, encoding: .utf8) == "reload" else {
      completionHandler?(nil)
      return
    }
    guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup),
      let config = try? String(contentsOf: dir.appendingPathComponent("config.json"), encoding: .utf8)
    else {
      completionHandler?("error:沒有設定檔".data(using: .utf8))
      return
    }
    var err: NSError?
    VpnhubcoreStop(&err)
    var startErr: NSError?
    if VpnhubcoreStart(config, dir.appendingPathComponent("core").path, &startErr) {
      completionHandler?("ok".data(using: .utf8))
    } else {
      completionHandler?("error:\(startErr?.localizedDescription ?? "unknown")".data(using: .utf8))
    }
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
