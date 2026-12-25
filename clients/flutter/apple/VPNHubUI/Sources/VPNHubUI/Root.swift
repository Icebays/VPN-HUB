import SwiftUI
#if os(macOS)
import AppKit
#endif

/// The whole app: give it an [AppModel] over the Dart backend (or the demo).
public struct VPNHubRoot: View {
    @ObservedObject var model: AppModel
    #if os(iOS)
    @State private var opening: Bool
    /// Demo: -opening 1.3 shows that second of the opening animation.
    private let still = UserDefaults.standard.string(forKey: "opening").flatMap(Double.init)
    #endif

    public init(model: AppModel) {
        self.model = model
        #if os(iOS)
        _opening = State(initialValue: !model.demo || UserDefaults.standard.string(forKey: "opening") != nil)
        #endif
    }

    public var body: some View {
        content
            // Texts are read while building: a new language builds all of it again.
            .id(model.state.lang)
            #if os(iOS)
            .tint(Color.brand)
            #endif
            .environment(\.locale, appLocale)
            .environmentObject(model)
            .overlay(alignment: .top) { ToastView().environmentObject(model) }
            #if os(iOS)
            .overlay {
                if opening { LaunchAnimation(still: model.demo ? still : nil) { opening = false } }
            }
            #endif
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
            NavigationStack { ManageTab() }
                .tabItem { Label(AppTab.manage.title, systemImage: AppTab.manage.symbol) }
                .tag(AppTab.manage)
            NavigationStack { SettingsView() }
                .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.symbol) }
                .tag(AppTab.settings)
        }
    }
    #endif
}

extension AppModel {
    public var statusText: String { "VPN-HUB：\(state.phase.title)" }
}

#if os(macOS)
/// Mac: a small window under the menu bar icon, like other VPN apps. The
/// page on top, the four sections and a menu (quit) at the bottom.
struct MacMenu: View {
    @EnvironmentObject var model: AppModel
    @Namespace private var tabs

    var body: some View {
        Group {
            switch model.tab {
            case .home: HomeView()
            case .profiles: page(.profiles) { ProfilesView() }
            case .manage: page(.manage) { NavigationStack { ManageTab() } }
            case .settings: page(.settings) { NavigationStack { SettingsView() } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // macOS 26 draws large controls (segments, buttons, switches) as
        // Liquid Glass capsules; the small default ones stay flat. The
        // system accent colours them, as in Apple's own apps.
        .controlSize(.large)
        // The tab bar floats on the page, in glass, as on iOS 26; pages
        // scroll under it.
        .safeAreaInset(edge: .bottom, spacing: 0) { tabBar }
        .frame(width: 380, height: 640)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(AppTab.allCases) { t in
                let on = model.tab == t
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { model.tab = t }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: t.symbol).font(.system(size: 15, weight: .semibold))
                        Text(t.title).font(.system(size: 10, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(on ? Color.brand : Color.primary)
                    .background {
                        if on {
                            Capsule()
                                .fill(Color.brand.opacity(0.16))
                                .matchedGeometryEffect(id: "selected", in: tabs)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Menu {
                Button(L("結束 VPN-HUB")) { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.trailing, 4)
            .help(L("更多"))
        }
        .padding(4)
        .glassBackground(Capsule())
        .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .padding(.top, 4)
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
    case home, profiles, manage, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: L("連接")
        case .profiles: L("訂閱")
        case .manage: L("管理")
        case .settings: L("設定")
        }
    }

    var symbol: String {
        switch self {
        case .home: "shield.lefthalf.filled"
        case .profiles: "server.rack"
        case .manage: "slider.horizontal.3"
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
