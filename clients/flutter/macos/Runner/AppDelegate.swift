import Cocoa
import Combine
import FlutterMacOS
import SwiftUI
import VPNHubUI

/// The app, in AppKit like other VPN apps on the Mac: an icon in the menu
/// bar (NSStatusItem) that opens a small window (NSPopover) with the
/// screens of apple/VPNHubUI; no Dock icon. The Dart logic runs in a
/// Flutter engine without a view (lib/native_bridge.dart).
@main
enum VPNHubMain {
  @MainActor
  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }
}

@MainActor
class AppDelegate: FlutterAppDelegate {
  lazy var engine: FlutterEngine = {
    let e = FlutterEngine(name: "vpnhub", project: nil, allowHeadlessExecution: true)
    e.run(withEntrypoint: "nativeMain")
    RegisterGeneratedPlugins(registry: e)
    // TestFlight: the VPN is a system extension, as on the iPhone
    // (macos/scripts/setup_packet_tunnel.rb). The DMG runs sing-box itself.
    #if PACKET_TUNNEL
    VpnCorePlugin.register(with: e.registrar(forPlugin: "VpnCorePlugin"))
    #endif
    return e
  }()

  lazy var model = AppModel(backend: FlutterBackend(messenger: engine.binaryMessenger))

  private var statusItem: NSStatusItem?
  private let popover = NSPopover()
  private var clickMonitor: Any?
  private var resignObserver: NSObjectProtocol?
  private var changes: AnyCancellable?

  override func applicationDidFinishLaunching(_ notification: Notification) {
    // Start the Dart side now, not when the window is first opened.
    _ = model

    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.target = self
    item.button?.action = #selector(clicked(_:))
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    statusItem = item
    refreshIcon()
    // The icon follows the connection.
    changes = model.objectWillChange.sink { [weak self] _ in
      // objectWillChange: the new state is there on the next turn.
      Task { @MainActor in self?.refreshIcon() }
    }

    let host = NSHostingController(rootView: VPNHubRoot(model: model))
    host.view.frame = NSRect(x: 0, y: 0, width: 380, height: 640)
    popover.contentViewController = host
    popover.contentSize = NSSize(width: 380, height: 640)
    // Closed by us (below), not by any click outside it: its sheets
    // (sign in, add user) are windows of their own.
    popover.behavior = .applicationDefined
    popover.animates = true
  }

  private func refreshIcon() {
    guard let button = statusItem?.button else { return }
    button.image = model.statusImage
    button.toolTip = model.statusText
  }

  @objc private func clicked(_ sender: NSStatusBarButton) {
    if NSApp.currentEvent?.type == .rightMouseUp {
      showMenu()
    } else if popover.isShown {
      close()
    } else {
      open()
    }
  }

  private func open() {
    guard let button = statusItem?.button else { return }
    NSApp.activate(ignoringOtherApps: true)
    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    popover.contentViewController?.view.window?.makeKey()
    // Close on a click in another app, or when the app is left.
    clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
      Task { @MainActor in self?.close() }
    }
    resignObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.close() }
    }
  }

  private func close() {
    popover.performClose(nil)
    if let m = clickMonitor { NSEvent.removeMonitor(m) }
    if let o = resignObserver { NotificationCenter.default.removeObserver(o) }
    clickMonitor = nil
    resignObserver = nil
  }

  private func showMenu() {
    let menu = NSMenu()
    menu.addItem(withTitle: L("打開 VPN-HUB"), action: #selector(openFromMenu), keyEquivalent: "").target = self
    menu.addItem(.separator())
    menu.addItem(withTitle: L("結束 VPN-HUB"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    statusItem?.menu = menu
    statusItem?.button?.performClick(nil)
    statusItem?.menu = nil
  }

  @objc private func openFromMenu() { open() }

  override func application(_ application: NSApplication, open urls: [URL]) {
    urls.forEach { model.open($0) }
    if !popover.isShown { open() }
  }

  // It lives in the menu bar: closing a window does not quit it.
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
    if let e = reply as? FlutterError { throw BackendError(e.message ?? e.code, code: e.code, details: e.details as? String) }
    if (reply as? NSObject) === FlutterMethodNotImplemented { throw BackendError(L("不支援：\(method)")) }
    if let d = reply as? FlutterStandardTypedData { return d.data }
    return reply
  }
}
