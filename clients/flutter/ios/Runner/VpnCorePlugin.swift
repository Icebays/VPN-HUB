#if os(macOS)
import AppKit
import FlutterMacOS
#else
import Flutter
import UIKit
#endif
import Network
import NetworkExtension

/// Bridges the Dart `vpnhub/core` channels to NETunnelProviderManager.
/// The profile is written into the App Group container, where the
/// PacketTunnel extension reads it (also on on-demand restarts). Shared
/// with the Mac app for TestFlight (macos/scripts/setup_packet_tunnel.rb).
final class VpnCorePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  static var appGroup: String {
    Bundle.main.object(forInfoDictionaryKey: "VPNHubAppGroup") as? String ?? "group.com.icebays.vpnhub"
  }

  static var tunnelBundleId: String {
    (Bundle.main.bundleIdentifier ?? "com.icebays.vpnhub") + ".PacketTunnel"
  }

  private var manager: NETunnelProviderManager?
  private var sink: FlutterEventSink?
  private var observer: NSObjectProtocol?
  /// The tunnel was up since the last start.
  private var cameUp = true

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = VpnCorePlugin()
    #if os(macOS)
    let messenger = registrar.messenger
    #else
    let messenger = registrar.messenger()
    #endif
    let methods = FlutterMethodChannel(name: "vpnhub/core", binaryMessenger: messenger)
    registrar.addMethodCallDelegate(instance, channel: methods)
    let events = FlutterEventChannel(name: "vpnhub/core/status", binaryMessenger: messenger)
    events.setStreamHandler(instance)
    instance.observe()
    instance.loadManager { _ in }
  }

  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      guard let args = call.arguments as? [String: Any], let config = args["config"] as? String else {
        result(FlutterError(code: "bad_args", message: "missing config", details: nil))
        return
      }
      start(config: config, result: result)
    case "stop":
      loadManager { m in
        self.keepUp(false, m) {
          let s = m?.connection.status ?? .disconnected
          m?.connection.stopVPNTunnel()
          // Already down (e.g. after an older pause): iOS sends no change,
          // so say it here, or the app waits for "stopped" for ever.
          if s == .disconnected || s == .invalid { self.sink?("stopped") }
          result(nil)
        }
      }
    case "pause":
      let until = (call.arguments as? [String: Any])?["until"] as? NSNumber
      pause(until: until?.doubleValue ?? 0, result: result)
    case "status":
      loadManager { m in
        result(Self.statusName(m?.connection.status ?? .disconnected))
      }
    case "deaths":
      result(Self.takeDeaths())
    case "directTrace":
      DirectTrace.ask { body in DispatchQueue.main.async { result(body) } }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - FlutterStreamHandler

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  // MARK: - Tunnel

  private func start(config: String, result: @escaping FlutterResult) {
    guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroup) else {
      result(FlutterError(code: "app_group", message: "App Group \(Self.appGroup) 未設定", details: nil))
      return
    }
    do {
      try config.write(to: dir.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)
    } catch {
      result(FlutterError(code: "write", message: error.localizedDescription, details: nil))
      return
    }

    loadManager { existing in
      let m = existing ?? NETunnelProviderManager()
      let proto = NETunnelProviderProtocol()
      proto.providerBundleIdentifier = Self.tunnelBundleId
      proto.serverAddress = "VPN-HUB"
      m.protocolConfiguration = proto
      m.localizedDescription = "VPN-HUB"
      m.isEnabled = true
      // Connected until the person disconnects: iOS starts the tunnel
      // again when it died, and after a restart of the phone.
      m.onDemandRules = [NEOnDemandRuleConnect()]
      m.isOnDemandEnabled = true
      let before = m.connection.status
      self.cameUp = before == .connected
      m.saveToPreferences { error in
        if let error {
          DispatchQueue.main.async {
            result(FlutterError(code: "denied", message: "需要允許加入 VPN 設定：\(error.localizedDescription)", details: nil))
          }
          return
        }
        // A saved manager must be reloaded before it can be started.
        m.loadFromPreferences { _ in
          DispatchQueue.main.async {
            self.manager = m
            do {
              if m.connection.status == .connected, let session = m.connection as? NETunnelProviderSession {
                // New profile: the extension swaps the core and keeps the tunnel up.
                try session.sendProviderMessage("reload".data(using: .utf8)!) { reply in
                  DispatchQueue.main.async {
                    if let reply, String(data: reply, encoding: .utf8) == "ok" {
                      self.sink?("connected")
                    } else {
                      self.restart(m)
                    }
                  }
                }
              } else if before == .connecting || before == .reasserting {
                self.restart(m)
              } else {
                try m.connection.startVPNTunnel()
              }
              result(nil)
            } catch {
              result(FlutterError(code: "start", message: error.localizedDescription, details: nil))
            }
          }
        }
      }
    }
  }

  /// Keeps the tunnel up and sends everything direct until [until] (ms
  /// since 1970; 0: until the app resumes). See PacketTunnelProvider.
  private func pause(until: Double, result: @escaping FlutterResult) {
    loadManager { m in
      guard let m, m.connection.status == .connected, let session = m.connection as? NETunnelProviderSession else {
        result(FlutterError(code: "not_connected", message: "VPN 未連接", details: nil))
        return
      }
      do {
        try session.sendProviderMessage("pause:\(Int64(until))".data(using: .utf8)!) { reply in
          DispatchQueue.main.async {
            let text = reply.flatMap { String(data: $0, encoding: .utf8) } ?? "error:沒有回應"
            if text == "ok" {
              self.sink?("paused")
              result(nil)
            } else {
              result(FlutterError(code: "pause", message: String(text.dropFirst(6)), details: nil))
            }
          }
        }
      } catch {
        result(FlutterError(code: "pause", message: error.localizedDescription, details: nil))
      }
    }
  }

  /// Stops the tunnel, waits until it is really down, then starts it again
  /// (starting while it is still stopping fails and leaves the VPN off).
  private func restart(_ m: NETunnelProviderManager, attempt: Int = 0) {
    if attempt == 0 {
      // Off meanwhile, or iOS starts it again before it is down.
      keepUp(false, m) {
        m.connection.stopVPNTunnel()
        self.restart(m, attempt: 1)
      }
      return
    }
    let s = m.connection.status
    if s == .disconnected || s == .invalid || attempt >= 50 {
      keepUp(true, m) {
        do {
          try m.connection.startVPNTunnel()
        } catch {
          self.sink?("error:" + error.localizedDescription)
        }
      }
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
      self?.restart(m, attempt: attempt + 1)
    }
  }

  /// Whether iOS keeps the tunnel up by itself (Connect On Demand).
  private func keepUp(_ on: Bool, _ m: NETunnelProviderManager?, _ done: @escaping () -> Void) {
    guard let m, m.isOnDemandEnabled != on else { return done() }
    m.isOnDemandEnabled = on
    m.saveToPreferences { _ in
      // A saved manager must be reloaded before it can be started.
      m.loadFromPreferences { _ in DispatchQueue.main.async(execute: done) }
    }
  }

  /// What the tunnel noted about runs that ended on their own (see
  /// TunnelDiary), told once.
  private static func takeDeaths() -> String? {
    guard let file = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appendingPathComponent("deaths.json"),
      let text = try? String(contentsOf: file, encoding: .utf8)
    else { return nil }
    try? FileManager.default.removeItem(at: file)
    return text
  }

  private func loadManager(_ done: @escaping (NETunnelProviderManager?) -> Void) {
    NETunnelProviderManager.loadAllFromPreferences { managers, _ in
      DispatchQueue.main.async {
        let m = managers?.first {
          ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == Self.tunnelBundleId
        }
        if let m { self.manager = m }
        done(m)
      }
    }
  }

  private func observe() {
    observer = NotificationCenter.default.addObserver(
      forName: .NEVPNStatusDidChange, object: nil, queue: .main
    ) { [weak self] note in
      guard let self, let conn = note.object as? NEVPNConnection else { return }
      if let mine = self.manager?.connection, mine !== conn { return }
      let status = conn.status
      if status == .connected { self.cameUp = true }
      if status == .disconnected, #available(iOS 16.0, *) {
        conn.fetchLastDisconnectError { error in
          DispatchQueue.main.async {
            if let error = error as NSError? {
              // One that never came up is not tried for ever.
              if !self.cameUp { self.keepUp(false, self.manager) {} }
              // iOS's own words say nothing ("an internal error occurred").
              let system = error.domain.hasPrefix("NEVPNConnectionError") || error.domain.hasPrefix("NEAgentError")
              self.sink?("error:" + (system ? "\(self.cameUp ? "system" : "start"):\(error.code)" : error.localizedDescription))
            } else {
              self.sink?("stopped")
            }
          }
        }
        return
      }
      self.sink?(Self.statusName(status))
    }
  }

  /// Whether the tunnel is paused: PacketTunnelProvider keeps pause.json
  /// while it sends everything direct.
  private static var isPaused: Bool {
    guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup),
      let data = try? Data(contentsOf: dir.appendingPathComponent("pause.json")),
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return false }
    let until = (json["until"] as? NSNumber)?.doubleValue ?? 0
    return until == 0 || until / 1000 > Date().timeIntervalSince1970
  }

  private static func statusName(_ s: NEVPNStatus) -> String {
    switch s {
    case .connecting, .reasserting: return "connecting"
    case .connected: return isPaused ? "paused" : "connected"
    case .disconnecting: return "stopping"
    default: return "stopped"
    }
  }
}

/// Asks Cloudflare's trace what this network's own address is. While the
/// VPN is up, the app's traffic goes through the tunnel like any other
/// app's, so this connection keeps off it (a tunnel is of type "other").
enum DirectTrace {
  static func ask(_ done: @escaping (String?) -> Void) {
    // The second needs no DNS, which may only answer inside the tunnel.
    ask("www.cloudflare.com", name: "www.cloudflare.com") { body in
      if let body { done(body) } else { ask("1.1.1.1", name: "one.one.one.one", done) }
    }
  }

  private static func ask(_ host: String, name: String, _ done: @escaping (String?) -> Void) {
    let queue = DispatchQueue(label: "vpnhub.trace")
    let tls = NWProtocolTLS.Options()
    sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, name)
    let how = NWParameters(tls: tls)
    how.prohibitedInterfaceTypes = [.other, .loopback]
    let link = NWConnection(host: NWEndpoint.Host(host), port: 443, using: how)
    var got = Data()
    var over = false
    func finish(_ body: String?) {
      if over { return }
      over = true
      link.cancel()
      done(body)
    }
    func read() {
      link.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, end, error in
        if let data { got.append(data) }
        if end || error != nil || got.count > 65_536 {
          let text = String(decoding: got, as: UTF8.self)
          finish(text.hasPrefix("HTTP/1.1 200") ? text : nil)
        } else {
          read()
        }
      }
    }
    link.stateUpdateHandler = { state in
      switch state {
      case .ready:
        let ask = "GET /cdn-cgi/trace HTTP/1.1\r\nHost: \(name)\r\nUser-Agent: vpnhub-app/1.0\r\nConnection: close\r\n\r\n"
        link.send(content: Data(ask.utf8), completion: .contentProcessed { error in
          if error != nil { finish(nil) } else { read() }
        })
      case .failed, .cancelled:
        finish(nil)
      default:
        break
      }
    }
    link.start(queue: queue)
    queue.asyncAfter(deadline: .now() + 5) { finish(nil) }
  }
}
