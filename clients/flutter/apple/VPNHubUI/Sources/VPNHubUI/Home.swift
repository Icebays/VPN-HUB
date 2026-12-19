import SwiftUI

/// The map with every host on it, the device's rough location, and the
/// line to the host in use. Tapping a host picks it; tapping the one in
/// use opens the line picker.
struct MapLayer: View {
    @EnvironmentObject var model: AppModel
    var insets: EdgeInsets
    @Binding var sheet: PanelSheet?

    var body: some View {
        let s = model.state
        let made = Self.pins(s)
        let groups = made.1
        FlatMapView(
            world: model.world,
            pins: made.0,
            selected: s.activeId,
            me: s.me,
            phase: s.phase == .on ? .on : s.phase == .connecting ? .connecting : .idle,
            insets: insets
        ) { id in
            tapFeedback()
            if (groups[id]?.count ?? 0) > 1 {
                sheet = .hosts
            } else if id == s.activeId {
                sheet = .lines
            } else {
                model.select(profile: id)
            }
        }
    }

    /// Hosts at the same place share one pin, named after the one in use.
    static func pins(_ s: AppState) -> ([MapPin], [String: [ProfileItem]]) {
        var order: [String] = []
        var byPlace: [String: [ProfileItem]] = [:]
        for p in s.profiles {
            guard let at = p.at else { continue }
            let key = String(format: "%.1f,%.1f", at.lon, at.lat)
            if byPlace[key] == nil { order.append(key) }
            byPlace[key, default: []].append(p)
        }
        var pins: [MapPin] = []
        var groups: [String: [ProfileItem]] = [:]
        for key in order {
            let list = byPlace[key]!
            let lead = list.first { $0.id == s.activeId } ?? list[0]
            groups[lead.id] = list
            pins.append(MapPin(id: lead.id, at: lead.at!, label: list.count == 1 ? lead.name : "\(lead.name) +\(list.count - 1)"))
        }
        return (pins, groups)
    }
}

/// Where traffic is seen from: the device's country while off, the host's
/// once connected.
struct PlaceChip: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let s = model.state
        let phase = s.phase
        let text: String? = phase == .on
            ? s.active?.place.map { "經\($0)連線" }
            : s.mePlace.map { "你在\($0)" }
        if let text {
            Label {
                Text(text).font(.subheadline.weight(.semibold))
            } icon: {
                Image(systemName: phase.symbol).foregroundStyle(phase.tone)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .glassBackground(Capsule())
            .accessibilityElement(children: .combine)
        }
    }
}

/// The network's state; opens the details.
struct NetworkChip: View {
    @EnvironmentObject var model: AppModel
    let action: () -> Void

    var body: some View {
        let s = model.state
        let cond = condition(s)
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: networkSymbol(s.networkType)).foregroundStyle(.secondary)
                Circle().fill(cond.1).frame(width: 7, height: 7)
                Text(s.connected ? cond.0 : "網絡").font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .glassBackground(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("網絡狀況：\(cond.0)")
    }
}

/// Wraps a router id for `.sheet(item:)`.
struct RouterID: Identifiable {
    let id: String
}

/// Everything the panel holds, top to bottom: the summary (state and the
/// buttons), the host and line, then network, lines and activity.
struct PanelContent: View {
    @EnvironmentObject var model: AppModel
    @Binding var sheet: PanelSheet?
    @Binding var router: RouterID?
    var onSummaryHeight: (CGFloat) -> Void = { _ in }
    var onRowsHeight: (CGFloat) -> Void = { _ in }

    var body: some View {
        let s = model.state
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                MessageRow()
                RouterBanner(picker: $sheet, openRouter: Binding(get: { router?.id }, set: { router = $0.map { RouterID(id: $0) } }))
                StatusHeader()
                VpnActions()
            }
            .background(Measure(onChange: onSummaryHeight))
            HostAndLine(picker: $sheet)
                .background(Measure(onChange: onRowsHeight))
            Divider()
            NetworkSection()
            if s.active != nil {
                VStack(alignment: .leading, spacing: 8) {
                    Text("線路").font(.headline)
                    NodeList()
                }
            }
            if !s.events.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("最近動態").font(.headline)
                    ActivityList()
                }
            }
        }
    }
}

/// Reports the height of the view it is the background of.
struct Measure: View {
    let onChange: (CGFloat) -> Void

    var body: some View {
        GeometryReader { g in
            Color.clear
                .onAppear { onChange(g.size.height) }
                .onChange(of: g.size.height) { onChange($0) }
        }
    }
}

/// The connect screen.
struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var sheet: PanelSheet?
    @State private var router: RouterID?

    var body: some View {
        content
            .sheet(item: $sheet) { which in
                Group {
                    switch which {
                    case .hosts: HostPicker()
                    case .lines: LinePicker()
                    case .network: LinePicker()
                    case .pairRouter: PairRouterView(host: model.state.lanRouter?.host ?? "", name: model.state.lanRouter?.name ?? "OpenWrt")
                    }
                }
                .environmentObject(model)
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $router) { r in
                NavigationStack {
                    RouterView(routerID: r.id)
                }
                .environmentObject(model)
            }
    }

    @ViewBuilder
    private var content: some View {
        #if os(iOS)
        PhoneHome(sheet: $sheet, router: $router)
        #else
        MacHome(sheet: $sheet, router: $router)
        #endif
    }
}

#if os(iOS)
/// iPhone: the map under everything, the place and network at the top, the
/// VPN box in a Liquid Glass sheet you pull up: small (state and buttons),
/// medium (host and line) or large (network, lines, activity).
struct PhoneHome: View {
    @EnvironmentObject var model: AppModel
    @Binding var sheet: PanelSheet?
    @Binding var router: RouterID?

    enum Detent { case small, medium, large }

    @State private var detent: Detent = PhoneHome.firstDetent

    /// Medium, unless a screenshot run asks (`-VPNHubDetent large`).
    static var firstDetent: Detent {
        switch UserDefaults.standard.string(forKey: "VPNHubDetent") {
        case "small": .small
        case "large": .large
        default: .medium
        }
    }
    @State private var drag: CGFloat = 0
    @State private var summary: CGFloat = 150
    @State private var rows: CGFloat = 130
    @State private var lastPhase: Phase?

    private let grabber: CGFloat = 22, pad: CGFloat = 18

    var body: some View {
        GeometryReader { geo in
            let heights = sizes(geo.size.height)
            let h = min(max(height(detent, heights) - drag, heights.small - 30), heights.large + 20)
            ZStack(alignment: .bottom) {
                MapLayer(
                    insets: EdgeInsets(
                        top: geo.safeAreaInsets.top + 60,
                        leading: 0,
                        bottom: min(height(detent, heights), heights.medium) + geo.safeAreaInsets.bottom + 10,
                        trailing: 0
                    ),
                    sheet: $sheet
                )
                .ignoresSafeArea()

                VStack {
                    HStack(alignment: .top) {
                        PlaceChip()
                        Spacer()
                        NetworkChip { withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { detent = .large } }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    Spacer()
                }

                panel(h)
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                    .simultaneousGesture(dragGesture(heights), including: detent == .large ? .subviews : .all)
            }
        }
        .onChange(of: model.state.phase) { p in
            if let last = lastPhase { feel(last, p) }
            lastPhase = p
            // Show the line flying to the server.
            if p == .connecting, detent != .small {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { detent = .small }
            }
        }
        .onAppear { lastPhase = model.state.phase }
    }

    private func sizes(_ room: CGFloat) -> (small: CGFloat, medium: CGFloat, large: CGFloat) {
        let large = max(room - 64, 260)
        let small = min(grabber + summary + pad, large)
        let medium = min(small + 18 + rows, large)
        return (small, medium, large)
    }

    private func height(_ d: Detent, _ h: (small: CGFloat, medium: CGFloat, large: CGFloat)) -> CGFloat {
        switch d {
        case .small: return h.small
        case .medium: return h.medium
        case .large: return h.large
        }
    }

    private func panel(_ h: CGFloat) -> some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.secondary.opacity(0.45))
                .frame(width: 38, height: 5)
                .frame(maxWidth: .infinity)
                .frame(height: grabber)
                .contentShape(Rectangle())
                .accessibilityLabel("拉動以顯示更多")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction {
                    withAnimation { detent = detent == .large ? .small : detent == .small ? .medium : .large }
                }
            ScrollView {
                PanelContent(sheet: $sheet, router: $router, onSummaryHeight: { summary = $0 }, onRowsHeight: { rows = $0 })
                    .padding(.horizontal, pad)
                    .padding(.bottom, pad + 10)
            }
            .scrollDisabled(detent != .large)
        }
        .frame(height: h, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .glassBackground(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 6)
    }

    private func dragGesture(_ heights: (small: CGFloat, medium: CGFloat, large: CGFloat)) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in drag = v.translation.height }
            .onEnded { v in
                let end = height(detent, heights) - v.predictedEndTranslation.height
                let options: [(Detent, CGFloat)] = [(.small, heights.small), (.medium, heights.medium), (.large, heights.large)]
                let next = options.min { abs($0.1 - end) < abs($1.1 - end) }!.0
                withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                    detent = next
                    drag = 0
                }
            }
    }
}
#endif

#if os(macOS)
/// Mac: the map fills the window; the VPN box, network, lines and activity
/// are in a glass panel on the left.
struct MacHome: View {
    @EnvironmentObject var model: AppModel
    @Binding var sheet: PanelSheet?
    @Binding var router: RouterID?
    @State private var lastPhase: Phase?

    private let width: CGFloat = 380, gap: CGFloat = 14

    var body: some View {
        ZStack(alignment: .topLeading) {
            MapLayer(insets: EdgeInsets(top: gap, leading: width + gap * 2, bottom: gap, trailing: 0), sheet: $sheet)
                .ignoresSafeArea()
            ScrollView {
                PanelContent(sheet: $sheet, router: $router)
                    .padding(20)
            }
            .frame(width: width)
            .glassBackground(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 18, y: 4)
            .padding(gap)
            HStack {
                PlaceChip()
                Spacer()
            }
            .padding(.leading, width + gap * 3)
            .padding(.top, gap + 6)
        }
        .navigationTitle("連接")
    }
}
#endif
