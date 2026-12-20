import Flutter
import NetworkExtension
import UIKit

/// Bridges the Dart `vpnhub/core` channels to NETunnelProviderManager.
/// The profile is written into the App Group container, where the
/// PacketTunnel extension reads it (also on on-demand restarts).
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

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = VpnCorePlugin()
    let methods = FlutterMethodChannel(name: "vpnhub/core", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: methods)
    let events = FlutterEventChannel(name: "vpnhub/core/status", binaryMessenger: registrar.messenger())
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
        m?.connection.stopVPNTunnel()
        result(nil)
      }
    case "status":
      loadManager { m in
        result(Self.statusName(m?.connection.status ?? .disconnected))
      }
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
              } else if m.connection.status == .connecting || m.connection.status == .reasserting {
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

  /// Stops the tunnel, waits until it is really down, then starts it again
  /// (starting while it is still stopping fails and leaves the VPN off).
  private func restart(_ m: NETunnelProviderManager, attempt: Int = 0) {
    if attempt == 0 { m.connection.stopVPNTunnel() }
    let s = m.connection.status
    if s == .disconnected || s == .invalid || attempt >= 50 {
      do {
        try m.connection.startVPNTunnel()
      } catch {
        sink?("error:" + error.localizedDescription)
      }
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
      self?.restart(m, attempt: attempt + 1)
    }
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
      if status == .disconnected, #available(iOS 16.0, *) {
        conn.fetchLastDisconnectError { error in
          DispatchQueue.main.async {
            if let error {
              self.sink?("error:" + error.localizedDescription)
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

  private static func statusName(_ s: NEVPNStatus) -> String {
    switch s {
    case .connecting, .reasserting: return "connecting"
    case .connected: return "connected"
    case .disconnecting: return "stopping"
    default: return "stopped"
    }
  }
}
