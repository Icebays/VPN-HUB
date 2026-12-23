import Flutter
import SwiftUI
import UIKit
import VPNHubUI

/// The app: SwiftUI screens (apple/VPNHubUI) over the Dart logic, which runs
/// in a Flutter engine without a view (lib/native_bridge.dart).
@main
struct VPNHubApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

  var body: some Scene {
    WindowGroup {
      VPNHubRoot(model: delegate.model)
    }
  }
}

@MainActor
@objc class AppDelegate: FlutterAppDelegate {
  lazy var engine: FlutterEngine = {
    let e = FlutterEngine(name: "vpnhub", project: nil, allowHeadlessExecution: true)
    e.run(withEntrypoint: "nativeMain")
    GeneratedPluginRegistrant.register(with: e)
    if let registrar = e.registrar(forPlugin: "VpnCorePlugin") {
      VpnCorePlugin.register(with: registrar)
    }
    return e
  }()

  lazy var model = AppModel(backend: FlutterBackend(messenger: engine.binaryMessenger))

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    _ = model
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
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
    if let e = reply as? FlutterError { throw BackendError(e.message ?? e.code, code: e.code, details: e.details as? String) }
    if (reply as? NSObject) === FlutterMethodNotImplemented { throw BackendError(L("不支援：\(method)")) }
    if let d = reply as? FlutterStandardTypedData { return d.data }
    return reply
  }
}
