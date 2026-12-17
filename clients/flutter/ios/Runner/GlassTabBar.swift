import Flutter
import UIKit

/// The app's tab bar as a real UITabBarController, shown in Flutter as a
/// platform view ("vpnhub/tabbar"). Built with the iOS 26 SDK, UIKit draws
/// it in Liquid Glass. Flutter keeps the pages; this view only reports
/// which tab was chosen and how tall the bar is.
final class GlassTabBarFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    GlassTabBarView(frame: frame, viewId: viewId, args: args, messenger: messenger)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

/// Hosts the controller's view and joins it to the window's view
/// controller once on screen.
private final class TabHostView: UIView {
  var onLayout: (() -> Void)?
  var onWindow: ((UIWindow?) -> Void)?

  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    onWindow?(window)
  }
}

final class GlassTabBarView: NSObject, FlutterPlatformView, UITabBarControllerDelegate {
  private let host: TabHostView
  private let tabs = UITabBarController()
  private let channel: FlutterMethodChannel
  private var reported: CGFloat = 0

  init(frame: CGRect, viewId: Int64, args: Any?, messenger: FlutterBinaryMessenger) {
    host = TabHostView(frame: frame)
    channel = FlutterMethodChannel(name: "vpnhub/tabbar/\(viewId)", binaryMessenger: messenger)
    super.init()

    let params = args as? [String: Any] ?? [:]
    let items = params["items"] as? [[String: Any]] ?? []
    tabs.viewControllers = items.enumerated().map { i, item in
      let page = UIViewController()
      page.view.backgroundColor = .clear
      let symbol = item["symbol"] as? String ?? "circle"
      let selected = item["selectedSymbol"] as? String ?? symbol
      page.tabBarItem = UITabBarItem(
        title: item["title"] as? String,
        image: UIImage(systemName: symbol),
        selectedImage: UIImage(systemName: selected))
      page.tabBarItem.tag = i
      return page
    }
    let index = params["index"] as? Int ?? 0
    if index >= 0 && index < items.count { tabs.selectedIndex = index }
    tabs.delegate = self
    // Follows the phone's light / dark mode, like the Flutter side.
    // Selected tab: navy in light mode, light navy in dark mode.
    tabs.tabBar.tintColor = UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.639, green: 0.722, blue: 0.941, alpha: 1)
        : UIColor(red: 0.106, green: 0.176, blue: 0.357, alpha: 1)
    }
    if #available(iOS 17.0, *) {
      // Keep the bar at the bottom on iPad too (not the top tab strip).
      tabs.traitOverrides.horizontalSizeClass = .compact
    }
    tabs.view.backgroundColor = .clear
    tabs.view.frame = host.bounds
    tabs.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    host.backgroundColor = .clear
    host.addSubview(tabs.view)

    host.onLayout = { [weak self] in self?.reportHeight() }
    host.onWindow = { [weak self] window in self?.attach(to: window) }
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "select", let i = call.arguments as? Int, let self, i >= 0,
        i < (self.tabs.viewControllers?.count ?? 0)
      {
        self.tabs.selectedIndex = i
      }
      result(nil)
    }
  }

  func view() -> UIView { host }

  func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
    channel.invokeMethod("select", arguments: tabBarController.selectedIndex)
  }

  private func attach(to window: UIWindow?) {
    if let root = window?.rootViewController, tabs.parent == nil {
      root.addChild(tabs)
      tabs.didMove(toParent: root)
    } else if window == nil, tabs.parent != nil {
      tabs.willMove(toParent: nil)
      tabs.removeFromParent()
    }
  }

  private func reportHeight() {
    tabs.view.layoutIfNeeded()
    let bar = tabs.tabBar.frame
    guard bar.height > 0 else { return }
    // Everything from the top of the bar to the bottom of the view.
    let h = max(bar.height, host.bounds.height - bar.minY)
    if abs(h - reported) > 0.5 {
      reported = h
      channel.invokeMethod("height", arguments: Double(h))
    }
  }
}
