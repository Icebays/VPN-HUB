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
            exit: Self.exitPin(s),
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

    /// The Multi Hop exit, drawn past the host while traffic goes there.
    static func exitPin(_ s: AppState) -> MapPin? {
        guard s.hopping, let e = s.active?.hopExit, let at = e.at else { return nil }
        return MapPin(id: "exit:\(e.id)", at: at, label: L("出口 \(e.label)"))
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
            ? s.active?.place.map { L("經\($0)連線") }
            : s.mePlace.map { L("你在\($0)") }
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

/// The line button: the line in use, the network's state, and a clear
/// "線路" label; opens the lines.
struct LineChip: View {
    @EnvironmentObject var model: AppModel
    let action: () -> Void

    var body: some View {
        let s = model.state
        let cond = condition(s)
        let name = lineName(s)
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: s.settings.selection == "manual" ? "arrow.triangle.branch" : "bolt.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.brand)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text(L("線路")).foregroundStyle(.secondary)
                        Circle().fill(cond.1).frame(width: 6, height: 6)
                        Text(s.connected ? cond.0 : L("未連接")).foregroundStyle(s.connected ? cond.1 : Color.secondary)
                    }
                    .font(.caption2.weight(.medium))
                    Text(name).font(.subheadline.weight(.bold)).lineLimit(1)
                }
                Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            }
            .padding(.leading, 13)
            .padding(.trailing, 12)
            .padding(.vertical, 6)
            .glassBackground(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("線路：\(name)，網絡：\(cond.0)"))
        .accessibilityHint(L("選擇線路"))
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
            if !s.events.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("最近動態")).font(.headline)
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
    /// None, unless a screenshot run asks (`-VPNHubSheet exits`).
    @State private var sheet: PanelSheet? = UserDefaults.standard.string(forKey: "VPNHubSheet").flatMap(PanelSheet.init(rawValue:))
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
                    case .exits: HopExitPicker(current: model.state.active?.hopExit?.id)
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
    /// Whether the drag going on moves the card (nil: not decided yet).
    /// When the card is full height, a drag moves it only from the grabber
    /// and the status at the top, or downwards from the top of the list.
    @State private var dragMoves: Bool?
    /// The card's top on screen, and whether its list is scrolled to the top.
    @State private var panelTop: CGFloat = 0
    @State private var listAtTop = true
    @State private var top: CGFloat = 70
    @State private var rows: CGFloat = 130
    @State private var actions: CGFloat = 80
    @State private var lastPhase: Phase?

    private let grabber: CGFloat = 22, pad: CGFloat = 18, rowsPad: CGFloat = 14
    /// Gap between the card and the screen's sides and bottom.
    private let edge: CGFloat = 8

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
                        LineChip { sheet = .lines }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, geo.clear(of: CGRect(x: 0, y: 0, width: geo.size.width, height: 56), below: 6))
                    Spacer()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // An overlay, so the card never sizes the screen: full height,
            // it runs taller than the room above the tab bar, and as part
            // of the stack it made the stack taller and pushed the buttons
            // down behind the tab bar or off the screen.
            .overlay(alignment: .bottom) {
                // Under the tab bar too: its height is the bottom safe area.
                let under = max(geo.safeAreaInsets.bottom - edge, 0)
                panel(h, under: under)
                    .background(GeometryReader { g in
                        Color.clear
                            .onAppear { panelTop = g.frame(in: .global).minY }
                            .onChange(of: g.frame(in: .global).minY) { panelTop = $0 }
                    })
                    .frame(maxWidth: 560)
                    .padding(.horizontal, edge)
                    .padding(.bottom, edge)
                    .offset(y: geo.safeAreaInsets.bottom)
                    .simultaneousGesture(dragGesture(heights))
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
                .accessibilityLabel(L("拉動以顯示更多"))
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
            .scrollDisabled(detent != .large || dragMoves == true)
            .trackScrollTop($listAtTop)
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

    /// Rounded on top; at the bottom, following the screen's corners.
    private var cardShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            cornerRadii: RectangleCornerRadii(topLeading: 34, bottomLeading: 46, bottomTrailing: 46, topTrailing: 34),
            style: .continuous
        )
    }

    private func dragGesture(_ heights: (small: CGFloat, medium: CGFloat, large: CGFloat)) -> some Gesture {
        // Measured on the screen, not on the card: the card changes size
        // under the finger, which made the card jump back while dragging.
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { v in
                if dragMoves == nil {
                    let fromHeader = v.startLocation.y - panelTop < grabber + top
                    let down = v.translation.height > abs(v.translation.width)
                    dragMoves = detent != .large || fromHeader || (listAtTop && down)
                }
                if dragMoves == true { drag = v.translation.height }
            }
            .onEnded { v in
                defer { dragMoves = nil }
                guard dragMoves == true else { return }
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

extension View {
    /// Keeps [atTop] true while a scroll view is scrolled to its top. Before
    /// iOS 18 there is no way to tell, so it is false: only the top of the
    /// card moves it, and the list always scrolls.
    @ViewBuilder func trackScrollTop(_ atTop: Binding<Bool>) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            onScrollGeometryChange(for: Bool.self) { g in
                g.contentOffset.y + g.contentInsets.top <= 1
            } action: { _, now in
                atTop.wrappedValue = now
            }
        } else {
            onAppear { atTop.wrappedValue = false }
        }
    }
}

/// iPhone Duo's reserved regions, which Apple asks custom layouts to keep
/// controls out of.
enum Reserved {
    /// The fold, while the device is partly open (none when flat or shut).
    case fold
    /// A camera covering the screen (the outer one always; the inner one
    /// while it is in use).
    case camera
}

extension GeometryProxy {
    /// The [kind] regions over this view, in its coordinates. They exist
    /// from the iOS 27.1 SDK on; elsewhere there are none.
    func reserved(_ kind: Reserved) -> [CGRect] {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            return reservedRegions(kind: kind == .fold ? .division : .occlusion).map(\.frame)
        }
        #endif
        return []
    }

    /// How far down to put something meant for [row] (at least [min]), so
    /// that it sits under any camera over that row, like Apple's example.
    func clear(of row: CGRect, below min: CGFloat) -> CGFloat {
        let camera = reserved(.camera).filter { $0.intersects(row) }.map(\.maxY).max() ?? 0
        return Swift.max(min, camera + 4)
    }
}

/// Where SideHome puts the panel, the map and the chips. Flat (iPad,
/// iPhone Duo fully open): the panel on the leading side. iPhone Duo
/// folded like a book (the fold down the middle): the panel shrinks to
/// the leading half and the map and chips take the other. Folded like a
/// laptop (the fold across): the panel moves under the fold, within
/// reach, and the map shows above it. Small moves, as Apple asks.
struct SideLayout {
    var width: CGFloat
    var panelTop: CGFloat
    var chipsLeading: CGFloat
    var chipsTop: CGFloat
    var map: EdgeInsets

    init(_ geo: GeometryProxy, gap: CGFloat) {
        let size = geo.size, safe = geo.safeAreaInsets
        let fold = geo.reserved(.fold).first
        let across = fold.map { $0.width >= $0.height } ?? false
        if let f = fold, !across {
            width = min(400, max(240, f.minX - gap * 2))
            chipsLeading = f.maxX + gap
        } else {
            width = min(400, max(320, size.width * 0.4))
            chipsLeading = across ? 16 : width + gap * 2
        }
        let top = (across ? fold?.maxY ?? 0 : 0) + gap
        panelTop = geo.clear(of: CGRect(x: gap, y: top, width: width, height: 48), below: top)
        chipsTop = geo.clear(of: CGRect(x: chipsLeading, y: 0, width: max(size.width - chipsLeading, 0), height: gap + 52), below: gap)
        let underFold = across ? size.height - (fold?.minY ?? size.height) : 0
        map = EdgeInsets(
            top: safe.top + chipsTop + 44,
            leading: safe.leading + (across ? 0 : chipsLeading),
            bottom: safe.bottom + gap + underFold,
            trailing: safe.trailing
        )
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
            let side = SideLayout(geo, gap: gap)
            ZStack(alignment: .topLeading) {
                MapLayer(insets: side.map, sheet: $sheet)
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
                .frame(width: side.width)
                .frame(maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                .glassBackground(RoundedRectangle(cornerRadius: 30, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 18, y: 4)
                .padding(.leading, gap)
                .padding(.top, side.panelTop)
                .padding(.bottom, gap)
                .animation(.spring(response: 0.4, dampingFraction: 0.86), value: side.width)
                .animation(.spring(response: 0.4, dampingFraction: 0.86), value: side.panelTop)

                HStack(alignment: .top) {
                    PlaceChip()
                    Spacer()
                    LineChip { sheet = .lines }
                }
                .padding(.leading, side.chipsLeading)
                .padding(.trailing, 16)
                .padding(.top, side.chipsTop)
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
                    LineChip { sheet = .lines }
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
