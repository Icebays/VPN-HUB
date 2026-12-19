import SwiftUI
#if os(macOS)
import AppKit
#endif

/// The whole app: give it an [AppModel] over the Dart backend (or the demo).
public struct VPNHubRoot: View {
    @ObservedObject var model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        content
            .tint(Color.brand)
            .environment(\.locale, appLocale)
            .environmentObject(model)
            .overlay(alignment: .top) { ToastView().environmentObject(model) }
            .onOpenURL { model.open($0) }
    }

    @ViewBuilder
    private var content: some View {
        #if os(iOS)
        // A tab bar on compact width; on regular width (iPhone Duo open,
        // iPad) the system can show the tabs as a sidebar.
        if #available(iOS 18.0, *) {
            tabs.tabViewStyle(.sidebarAdaptable)
        } else {
            tabs
        }
        #else
        MacMenu()
        #endif
    }

    #if os(iOS)
    private var tabs: some View {
        TabView(selection: $model.tab) {
            HomeView()
                .tabItem { Label(AppTab.home.title, systemImage: AppTab.home.symbol) }
                .tag(AppTab.home)
            NavigationStack { ProfilesView() }
                .tabItem { Label(AppTab.profiles.title, systemImage: AppTab.profiles.symbol) }
                .tag(AppTab.profiles)
            NavigationStack { RouterTab() }
                .tabItem { Label(AppTab.router.title, systemImage: AppTab.router.symbol) }
                .tag(AppTab.router)
            NavigationStack { SettingsView() }
                .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.symbol) }
                .tag(AppTab.settings)
        }
    }
    #endif
}

/// The menu bar icon (Mac): the shield follows the state.
public struct VPNHubMenuIcon: View {
    @ObservedObject var model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        let p = model.state.phase
        Image(systemName: p == .on || p == .routerPaused ? "checkmark.shield.fill" : p == .paused ? "pause.circle" : p == .connecting || p == .stopping ? "shield.lefthalf.filled" : "shield")
            .accessibilityLabel("VPN-HUB：\(p.title)")
    }
}

#if os(macOS)
/// Mac: a small window under the menu bar icon, like other VPN apps. The
/// page on top, the four sections and a menu (quit) at the bottom.
struct MacMenu: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.tab {
                case .home: HomeView()
                case .profiles: page(.profiles) { ProfilesView() }
                case .router: page(.router) { RouterTab() }
                case .settings: page(.settings) { SettingsView() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack(spacing: 2) {
                ForEach(AppTab.allCases) { t in
                    Button {
                        model.tab = t
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: t.symbol).font(.system(size: 15, weight: .medium))
                            Text(t.title).font(.caption2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .foregroundStyle(model.tab == t ? Color.brand : Color.secondary)
                        .background(model.tab == t ? Color.brand.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Menu {
                    Button("結束 VPN-HUB") { NSApp.terminate(nil) }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 15))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .padding(.horizontal, 6)
                .help("更多")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .frame(width: 380, height: 640)
    }

    private func page<V: View>(_ t: AppTab, @ViewBuilder _ content: () -> V) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(t.title).font(.title3.weight(.bold))
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 4)
            content()
        }
    }
}
#endif

enum AppTab: String, CaseIterable, Identifiable {
    case home, profiles, router, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "連接"
        case .profiles: "訂閱"
        case .router: "路由器"
        case .settings: "設定"
        }
    }

    var symbol: String {
        switch self {
        case .home: "shield.lefthalf.filled"
        case .profiles: "server.rack"
        case .router: "wifi.router"
        case .settings: "gearshape"
        }
    }
}

/// The result of the last action, for a few seconds at the top.
struct ToastView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            if let t = model.toast {
                HStack(spacing: 8) {
                    Image(systemName: t.error ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(t.error ? Color.red : Color.green)
                    Text(t.text).font(.subheadline.weight(.medium)).lineLimit(3)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .glassBackground(Capsule())
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                .padding(.horizontal, 24)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { model.toast = nil }
                .task(id: t.id) {
                    try? await Task.sleep(nanoseconds: t.error ? 4_000_000_000 : 2_500_000_000)
                    if model.toast?.id == t.id { model.toast = nil }
                }
                .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: model.toast)
    }
}
