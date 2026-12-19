import SwiftUI

/// The whole app: give it an [AppModel] over the Dart backend (or the demo).
public struct VPNHubRoot: View {
    @ObservedObject var model: AppModel
    @State private var tab: AppTab

    public init(model: AppModel, tab: String? = nil) {
        self.model = model
        _tab = State(initialValue: AppTab(rawValue: tab ?? "") ?? .home)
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
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("連接", systemImage: "shield.lefthalf.filled") }
                .tag(AppTab.home)
            NavigationStack { ProfilesView() }
                .tabItem { Label("訂閱", systemImage: "server.rack") }
                .tag(AppTab.profiles)
            NavigationStack { SettingsView() }
                .tabItem { Label("設定", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        #else
        NavigationSplitView {
            List(AppTab.allCases, selection: Binding(get: { tab }, set: { if let t = $0 { tab = t } })) { t in
                Label(t.title, systemImage: t.symbol).tag(t)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            switch tab {
            case .home: HomeView()
            case .profiles: NavigationStack { ProfilesView() }
            case .settings: NavigationStack { SettingsView() }
            }
        }
        .frame(minWidth: 880, minHeight: 600)
        #endif
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case home, profiles, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "連接"
        case .profiles: "訂閱"
        case .settings: "設定"
        }
    }

    var symbol: String {
        switch self {
        case .home: "shield.lefthalf.filled"
        case .profiles: "server.rack"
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
