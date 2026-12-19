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
        .onAppear { if model.ready { model.loadMap() } }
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

/// The top of the VPN box: messages, the router on this network, the state.
struct PanelTop: View {
    @Binding var sheet: PanelSheet?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MessageRow()
            RouterBanner(picker: $sheet)
            StatusHeader()
        }
    }
}

/// What the expanded box adds: network, every line, recent activity.
struct PanelMore: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let s = model.state
        VStack(alignment: .leading, spacing: 18) {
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
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    #endif

    var body: some View {
        content
            .sheet(item: $sheet) { which in
                Group {
                    switch which {
                    case .hosts, .network: HostPicker()
                    case .lines: LinePicker()
                    case .pairRouter: PairRouterView(host: model.state.lanRouter?.host ?? "", name: model.state.lanRouter?.name ?? "OpenWrt")
                    }
                }
                .environmentObject(model)
                .presentationDetents([.medium, .large])
                #if os(macOS)
                .frame(width: 360, height: 460)
                #endif
            }
    }

    @ViewBuilder
    private var content: some View {
        #if os(iOS)
        // Apple's advice for iPhone Duo: lay out by size class, not by
        // device. Compact width (outer display, every other iPhone in
        // portrait): the pull-up sheet. Regular width (iPhone Duo open,
        // iPad) or a short landscape screen: a side panel over the map.
        if width == .regular || height == .compact {
            SideHome(sheet: $sheet)
        } else {
            PhoneHome(sheet: $sheet)
        }
        #else
        MacHome(sheet: $sheet)
        #endif
    }
}

#if os(iOS)
/// Compact width: the map under everything, the place and network at the
/// top, the VPN box in a Liquid Glass sheet you pull up. Top to bottom:
/// state, host and line, (more,) then the buttons, which always show.
/// Small: state and buttons; medium: with host and line; large: with
/// network, lines and activity. Like Find My, the card runs down to the
/// bottom of the screen and the tab bar floats on it.
struct PhoneHome: View {
    @EnvironmentObject var model: AppModel
    @Binding var sheet: PanelSheet?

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
    @State private var top: CGFloat = 70
    @State private var rows: CGFloat = 130
    @State private var actions: CGFloat = 80
    @State private var lastPhase: Phase?

    private let grabber: CGFloat = 22, pad: CGFloat = 18, rowsPad: CGFloat = 14
    /// The card runs to the screen's sides and bottom, so the tab bar
    /// floats inside it with the same margin on every side.
    private let edge: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let heights = sizes(geo.size.height)
            let h = min(max(height(detent, heights) - drag, heights.small - 30), heights.large + 20)
            ZStack(alignment: .bottom) {
                MapLayer(
                    insets: EdgeInsets(
                        top: geo.safeAreaInsets.top + 60,
                        leading: geo.safeAreaInsets.leading,
                        bottom: min(height(detent, heights), heights.medium) + geo.safeAreaInsets.bottom + 10,
                        trailing: geo.safeAreaInsets.trailing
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

                // Under the tab bar too: its height is the bottom safe area.
                let under = max(geo.safeAreaInsets.bottom - edge, 0)
                panel(h, under: under)
                    .frame(maxWidth: 560)
                    .padding(.horizontal, edge)
                    .padding(.bottom, edge)
                    .offset(y: geo.safeAreaInsets.bottom)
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
        let small = min(grabber + top + actions + 6, large)
        let medium = min(small + rows + rowsPad * 2, large)
        return (small, medium, large)
    }

    private func height(_ d: Detent, _ h: (small: CGFloat, medium: CGFloat, large: CGFloat)) -> CGFloat {
        switch d {
        case .small: return h.small
        case .medium: return h.medium
        case .large: return h.large
        }
    }

    /// [h]: the part above the tab bar; [under]: the part behind it.
    private func panel(_ h: CGFloat, under: CGFloat) -> some View {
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
            PanelTop(sheet: $sheet)
                .padding(.horizontal, pad)
                .background(Measure { top = $0 })
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HostAndLine(picker: $sheet)
                        .background(Measure { rows = $0 })
                    PanelMore()
                }
                .padding(.horizontal, pad)
                .padding(.vertical, rowsPad)
            }
            .scrollDisabled(detent != .large)
            .frame(maxHeight: .infinity)
            VpnActions()
                .padding(.horizontal, pad)
                .padding(.top, 4)
                .padding(.bottom, pad)
                .background(Measure { actions = $0 })
            Color.clear.frame(height: under)
        }
        .frame(height: h + under, alignment: .top)
        .clipShape(cardShape)
        .glassBackground(cardShape)
        .shadow(color: .black.opacity(0.12), radius: 20, y: -2)
    }

    /// Rounded on top; at the bottom, the screen's own corners.
    private var cardShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            cornerRadii: RectangleCornerRadii(topLeading: 38, bottomLeading: 56, bottomTrailing: 56, topTrailing: 38),
            style: .continuous
        )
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

/// Regular width (iPhone Duo open, iPad) and landscape: the map fills the
/// screen and the VPN box is a full-height glass panel on the leading side,
/// inside the safe area (which on iPhone Duo differs side to side).
struct SideHome: View {
    @EnvironmentObject var model: AppModel
    @Binding var sheet: PanelSheet?
    @State private var lastPhase: Phase?

    private let gap: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let width = min(400, max(320, geo.size.width * 0.4))
            ZStack(alignment: .topLeading) {
                MapLayer(
                    insets: EdgeInsets(top: safe.top + 56, leading: safe.leading + width + gap * 2, bottom: safe.bottom + gap, trailing: safe.trailing),
                    sheet: $sheet
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            PanelTop(sheet: $sheet)
                            HostAndLine(picker: $sheet)
                            PanelMore()
                        }
                        .padding(20)
                    }
                    VpnActions()
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                }
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                .glassBackground(RoundedRectangle(cornerRadius: 30, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 18, y: 4)
                .padding(.leading, gap)
                .padding(.vertical, gap)

                HStack(alignment: .top) {
                    PlaceChip()
                    Spacer()
                    NetworkChip {}
                }
                .padding(.leading, width + gap * 2)
                .padding(.trailing, 16)
                .padding(.top, gap)
            }
        }
        .onChange(of: model.state.phase) { p in
            if let last = lastPhase { feel(last, p) }
            lastPhase = p
        }
        .onAppear { lastPhase = model.state.phase }
    }
}
#endif

#if os(macOS)
/// Mac, in the menu bar window: a short map on top, then the state, host
/// and line (and more as you scroll), and the buttons at the bottom.
struct MacHome: View {
    @EnvironmentObject var model: AppModel
    @Binding var sheet: PanelSheet?

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                MapLayer(insets: EdgeInsets(top: 46, leading: 0, bottom: 6, trailing: 0), sheet: $sheet)
                HStack(alignment: .top) {
                    PlaceChip()
                    Spacer()
                    NetworkChip {}
                }
                .padding(10)
            }
            .frame(height: 200)
            .clipped()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PanelTop(sheet: $sheet)
                    HostAndLine(picker: $sheet)
                    PanelMore()
                }
                .padding(16)
            }
            Divider()
            VpnActions()
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
    }
}
#endif
