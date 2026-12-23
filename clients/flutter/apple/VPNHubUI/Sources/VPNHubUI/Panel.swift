import SwiftUI

// The pieces of the VPN box: on iPhone they sit in the pull-up sheet over
// the map, on the Mac in the panel beside it.

/// State, and for how long.
struct StatusHeader: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let s = model.state
        let phase = s.phase
        HStack(alignment: .top, spacing: 10) {
            // Level with the middle of the title.
            Circle()
                .fill(phase.tone)
                .frame(width: 10, height: 10)
                .shadow(color: phase.tone.opacity(0.5), radius: 4)
                .padding(.top, 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(phase.title)
                    .font(.title2.weight(.bold))
                    .contentTransition(.opacity)
                subtitle(s, phase)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                // Once connected or behind the router, it worked.
                if s.restricted, phase != .on, phase != .routerPaused {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        CellIcon()
                            .frame(width: 17, height: 17)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                        Text(L("你處於受限制網絡，連線可能受影響"))
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(.red)
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .animation(.easeOut(duration: 0.25), value: phase)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func subtitle(_ s: AppState, _ phase: Phase) -> some View {
        switch phase {
        case .on:
            if let since = s.connectedSince {
                Text(L("已連接 ")) + Text(date(ms: since), style: .timer).monospacedDigit()
            } else {
                Text(L("已連接"))
            }
        case .routerPaused:
            Text(L("「\(s.lanRouter?.name ?? L("路由器"))」已為整個網絡翻牆，離開後自動恢復"))
        case .paused:
            if let until = s.pausedUntil {
                Text(L("\(hhmm(date(ms: until))) 自動恢復"))
            } else {
                Text(L("已暫停"))
            }
        case .connecting: Text(L("正在建立加密通道"))
        case .stopping: Text(L("正在關閉加密通道"))
        case .error: Text(L("請重試，或換一條線路"))
        case .off where s.profiles.isEmpty: Text(L("先導入管理員給你的二維碼或 vpnhub:// 鏈接"))
        case .off: Text(L("你的網絡流量沒有受到保護"))
        }
    }
}

/// Someone behind the bars of a cell: this network blocks VPNs (the same
/// drawing as _CellPainter in home_page.dart), on a grid of 18.
struct CellIcon: View {
    var body: some View {
        Canvas { g, size in
            g.scaleBy(x: size.width / 18, y: size.height / 18)
            var bars = Path(roundedRect: CGRect(x: 1.25, y: 1.25, width: 15.5, height: 15.5), cornerRadius: 3)
            for x in [5.1, 9.0, 12.9] {
                bars.move(to: CGPoint(x: x, y: 1.25))
                bars.addLine(to: CGPoint(x: x, y: 16.75))
            }
            g.stroke(bars, with: .foreground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            var body = Path(ellipseIn: CGRect(x: 6.3, y: 4.2, width: 5.4, height: 5.4))
            body.move(to: CGPoint(x: 3.6, y: 16))
            body.addCurve(to: CGPoint(x: 14.4, y: 16), control1: CGPoint(x: 3.6, y: 8.8), control2: CGPoint(x: 14.4, y: 8.8))
            body.closeSubpath()
            g.opacity = 0.45
            g.fill(body, with: .foreground)
        }
        .accessibilityHidden(true)
    }
}

/// Connect, or disconnect and pause, or resume. The main button is
/// coloured Liquid Glass that follows the state: navy to connect, green
/// while connected, orange while paused.
struct VpnActions: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let s = model.state
        let phase = s.phase
        Group {
            switch phase {
            case .on:
                HStack(spacing: 12) {
                    VpnButton(title: L("斷開"), symbol: "power", tint: .green) { model.toggle() }
                    Menu {
                        Button(L("暫停 15 分鐘")) { model.pause(minutes: 15) }
                        Button(L("暫停 30 分鐘")) { model.pause(minutes: 30) }
                        Button(L("暫停 2 小時")) { model.pause(minutes: 120) }
                    } label: {
                        Label(L("暫停"), systemImage: "pause.fill").frame(maxWidth: .infinity)
                    }
                    #if os(macOS)
                    .glassMenu()
                    #else
                    .menuStyle(.button)
                    .glassButton()
                    #endif
                }
            case .paused, .routerPaused:
                HStack(spacing: 12) {
                    VpnButton(title: L("立即恢復"), symbol: "play.fill", tint: .orange) { model.resume() }
                    Button { model.disconnect() } label: {
                        Text(L("斷開")).frame(maxWidth: .infinity)
                    }
                    .glassButton()
                }
            case .off where s.profiles.isEmpty:
                // Nothing to connect to yet.
                VpnButton(title: L("導入訂閱"), symbol: "qrcode.viewfinder", tint: .brand) { model.tab = .profiles }
            default:
                let working = s.busy || phase == .connecting || phase == .stopping
                VpnButton(
                    title: phase == .connecting ? L("連接中…") : phase == .stopping ? L("斷開中…") : phase == .error ? L("重試") : L("連接"),
                    symbol: "power",
                    tint: .brand
                ) { model.toggle() }
                .disabled(working)
            }
        }
        .controlSize(.large)
        .capsuleButtons()
        .disabled(s.busy && phase != .connecting)
    }
}

/// A full-width capsule in tinted Liquid Glass (iOS 26 / macOS 26); a
/// filled button in that colour before.
struct VpnButton: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void

    @Environment(\.isEnabled) private var enabled

    #if os(iOS)
    private let height: CGFloat = 52
    #else
    private let height: CGFloat = 38
    #endif

    var body: some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            Button(action: action) {
                Label(title, systemImage: symbol)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(tint.opacity(enabled ? 0.85 : 0.45)).interactive(), in: Capsule())
            .animation(.easeInOut(duration: 0.3), value: title)
        } else {
            Button(action: action) {
                Label(title, systemImage: symbol).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(tint)
        }
    }
}

/// A row that opens a picker: icon, small label, value, detail.
struct PickRow: View {
    let symbol: String
    let label: String
    let title: String
    let detail: String
    /// Shows this country's flag in place of the symbol.
    var flag: String? = nil
    var flagged = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Group {
                    if flagged {
                        FlagView(code: flag, width: 28)
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color.brand)
                    }
                }
                .frame(width: 40, height: 40)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.caption).foregroundStyle(.secondary)
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label)：\(title)")
        .accessibilityHint(detail)
    }
}

/// Host, and the country after it when the admin allows Multi Hop. The
/// line is picked from the button at the top right.
struct HostAndLine: View {
    @EnvironmentObject var model: AppModel
    @Binding var picker: PanelSheet?

    var body: some View {
        let s = model.state
        if let p = s.active {
            VStack(spacing: 12) {
                PickRow(symbol: "server.rack", label: L("主機"), title: p.name, detail: hostDetail(s, p)) { picker = .hosts }
                if p.canHop {
                    Divider().padding(.leading, 54)
                    countryRow(s, p)
                }
            }
        }
    }

    private func hostDetail(_ s: AppState, _ p: ProfileItem) -> String {
        let host = (p.node(s.currentTag) ?? p.nodes.first)?.host ?? p.host
        return s.profiles.count > 1 ? L("\(host) · 共 \(s.profiles.count) 部主機") : host
    }

    private func countryRow(_ s: AppState, _ p: ProfileItem) -> some View {
        let e = p.hopExit
        let detail: String
        if let e {
            if e.error != nil {
                detail = L("出口未能連線")
            } else if s.settings.hopMode == "off" {
                detail = L("這部裝置已關閉多跳")
            } else {
                detail = e.providerLabel + (e.load.map { L(" · 負載 \($0)%") } ?? "")
            }
        } else {
            detail = L("經主機再連去其他國家，按此選擇")
        }
        return PickRow(
            symbol: "globe.asia.australia.fill",
            label: L("國家"),
            title: e?.label ?? L("不經其他國家"),
            detail: detail,
            flag: e?.country,
            flagged: e != nil
        ) { picker = .exits }
    }
}

/// The line in use, as the line button says it.
func lineName(_ s: AppState) -> String {
    if s.connected, let n = s.active?.node(s.currentTag) { return n.label }
    return modeLabel(s.settings.selection)
}

func modeLabel(_ selection: String) -> String {
    switch selection {
    case "auto": return L("最低延遲")
    case "manual": return L("手動選擇")
    default: return L("智能選擇")
    }
}

/// The pickers the panel opens.
enum PanelSheet: String, Identifiable {
    case hosts, lines, network, pairRouter, exits
    var id: String { rawValue }
}

/// "Connected on Wi-Fi, normal" and the selection mode.
struct NetworkSection: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let s = model.state
        let cond = condition(s)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(networkName(s.networkType), systemImage: networkSymbol(s.networkType))
                    .font(.headline)
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(cond.1).frame(width: 8, height: 8)
                    Text(cond.0).foregroundStyle(cond.1)
                }
                .font(.subheadline)
            }
            if let help = cond.2 {
                Text(help).font(.footnote).foregroundStyle(.secondary)
            }
            Picker(L("線路選擇"), selection: Binding(
                get: { s.settings.selection },
                set: { model.set(["selection": $0]) }
            )) {
                Text(L("智能")).tag("smart")
                Text(L("最低延遲")).tag("auto")
                Text(L("手動")).tag("manual")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(modeHelp(s)).font(.footnote).foregroundStyle(.secondary)
            if s.connected {
                Button {
                    model.evaluate()
                } label: {
                    if s.evaluating {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Label(L("重新偵測線路"), systemImage: "dot.radiowaves.left.and.right").frame(maxWidth: .infinity)
                    }
                }
                .glassButton()
                .disabled(s.evaluating)
            }
        }
    }

    private func modeHelp(_ s: AppState) -> String {
        switch s.settings.selection {
        case "auto": return L("連接時和轉換網絡時測試所有線路，使用延遲最低的一條。")
        case "manual": return L("使用你在線路列表點選的線路。")
        default:
            var t = L("由最難被識別的線路開始用，連不上才逐條試其他線路。")
            if s.connected {
                if let at = s.lastEvaluated {
                    let m = Int(Date().timeIntervalSince(date(ms: at)) / 60)
                    t += m < 1 ? L("剛剛偵測過。") : L("\(m) 分鐘前偵測。")
                } else {
                    t += L("尚未偵測。")
                }
            }
            return t
        }
    }
}

func condition(_ s: AppState) -> (String, Color, String?) {
    switch s.connected ? s.diagnosis?.condition ?? "unknown" : "unknown" {
    case "normal": return (L("正常"), .green, nil)
    case "udpRestricted": return (L("UDP 受限"), .orange, L("這個網絡限制 UDP，已改用 TCP 協議（VLESS、Shadowsocks、VMess）。"))
    case "serverUnreachable": return (L("伺服器無法連接"), .red, L("本機可以上網，但所有線路都失敗：伺服器 IP 可能被封鎖。恢復連接後會自動通知管理員。"))
    case "offline": return (L("本機沒有網絡"), .red, L("請檢查 Wi-Fi 或流動數據。"))
    default: return (s.connected ? L("偵測中…") : L("未偵測"), .secondary, nil)
    }
}

func networkName(_ t: String) -> String {
    ["wifi": "Wi-Fi", "cellular": L("流動數據"), "ethernet": L("有線網絡")][t] ?? L("網絡")
}

func networkSymbol(_ t: String) -> String {
    ["wifi": "wifi", "cellular": "antenna.radiowaves.left.and.right", "ethernet": "cable.connector"][t] ?? "globe"
}

/// Every line of the host in use, with latency and warnings. Tapping one
/// uses it: at once (with a reconnect), or on the next connection.
struct NodeList: View {
    @EnvironmentObject var model: AppModel
    var onPicked: () -> Void = {}

    var body: some View {
        let s = model.state
        if let p = s.active {
            ForEach(p.nodes) { n in
                Button {
                    model.select(node: n.tag)
                    onPicked()
                } label: {
                    NodeRow(node: n, state: s)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct NodeRow: View {
    let node: NodeItem
    let state: AppState

    var body: some View {
        let s = state
        let d = s.diagnosis
        // Off: the line picked for the next connection.
        let inUse = node.tag == s.currentTag && (s.connected || s.settings.selection == "manual")
        let best = s.connected && s.settings.selection == "smart" && d?.best == node.tag
        let suspect = (d?.suspect.contains(node.tag) ?? false) || (d?.suspectProtos.contains(node.proto) ?? false)
        let udpBlocked = d?.condition == "udpRestricted" && node.isUdp
        let unfit = node.unfit == true
        HStack(spacing: 12) {
            Image(systemName: inUse ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(inUse ? Color.brand : Color.secondary)
                .font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(node.label)
                    .font(.body.weight(.medium))
                    .foregroundStyle(unfit ? Color.red.opacity(0.7) : Color.primary)
                HStack(spacing: 6) {
                    Text("\(node.network.uppercased()) \(node.portLabel)")
                        .font(.caption)
                        .foregroundStyle(unfit ? Color.red.opacity(0.7) : Color.secondary)
                    if best { Tag(text: L("最佳"), color: .brand) }
                    if suspect { Tag(text: L("疑似被封"), color: .red) }
                    if udpBlocked { Tag(text: L("UDP 受限"), color: .red) }
                    if node.tunnel && !suspect && !unfit { Tag(text: L("易被識別"), color: .secondary) }
                }
                if unfit {
                    Text(L("你處於受限制網絡，此線路可能並不適用"))
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            latency(s)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func latency(_ s: AppState) -> some View {
        if !s.connected || s.delays[node.tag] == nil {
            Text("—").foregroundStyle(.tertiary)
        } else if let d = s.delays[node.tag], d < 0 {
            Text(L("逾時")).foregroundStyle(.red)
        } else if let d = s.delays[node.tag] {
            Text("\(d) ms")
                .monospacedDigit()
                .foregroundStyle(d < 150 ? Color.green : d < 300 ? Color.orange : Color.red)
        }
    }
}

struct Tag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }
}

/// The recent automatic actions, newest first.
struct ActivityList: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ForEach(model.state.events.prefix(8)) { e in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(hhmm(date(ms: e.time))).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Circle().fill(e.warn ? Color.orange : Color.secondary.opacity(0.5)).frame(width: 6, height: 6)
                Text(e.text).font(.subheadline)
                Spacer(minLength: 0)
            }
        }
    }
}

/// The VPN-HUB router on this network: pair, or open its page.
struct RouterBanner: View {
    @EnvironmentObject var model: AppModel
    @Binding var picker: PanelSheet?

    var body: some View {
        if let r = model.state.lanRouter {
            Button {
                if r.setup {
                    model.setUp(r)
                } else if r.paired {
                    model.tab = .manage
                } else {
                    picker = .pairRouter
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "wifi.router.fill")
                        .font(.title3)
                        .foregroundStyle(Color.brand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.setup ? L("找到新路由器") : L("VPN-HUB 路由器「\(r.name)」")).font(.subheadline.weight(.semibold))
                        Text(r.setup ? (r.model.isEmpty ? r.host : r.model) : r.paired ? L("已配對") : L("配對後可在 App 控制路由器"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Text(r.setup ? L("開始設定") : r.paired ? L("管理") : L("配對")).font(.subheadline.weight(.semibold)).foregroundStyle(Color.brand)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// An error the app logic reported (stays until dismissed).
struct MessageRow: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let m = model.state.message {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(m).font(.subheadline)
                Spacer(minLength: 0)
                Button { model.clearMessage() } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel(L("關閉"))
            }
            .padding(12)
            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// This version of the app is old, or too old to connect.
struct UpdateRow: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let u = model.state.update {
            let tint: Color = u.tooOld ? .red : .orange
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(u.tooOld ? L("這個版本太舊，不能連接") : L("有新版本 \(u.wanted)")).font(.subheadline.weight(.semibold))
                } icon: {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(tint)
                }
                Group {
                    Text(u.tooOld
                        ? L("管理員要求 \(u.wanted) 或以上，你用的是 \(u.current)。舊版有些功能可能用不到，亦可能有已修正的安全和連線問題。")
                        : L("你用的是 \(u.current)。舊版有些功能可能用不到，亦可能有已修正的安全和連線問題。"))
                    if let until = u.until {
                        let time = date(ms: until).formatted(date: .omitted, time: .shortened)
                        Text(L("可以用到 \(time)，之後要更新才能連接。"))
                    }
                    if u.tooOld, u.until == nil, !u.mayConnect { Text(L("更新用的 30 分鐘今日已用過，明天可以再用。")) }
                    if u.url == nil { Text(L("請向管理員索取新版本。")) }
                }
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    if let url = u.url.flatMap(URL.init(string:)) {
                        Button(L("更新")) { openURL(url) }.glassButton(prominent: true)
                    }
                    if u.mayConnect {
                        Button(L("先連 30 分鐘去更新")) { model.connectToUpdate() }.glassButton()
                    }
                    if !u.tooOld {
                        Button(L("稍後")) { model.closeUpdate() }.glassButton()
                    }
                }
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

// MARK: - Pickers

/// Every subscription (each one is a hub).
struct HostPicker: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.state.profiles) { p in
                        Button {
                            if p.id != model.state.activeId { model.select(profile: p.id) }
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).foregroundStyle(.primary)
                                    Text([p.place, p.host, L("\(p.nodes.count) 條線路")].compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if p.id == model.state.activeId {
                                    Image(systemName: "checkmark").foregroundStyle(Color.brand).fontWeight(.semibold)
                                }
                            }
                        }
                    }
                } footer: {
                    if model.state.connected {
                        Text(L("連接中切換主機會自動重新連接。"))
                    }
                }
            }
            .navigationTitle(L("選擇主機"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    BarButton(L("完成"), symbol: "checkmark") { dismiss() }
                }
            }
        }
    }
}

/// Selection mode and the lines of the host in use.
struct LinePicker: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let s = model.state
        let cond = condition(s)
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label(networkName(s.networkType), systemImage: networkSymbol(s.networkType))
                        Spacer()
                        Circle().fill(cond.1).frame(width: 8, height: 8)
                        Text(cond.0).foregroundStyle(cond.1)
                    }
                    if s.connected {
                        Button {
                            model.evaluate()
                        } label: {
                            HStack {
                                Label(L("重新偵測線路"), systemImage: "dot.radiowaves.left.and.right")
                                Spacer()
                                if s.evaluating { ProgressView() }
                            }
                        }
                        .disabled(s.evaluating)
                    }
                } header: {
                    Text(L("網絡"))
                } footer: {
                    if let help = cond.2 { Text(help) }
                }
                Section {
                    Picker(L("線路選擇"), selection: Binding(
                        get: { s.settings.selection },
                        set: { model.set(["selection": $0]) }
                    )) {
                        Text(L("智能")).tag("smart")
                        Text(L("最低延遲")).tag("auto")
                        Text(L("手動")).tag("manual")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    NodeList { dismiss() }
                } footer: {
                    if !s.connected {
                        Text(L("連接後可以手動選擇線路。"))
                    } else if s.settings.selection == "manual" {
                        Text(L("手動模式：所選線路連不上時才暫時用其他線路。WireGuard 和 OpenVPN 選用了才會啟動和測試。"))
                    }
                }
            }
            .onAppear { model.linesShown() }
            .navigationTitle(L("選擇線路"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    BarButton(L("完成"), symbol: "checkmark") { dismiss() }
                }
            }
        }
    }
}
