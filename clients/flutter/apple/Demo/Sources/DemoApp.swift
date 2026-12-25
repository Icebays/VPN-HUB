import SwiftUI
import VPNHubUI
#if os(macOS)
import AppKit
#endif

/// The SwiftUI app over sample data, for screenshots in CI:
///   -status stopped|connecting|connected  -tab home|profiles|manage|settings
///   -VPNHubDetent small|medium|large  (iPhone sheet)
///   -windowFile /path  (macOS: writes the window number, for screencapture)
///   -dark YES  (macOS: dark appearance)
///   -server s1  (opens that server's page in 管理)
///   -user u1  (with -server: opens that user's page)
///   -router r1  (a paired router, its page open in 管理)
///   -lateMe YES  (the device's location arrives after 4 s, far away)
///   -hop YES  (Multi Hop on, with an exit in Seoul)
///   -opening 1.3  (that second of the opening animation, standing still)
///   -VPNHubSheet lines|exits|hosts  (opens that picker on the home screen)
@main
struct DemoApp: App {
    @StateObject private var model: AppModel

    init() {
        let d = UserDefaults.standard
        let map = Bundle.main.url(forResource: "world", withExtension: "bin")
        let backend = DemoBackend(status: d.string(forKey: "status") ?? "stopped", map: map, lateMe: d.bool(forKey: "lateMe"), hop: d.bool(forKey: "hop"), paired: d.string(forKey: "router") != nil)
        let model = AppModel(backend: backend, demo: true)
        model.show(tab: d.string(forKey: "tab") ?? "home")
        if let server = d.string(forKey: "server") {
            if d.bool(forKey: "certificate") { model.show(certificate: server) } else if let user = d.string(forKey: "user") { model.show(user: user, server: server) } else { model.show(server: server) }
        }
        if let router = d.string(forKey: "router") { model.show(router: router) }
        _model = StateObject(wrappedValue: model)
    }

    var body: some Scene {
        #if os(iOS)
        WindowGroup {
            VPNHubRoot(model: model)
        }
        #else
        // The real app shows this in a menu bar window; a plain window
        // of the same size is easier to capture.
        WindowGroup {
            VPNHubRoot(model: model)
                .background(WindowNumber())
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        #endif
    }
}

#if os(macOS)
private struct WindowNumber: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard let w = v.window, let path = UserDefaults.standard.string(forKey: "windowFile") else { return }
            if UserDefaults.standard.bool(forKey: "dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
            // Like the menu bar window: no close, minimise or zoom buttons.
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                w.standardWindowButton(kind)?.isHidden = true
            }
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            w.center()
            try? "\(w.windowNumber)".write(toFile: path, atomically: true, encoding: .utf8)
        }
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {}
}
#endif
