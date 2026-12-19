import Cocoa
import FlutterMacOS
import SwiftUI
import VPNHubUI

/// The app: SwiftUI screens (apple/VPNHubUI) over the Dart logic, which runs
/// in a Flutter engine without a view (lib/native_bridge.dart).
@main
struct VPNHubApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

  // Like other VPN apps on the Mac: an icon in the menu bar that opens a
  // small window; no Dock icon (LSUIElement).
  var body: some Scene {
    MenuBarExtra {
      VPNHubRoot(model: delegate.model)
    } label: {
      VPNHubMenuIcon(model: delegate.model)
    }
    .menuBarExtraStyle(.window)
  }
}

@MainActor
class AppDelegate: FlutterAppDelegate {
  lazy var engine: FlutterEngine = {
    let e = FlutterEngine(name: "vpnhub", project: nil, allowHeadlessExecution: true)
    e.run(withEntrypoint: "nativeMain")
    RegisterGeneratedPlugins(registry: e)
    return e
  }()

  lazy var model = AppModel(backend: FlutterBackend(messenger: engine.binaryMessenger))

  override func applicationDidFinishLaunching(_ notification: Notification) {
    // Start the Dart side now, not when the menu is first opened.
    _ = model
  }

  override func application(_ application: NSApplication, open urls: [URL]) {
    urls.forEach { model.open($0) }
  }

  // It lives in the menu bar: closing its window does not quit it.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

/// The `vpnhub/app` channel to lib/native_bridge.dart.
final class FlutterBackend: Backend {
  var onState: (([String: Any]) -> Void)?
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "vpnhub/app", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "state", let s = call.arguments as? [String: Any] {
        self?.onState?(s)
      }
      result(nil)
    }
  }

  func call(_ method: String, _ args: [String: Any]?) async throws -> Any? {
    let reply: Any? = await withCheckedContinuation { done in
      channel.invokeMethod(method, arguments: args) { done.resume(returning: $0) }
    }
    if let e = reply as? FlutterError { throw BackendError(e.message ?? e.code) }
    if (reply as? NSObject) === FlutterMethodNotImplemented { throw BackendError("不支援：\(method)") }
    if let d = reply as? FlutterStandardTypedData { return d.data }
    return reply
  }
}
