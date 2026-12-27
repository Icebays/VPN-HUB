import SwiftUI

// The VPN-HUB router this device controls over the LAN (see
// lib/router_client.dart for the API, which the Dart side calls).

func protoLabel(_ p: String) -> String {
    [
        "vless-reality": "VLESS-Reality",
        "vless": "VLESS",
        "vmess": "VMess",
        "trojan": "Trojan",
        "tuic": "TUIC",
        "anytls": "AnyTLS",
        "hysteria2": "Hysteria2",
        "shadowsocks": "Shadowsocks",
        "vmess-ws": "VMess-WS",
        "wireguard": "WireGuard",
        "openvpn": "OpenVPN",
    ][p] ?? p
}

/// How a LAN device goes out.
enum DeviceMode: String, CaseIterable, Identifiable {
    case global, split, direct, hop
    var id: String { rawValue }

    var label: String {
        switch self {
        case .global: L("全局")
        case .split: L("分流")
        case .direct: L("直連")
        case .hop: L("多跳")
        }
    }

    var help: String {
        switch self {
        case .global: L("全部經 VPN")
        case .split: L("國內網站直連，其他經 VPN")
        case .direct: L("不經 VPN")
        case .hop: L("經主機再到出口國家")
        }
    }
}

struct LanDevice: Identifiable, Equatable {
    var mac: String
    var ip: String
    var name: String
    var hostname: String
    var mode: DeviceMode
    var online: Bool
    var paused = false
    /// Without internet now: paused, or in its daily time.
    var blocked = false
    var pausedUntil = 0
    var schedule: DaySchedule?
    /// Bytes [up, down].
    var today = [0, 0]
    var month = [0, 0]
    /// phone, tablet, computer… as guessed by the Dart side.
    var kind = "other"
    var onWifi = false
    var id: String { mac }

    /// The name given in the app, else the device's own.
    var label: String { !name.isEmpty ? name : (!hostname.isEmpty ? hostname : mac.uppercased()) }

    init(_ d: [String: Any]) {
        mac = d["mac"] as? String ?? ""
        ip = d["ip"] as? String ?? ""
        name = d["name"] as? String ?? ""
        hostname = d["hostname"] as? String ?? ""
        mode = DeviceMode(rawValue: d["mode"] as? String ?? "") ?? .split
        online = d["online"] as? Bool ?? false
        paused = d["paused"] as? Bool ?? false
        blocked = d["blocked"] as? Bool ?? false
        pausedUntil = int(d["paused_until"])
        schedule = (d["schedule"] as? [String: Any]).map(DaySchedule.init)
        let u = d["usage"] as? [String: Any]
        today = ints(u?["today"])
        month = ints(u?["month"])
        kind = d["kind"] as? String ?? "other"
        onWifi = d["wifi"] is [String: Any]
    }
}

/// A daily time without internet.
struct DaySchedule: Equatable {
    var enabled = false
    var from = "23:00"
    var to = "07:00"
    /// 0 is Sunday.
    var days: Set<Int> = Set(0...6)

    init() {}

    init(_ d: [String: Any]) {
        enabled = d["enabled"] as? Bool ?? false
        from = d["from"] as? String ?? from
        to = d["to"] as? String ?? to
        if let l = d["days"] as? [Any] { days = Set(l.map { int($0) }) }
    }

    var json: [String: Any] { ["enabled": enabled, "from": from, "to": to, "days": days.sorted()] }
}

/// Numbers from the Dart side (or the demo), whatever they are boxed as.
func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
func ints(_ v: Any?) -> [Int] {
    let l = (v as? [Any] ?? []).map { int($0) }
    return l.count == 2 ? l : [0, 0]
}

struct DomainRules: Equatable {
    var proxy: [String] = []
    var direct: [String] = []
    /// Through the Multi Hop exit; only when the router's profile has one.
    var hop: [String] = []
    var multiHop = false

    init(proxy: [String] = [], direct: [String] = [], hop: [String] = [], multiHop: Bool = false) {
        self.proxy = proxy
        self.direct = direct
        self.hop = hop
        self.multiHop = multiHop
    }

    init(_ d: [String: Any]?) {
        proxy = d?["proxy"] as? [String] ?? []
        direct = d?["direct"] as? [String] ?? []
        hop = d?["hop"] as? [String] ?? []
        multiHop = d?["multi_hop"] as? Bool ?? false
    }

    /// Without [d] on any list.
    func without(_ d: String) -> DomainRules {
        DomainRules(proxy: proxy.filter { $0 != d }, direct: direct.filter { $0 != d }, hop: hop.filter { $0 != d }, multiHop: multiHop)
    }

    /// With [d] on the list named [target] (proxy, direct or hop) only.
    func with(_ d: String, _ target: String) -> DomainRules {
        var r = without(d)
        switch target {
        case "direct": r.direct.append(d)
        case "hop": r.hop.append(d)
        default: r.proxy.append(d)
        }
        return r
    }

    var json: [String: Any] { ["proxy": proxy, "direct": direct, "hop": hop] }
}

// MARK: - Pairing

/// Pairs with a router once: by its admin password or its QR code
/// (LuCI: Services > VPN-HUB client > pairing QR code).
struct PairRouterView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let host: String
    let name: String

    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var scanning = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(L("路由器管理密碼"), text: $password)
                        .textContentType(.password)
                        .focused($focused)
                        .onSubmit(pair)
                        .disabled(busy)
                } header: {
                    Text(L("只需配對一次"))
                } footer: {
                    Text(L("登入 LuCI 用的 root 密碼。配對後可以在 App 查看線路、切換節點和修改路由器設定。"))
                }
                #if os(iOS)
                Section {
                    Button {
                        scanning = true
                    } label: {
                        Label(L("改為掃描二維碼"), systemImage: "qrcode.viewfinder")
                    }
                    .disabled(busy)
                } footer: {
                    Text(L("二維碼在路由器 LuCI「服務 → VPN-HUB 客戶端 → 顯示配對二維碼」。"))
                }
                #endif
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .busyOverlay(busy)
            .navigationTitle(L("配對「\(name)」"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    BarButton(L("取消"), symbol: "xmark", busy: busy) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    BarButton(L("配對"), symbol: "link", busy: busy, action: pair).disabled(password.isEmpty)
                }
            }
            #if os(iOS)
            .sheet(isPresented: $scanning) {
                ScannerView(title: L("掃描路由器配對二維碼")) { text in
                    scanning = false
                    run("pairRouterLink", ["link": text])
                }
            }
            #endif
            .onAppear { focused = true }
        }
        #if os(macOS)
        .frame(width: 360, height: 340)
        #endif
    }

    private func pair() {
        guard !password.isEmpty else { return }
        run("pairRouter", ["host": host, "password": password])
    }

    private func run(_ method: String, _ args: [String: Any]) {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                let r = try await model.backend.call(method, args) as? [String: Any]
                model.say(L("已和路由器「\(r?["name"] as? String ?? name)」配對"))
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - The router's page

/// The pages behind the rows.
enum RouterPage: String {
    case wifi, guest, qr, wan, services, ports, ddns, vpns, mode, password, reset, notices, backups, diagnose, lan, routes, clock, log
}

/// A paired router: 總覽 (how it is), 一般 (what people change) and 進階.
/// In its first-time setup, the steps of that instead.
struct RouterView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    /// Stays on once the router is seen in setup, until it is back with
    /// its new settings: in between it is out of reach.
    @State private var setup = false

    private var name: String { model.state.routers.first { $0.id == routerID }?.name ?? "OpenWrt" }

    var body: some View {
        Group {
            if setup {
                RouterSetupView(routerID: routerID)
            } else {
                RouterMainView(routerID: routerID, name: name)
            }
        }
        .onAppear { look(model.state.lanRouter) }
        .onChange(of: model.state.lanRouter) { look($0) }
    }

    private func look(_ r: LanRouterItem?) {
        guard let r, r.id == routerID else { return }
        setup = r.setup
    }
}

struct RouterMainView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    let name: String

    /// `-routerTab N` in the demo.
    @State private var tab = UserDefaults.standard.integer(forKey: "routerTab")
    @State private var status: [String: Any]?
    /// The router itself; nil with [old] when its VPN-HUB is from before
    /// these pages.
    @State private var sys: [String: Any]?
    @State private var old = false
    @State private var devices: [LanDevice] = []
    @State private var defaultMode: DeviceMode?
    @State private var rules = DomainRules()
    @State private var error: String?
    @State private var working = false
    @State private var adding = false
    @State private var forgetting = false
    @State private var rebooting = false
    /// Multi Hop of the router's hub user ({enabled, exit, exits}); the
    /// router asks the hub, so it loads once rather than every poll.
    @State private var hop: [String: Any]?
    @State private var hopError: String?
    @State private var pickingExit = false
    /// The router's VPN-HUB version and the latest release.
    @State private var up: [String: Any]?
    @State private var upError: String?
    @State private var confirmUpgrade = false
    @State private var pending: PendingChange?
    /// For the screenshots: a page to open at once.
    @State private var opened = false
    /// What the map shows; `-routerSpot N` in the demo.
    @State private var spot = MapSpot(rawValue: UserDefaults.standard.object(forKey: "routerSpot") == nil ? 1 : UserDefaults.standard.integer(forKey: "routerSpot")) ?? .router
    @State private var device: LanDevice?
    /// As a server: how it is.
    @State private var server: RouterMode?
    @State private var addingVpn = false
    @State private var moving = false
    /// The router is trying another place.
    @State private var trying = false

    var body: some View {
        sheets(dialogs(form))
            .task {
                // Poll while the page is open, as the router changes on its own.
                // The hub (Multi Hop) and GitHub (version) can be slow: not in the loop.
                Task { await loadHop() }
                Task { await loadUpgrade() }
                if model.demo, let p = UserDefaults.standard.string(forKey: "routerPage") {
                    if p == "add" { addingVpn = true } else { opened = true }
                }
                while !Task.isCancelled {
                    await load()
                    if up?["state"] as? String == "installing" { await loadUpgrade(offline: true) }
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }
            .navigationDestination(isPresented: $opened) {
                page(RouterPage(rawValue: UserDefaults.standard.string(forKey: "routerPage") ?? "") ?? .wifi)
            }
            .navigationDestination(isPresented: Binding(get: { device != nil }, set: { if !$0 { device = nil } })) {
                if let device { deviceView(device) }
            }
    }

    private var form: some View {
        Form {
            Section {
                Picker(L("頁面"), selection: $tab) {
                    Text(L("總覽")).tag(0)
                    Text(L("一般")).tag(1)
                    Text(L("進階")).tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
            if old {
                Section { version } footer: { Text(L("更新後才可以在 App 設定 Wi-Fi、寬頻、端口等。")) }
            }
            if let s = status {
                switch tab {
                case 0: overview(s)
                case 1: general(s)
                default: advanced(s)
                }
            } else if error == nil {
                Section { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30) }
            }
            if tab == 2 {
                Section {
                    if status != nil, !old {
                        NavigationLink { page(.reset) } label: { Text(L("重設路由器")).foregroundStyle(.red) }
                    }
                    Button(L("取消配對"), role: .destructive) { forgetting = true }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(name)
        .pushedPage(name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await load() }
    }

    private func dialogs(_ v: some View) -> some View {
        v
            .confirmationDialog(L("更新路由器到 \(up?["latest"] as? String ?? "")？"), isPresented: $confirmUpgrade, titleVisibility: .visible) {
                Button(L("更新")) {
                    act("upgrade", [:], L("路由器正在更新")) { r in
                        if let r = r as? [String: Any] { up = (up ?? [:]).merging(r) { $1 } }
                    }
                }
                Button(L("取消"), role: .cancel) {}
            } message: {
                Text(L("設定和配對會保留，網絡會中斷約一分鐘。"))
            }
            .confirmationDialog(L("取消配對？"), isPresented: $forgetting, titleVisibility: .visible) {
                Button(L("取消配對"), role: .destructive) {
                    Task {
                        if await model.run("forgetRouter", ["id": routerID]).succeeded { dismiss() }
                    }
                }
                Button(L("保留"), role: .cancel) {}
            } message: {
                Text(L("這部裝置將不能再控制路由器，需要重新配對。"))
            }
            .confirmationDialog(L("重新啟動路由器？"), isPresented: $rebooting, titleVisibility: .visible) {
                Button(L("重新啟動")) { act("post", ["name": "reboot"], L("路由器正在重新啟動")) }
                Button(L("取消"), role: .cancel) {}
            } message: {
                Text(L("網絡會中斷約一分鐘。"))
            }
    }

    private func sheets(_ v: some View) -> some View {
        v
            .sheet(isPresented: $adding) {
                AddDomainSheet(multiHop: rules.multiHop) { domain, target in
                    adding = false
                    saveRules(rules.with(domain, target), L("已加入 \(domain)"))
                }
            }
            .sheet(item: $pending) { p in
                KeepChangeView(routerID: routerID, change: p) { _ in
                    pending = nil
                    Task { await load() }
                }
                .environmentObject(model)
            }
            .sheet(isPresented: $pickingExit) {
                HopExitPicker(
                    current: HopExitItem.one(hop?["exit"])?.id,
                    loader: {
                        let j = try await model.router(routerID, "hop") as? [String: Any]
                        hop = j
                        return HopExitItem.list(j?["exits"])
                    },
                    saver: { id in
                        do {
                            hop = try await model.router(routerID, "setHop", ["exit": id]) as? [String: Any]
                            model.say(id.isEmpty ? L("已取消多跳") : L("路由器已更改出口，正在重新載入設定"))
                            return true
                        } catch {
                            model.say(error.localizedDescription, error: true)
                            return false
                        }
                    }
                )
                .environmentObject(model)
            }
            .sheet(isPresented: $addingVpn) {
                AddVpnSheet(routerID: routerID) { Task { await load() } }
                    .environmentObject(model)
            }
            .sheet(isPresented: $moving) {
                HopExitPicker(
                    current: own?.place?.id, places: true,
                    loader: { try await model.vpnPlaces(routerID, own?.id ?? "") },
                    saver: { place in
                        move(place)
                        return true
                    }
                )
                .environmentObject(model)
            }
    }

    // MARK: What the router has

    /// A VPN-HUB server; it is that or a client, one at a time.
    private var isServer: Bool { status?["mode"] as? String == "server" }

    /// A VPN: a hub's, or one of the router's own.
    private var hasVpn: Bool {
        status?["configured"] as? Bool ?? !(status?["hub"] as? String ?? "").isEmpty
    }

    /// The router's own VPN, when that is the one in use.
    private var own: RouterVpnItem? { RouterVpnItem(status?["vpn"]) }

    /// Known to be outside mainland China, where the rules for its sites
    /// are of no use.
    private var abroad: Bool { !["", "CN"].contains(status?["region"] as? String ?? "") }

    private func move(_ place: String) {
        guard let id = own?.id else { return }
        trying = true
        working = true
        Task {
            defer {
                trying = false
                working = false
            }
            do {
                try await model.changeVpn(routerID, ["id": id, "place": place])
                model.say(L("已更改"))
            } catch {
                model.say(error.localizedDescription, error: true)
            }
            await load()
        }
    }

    private func deviceView(_ d: LanDevice) -> some View {
        RouterDeviceView(
            routerID: routerID, device: d, bypassCN: status?["bypass_cn"] as? Bool != false, multiHop: rules.multiHop, net: sys != nil, vpn: hasVpn, abroad: abroad
        )
    }

    @ViewBuilder
    private func page(_ p: RouterPage) -> some View {
        switch p {
        case .wifi: RouterWifiView(routerID: routerID)
        case .guest: RouterGuestView(routerID: routerID)
        case .qr: RouterQRView(routerID: routerID)
        case .wan: RouterWanView(routerID: routerID)
        case .services: RouterServicesView(routerID: routerID, multiHop: rules.multiHop)
        case .lan: RouterLanView(routerID: routerID, devices: devices)
        case .routes: RouterRoutesView(routerID: routerID)
        case .clock: RouterClockView(routerID: routerID)
        case .log: RouterLogView(routerID: routerID)
        case .ports: RouterPortsView(routerID: routerID, devices: devices, server: status?["mode"] as? String == "server")
        case .ddns: RouterDdnsView(routerID: routerID)
        case .vpns: RouterVpnView(routerID: routerID)
        case .mode: RouterModeView(routerID: routerID)
        case .password: RouterPasswordView(routerID: routerID)
        case .reset: RouterResetView(routerID: routerID, name: name)
        case .notices: RouterNoticesView(routerID: routerID)
        case .backups: RouterBackupsView(routerID: routerID, name: name)
        case .diagnose: RouterDiagnoseView(routerID: routerID)
        }
    }

    private func link(_ title: String, _ p: RouterPage, value: String? = nil, color: Color = .secondary) -> some View {
        NavigationLink {
            page(p)
        } label: {
            ValueRow(title, value ?? "", color: color)
        }
    }

    // MARK: 總覽

    @ViewBuilder
    private func overview(_ s: [String: Any]) -> some View {
        if let p = sys?["pending"] as? [String: Any] {
            Section {
                Button(L("新的 Wi-Fi 設定未確認")) { pending = PendingChange(p) }
            } footer: {
                Text(L("不確認的話，路由器會自動還原。"))
            }
        }
        if let sys, let w = sys["wan"] as? [String: Any] {
            let cond = condition(s)
            Section {
                RouterMap(
                    picked: $spot,
                    devices: L("\(devices.filter(\.online).count) 部在線"),
                    router: hasVpn ? "VPN \(cond.0)" : isServer ? L("伺服器") : L("已開機 \(spanText(int(sys["uptime"])))"),
                    internet: wanText(w),
                    online: w["up"] as? Bool == true,
                    trouble: hasVpn && cond.1 == .red
                )
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            switch spot {
            case .devices: aroundRouter
            case .router: routerNow(s, sys)
            case .internet: internet(sys, w)
            }
        } else {
            vpnNow(s)
        }
    }

    @ViewBuilder
    private var aroundRouter: some View {
        let rest = DeviceOrbit.split(devices).1
        if devices.isEmpty {
            Section { Text(L("未見到任何裝置")).foregroundStyle(.secondary) }
        } else {
            Section {
                VStack(spacing: 6) {
                    DeviceOrbit(devices: devices) { device = $0 }
                    OrbitLegend()
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        if !rest.isEmpty {
            Section(L("其他裝置")) { ForEach(rest) { deviceLink($0) } }
        }
    }

    /// The VPN, or the one way to add one.
    @ViewBuilder
    private func vpnNow(_ s: [String: Any]) -> some View {
        if isServer {
            RouterServerSection(mode: server)
        } else if hasVpn {
            let enabled = s["enabled"] as? Bool != false
            let cond = condition(s)
            Section {
                Toggle("VPN", isOn: Binding(get: { enabled }, set: { v in set("enabled", v, v ? L("已啟用") : L("已停用")) }))
                    .disabled(working)
                if trying { VpnTrying() } else { ValueRow(L("狀態"), cond.0, color: cond.1) }
                if let own, own.places {
                    Button {
                        moving = true
                    } label: {
                        HStack {
                            Text(L("地點")).foregroundStyle(.primary)
                            Spacer()
                            FlagView(code: own.place?.country, width: 24)
                            Text(own.place?.label ?? "").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(working)
                } else {
                    ValueRow(L("線路"), line(s))
                }
                if let hub = s["hub"] as? String, !hub.isEmpty {
                    let title = own == nil ? L("主機") : "VPN"
                    if sys == nil { ValueRow(title, hub) } else { link(title, .vpns, value: hub) }
                }
            }
        } else {
            Section {
                Button {
                    addingVpn = true
                } label: {
                    Label(L("加入 VPN"), systemImage: "plus")
                }
            } footer: {
                Text(L("加入之後，全屋裝置就可以經 VPN 上網。"))
            }
        }
    }

    @ViewBuilder
    private func routerNow(_ s: [String: Any], _ sys: [String: Any]) -> some View {
        vpnNow(s)
        Section {
            if sys["wifi"] as? Bool == true { link(L("Wi-Fi 二維碼"), .qr, value: (sys["ssids"] as? [String])?.first) }
            link(L("通知"), .notices, value: (sys["notice"] as? [String: Any])?["title"] as? String)
        }
        Section(L("路由器")) {
            if let m = sys["model"] as? String, !m.isEmpty { ValueRow(L("型號"), m) }
            ValueRow(L("系統"), (sys["firmware"] as? String ?? "").split(separator: " ").prefix(2).joined(separator: " "))
            ValueRow(L("開機時間"), spanText(int(sys["uptime"])))
        }
    }

    @ViewBuilder
    private func internet(_ sys: [String: Any], _ w: [String: Any]) -> some View {
        let on = w["up"] as? Bool == true
        let used = ints(sys["today"])
        Section(L("寬頻")) {
            link(L("狀態"), .wan, value: wanText(w), color: on ? .green : .red)
            if on {
                ValueRow("IP", "\(w["ip"] as? String ?? "")\(w["public"] as? Bool == true ? "" : L("（內網）"))")
                ValueRow(L("連接時間"), spanText(int(w["uptime"])))
            }
        }
        Section(L("今日")) {
            ValueRow(L("下載"), bytesText(used[1]))
            ValueRow(L("上載"), bytesText(used[0]))
        }
        Section { link(L("診斷網絡"), .diagnose) }
    }

    private func condition(_ s: [String: Any]) -> (String, Color) {
        if s["enabled"] as? Bool == false { return (L("已關閉"), .secondary) }
        if s["running"] as? Bool != true { return (L("沒有運行"), .red) }
        if s["trying"] as? Bool == true { return (L("測試中"), .orange) }
        return routerCondition((s["state"] as? [String: Any])?["condition"] as? String)
    }

    private func line(_ s: [String: Any]) -> String {
        let current = s["current"] as? String ?? ""
        let nodes = (s["state"] as? [String: Any])?["nodes"] as? [[String: Any]] ?? []
        guard let n = nodes.first(where: { $0["tag"] as? String == current }) else { return current.isEmpty ? L("未連接") : current }
        let ms = n["delay"] == nil ? -1 : int(n["delay"])
        return protoLabel(n["proto"] as? String ?? "") + (ms < 0 ? "" : "  \(ms) ms")
    }

    // MARK: 一般

    @ViewBuilder
    private func general(_ s: [String: Any]) -> some View {
        if let sys, sys["wifi"] as? Bool == true {
            let names = sys["ssids"] as? [String] ?? []
            Section {
                link("Wi-Fi", .wifi, value: names.isEmpty ? L("已關閉") : names.joined(separator: "、"))
                link(L("訪客 Wi-Fi"), .guest)
            }
        }
        deviceSection
        if hasVpn {
            lines(s)
            Section {
                if own == nil { hopRow }
                if sys != nil { link(L("常用服務"), .services) }
            }
            rulesSection
        }
    }

    @ViewBuilder
    private var deviceSection: some View {
        let sorted = devices.sorted {
            $0.online != $1.online ? $0.online : $0.label.lowercased() < $1.label.lowercased()
        }
        Section(L("裝置")) {
            if sorted.isEmpty { Text(L("未見到任何裝置")).foregroundStyle(.secondary) }
            ForEach(sorted) { d in
                deviceLink(d)
            }
            if hasVpn, let m = defaultMode {
                Picker(L("新裝置"), selection: Binding(get: { m }, set: { v in
                    act("post", ["name": "default_mode", "body": ["mode": v.rawValue]], L("新裝置會用\(v.label)"))
                })) {
                    ForEach([DeviceMode.split, .global, .direct]) { Text($0.label).tag($0) }
                }
                .disabled(working)
            }
        }
    }

    private func deviceLink(_ d: LanDevice) -> some View {
        NavigationLink { deviceView(d) } label: { deviceRow(d) }
    }

    private func deviceRow(_ d: LanDevice) -> some View {
        let state = d.blocked ? (d.paused ? L("已暫停") : L("定時斷網")) : (hasVpn ? d.mode.label : "")
        let under = (d.online ? d.ip : L("離線")) + (d.today[1] > 0 ? L("  今日 \(bytesText(d.today[1]))") : "")
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(d.label).lineLimit(1)
                Text(under).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(state).foregroundStyle(d.blocked ? Color.red : Color.secondary)
        }
    }

    @ViewBuilder
    private func lines(_ s: [String: Any]) -> some View {
        let st = s["state"] as? [String: Any] ?? [:]
        let nodes = st["nodes"] as? [[String: Any]] ?? []
        let running = s["running"] as? Bool == true
        let current = s["current"] as? String ?? ""
        let selection = s["selection"] as? String ?? "smart"
        Section {
            Picker(L("選擇方式"), selection: Binding(get: { selection }, set: { v in
                if v == "manual" {
                    model.say(L("在下面點選一條線路就是手動"))
                } else {
                    act("select", ["node": v], v == "smart" ? L("已改為智能選擇") : L("已改為最低延遲"))
                }
            })) {
                Text(L("智能")).tag("smart")
                Text(L("最低延遲")).tag("auto")
                Text(L("手動")).tag("manual")
            }
            .disabled(working)
            ForEach(nodes.indices, id: \.self) { i in
                let tag = nodes[i]["tag"] as? String ?? ""
                Button {
                    act("select", ["node": tag], L("已切換（手動模式）"))
                } label: {
                    nodeRow(nodes[i], current: tag == current)
                }
                .buttonStyle(.plain)
                .disabled(!running || tag == current || working)
            }
        } header: {
            HStack {
                Text(L("線路"))
                Spacer()
                Button(L("偵測")) { act("check", [:], L("路由器正在偵測，約 15 秒")) }
                    .font(.footnote.weight(.semibold))
                    .disabled(working)
            }
        }
    }

    private func nodeRow(_ n: [String: Any], current: Bool) -> some View {
        let delay = n["delay"] == nil ? -1 : int(n["delay"])
        let proto = protoLabel(n["proto"] as? String ?? "")
        return HStack {
            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.brand).opacity(current ? 1 : 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(own == nil ? proto : n["tag"] as? String ?? proto).foregroundStyle(.primary)
                Text("\(own == nil ? "" : proto + " ")\((n["network"] as? String ?? "").uppercased()) \(String(int(n["port"])))\(n["suspect"] as? Bool == true ? L("  疑似被封") : "")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(delay < 0 ? L("逾時") : "\(delay) ms")
                .monospacedDigit()
                .foregroundStyle(delay < 0 ? Color.red : Color.secondary)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var hopRow: some View {
        if let h = hop {
            if h["enabled"] as? Bool == true {
                let exit = HopExitItem.one(h["exit"])
                Button {
                    pickingExit = true
                } label: {
                    HStack {
                        Text(L("多跳出口")).foregroundStyle(.primary)
                        Spacer()
                        if exit != nil { FlagView(code: exit?.country, width: 24) }
                        Text(exit?.label ?? L("未選擇")).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(working)
            } else {
                ValueRow(L("多跳出口"), L("管理員未開啟"))
            }
        } else if hopError != nil {
            Button {
                Task { await loadHop() }
            } label: {
                ValueRow(L("多跳出口"), L("讀取失敗"))
            }
            .buttonStyle(.plain)
        } else {
            ValueRow(L("多跳出口"), "…")
        }
    }

    private var rulesSection: some View {
        Section {
            if rules.proxy.isEmpty, rules.direct.isEmpty, rules.hop.isEmpty { Text(L("沒有規則")).foregroundStyle(.secondary) }
            ruleRows(rules.proxy, L("經 VPN"))
            ruleRows(rules.direct, L("不經 VPN"))
            ruleRows(rules.hop, L("多跳"))
        } header: {
            HStack {
                Text(L("網域規則"))
                Spacer()
                Button(L("新增")) { adding = true }
                    .font(.footnote.weight(.semibold))
                    .disabled(working)
            }
        } footer: {
            Text(L("設為直連的裝置不受規則影響。"))
        }
    }

    private func ruleRows(_ list: [String], _ to: String) -> some View {
        ForEach(list, id: \.self) { d in
            HStack {
                Text(d).lineLimit(1)
                Spacer()
                Text(to).foregroundStyle(.secondary)
                Button(role: .destructive) {
                    saveRules(rules.without(d), L("已刪除 \(d)"))
                } label: {
                    Image(systemName: "minus.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
                .accessibilityLabel(L("刪除"))
                .disabled(working)
            }
        }
    }

    // MARK: 進階

    @ViewBuilder
    private func advanced(_ s: [String: Any]) -> some View {
        Section(L("網絡")) {
            if let sys {
                let proto = (sys["wan"] as? [String: Any])?["proto"] as? String ?? ""
                link(L("寬頻"), .wan, value: WanMode(rawValue: proto)?.label)
                link(L("內網"), .lan, value: sys["lan_ip"] as? String)
                link(L("端口開放"), .ports)
                link("DDNS", .ddns)
                link(L("靜態路由"), .routes)
            }
            if let host = model.state.routers.first(where: { $0.id == routerID })?.host, let url = URL(string: "http://\(host)/") {
                Link(destination: url) { ValueRow(L("路由器網頁"), host) }
                    .foregroundStyle(.primary)
            }
        }
        if hasVpn { vpnSection(s) }
        Section(L("系統")) {
            if let m = s["mode"] as? String { link(L("這部路由器用作"), .mode, value: modeName(m)) }
            if sys != nil {
                link(L("通知"), .notices)
                link(L("備份"), .backups)
                link(L("路由器密碼"), .password)
                link(L("時間和定時重啟"), .clock)
                link(L("系統日誌"), .log)
            }
            if !old { version }
            if sys != nil {
                Button(L("重新啟動")) { rebooting = true }.disabled(working)
            }
        }
    }

    private func vpnSection(_ s: [String: Any]) -> some View {
        Section("VPN") {
            if sys != nil { link(L("這部路由器的 VPN"), .vpns, value: s["hub"] as? String) }
            if own == nil || own?.kind == "links" {
                Button(L("更新訂閱")) { act("update", [:], L("路由器正在更新訂閱")) }
            }
            Picker(L("智能選擇偏好"), selection: Binding(get: { s["preference"] as? String ?? "balanced" }, set: { v in set("preference", v, L("已更新偏好")) })) {
                Text(L("平衡")).tag("balanced")
                Text(L("速度優先")).tag("speed")
                Text(L("隱蔽優先")).tag("stealth")
            }
            Toggle(isOn: Binding(get: { !abroad && s["bypass_cn"] as? Bool != false }, set: { v in set("bypass_cn", v, L("已更新，路由器正在重新連接")) })) {
                Text(L("國內網站直連"))
                if abroad { Text(L("你不處於中國境內")) }
            }
            .disabled(abroad)
            if own == nil {
                Toggle(isOn: Binding(get: { s["auto_report"] as? Bool != false }, set: { v in set("auto_report", v, L("已更新")) })) {
                    Text(L("自動回報封鎖"))
                    Text(L("線路連續失敗時通知主機換端口"))
                }
            }
        }
        .disabled(working)
    }

    @ViewBuilder
    private var version: some View {
        let installing = up?["state"] as? String == "installing"
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("路由器版本"))
                Text(upgradeText(installing)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if installing {
                ProgressView()
            } else if up?["available"] as? Bool == true {
                Button(L("更新")) { confirmUpgrade = true }.buttonStyle(.borderedProminent).disabled(working)
            } else if up != nil {
                Button {
                    Task { await loadUpgrade() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L("檢查更新"))
            }
        }
    }

    private func upgradeText(_ installing: Bool) -> String {
        if upError == "404" { return L("這個版本不支援一鍵更新。請用 SSH 再執行一次安裝指令。") }
        guard let u = up else { return upError == nil ? L("正在檢查更新…") : L("讀取失敗") }
        if installing { return L("正在更新，約一分鐘") }
        let latest = u["latest"] as? String ?? ""
        let cur = (u["current"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? L("未知")
        if let err = u["error"] as? String, !err.isEmpty { return L("上次更新失敗：\(err)") }
        return u["available"] as? Bool == true ? L("\(cur)，可更新到 \(latest)") : cur
    }

    // MARK: Calls

    private func loadHop() async {
        do {
            hop = try await model.router(routerID, "hop") as? [String: Any]
            hopError = nil
        } catch {
            hopError = error.localizedDescription
        }
    }

    private func loadUpgrade(offline: Bool = false) async {
        do {
            var j = try await model.router(routerID, "upgradeStatus", offline ? ["offline": true] : [:]) as? [String: Any] ?? [:]
            if offline, let latest = up?["latest"] as? String {
                // Keep the release found before; done once it is installed.
                j["latest"] = latest
                j["available"] = !latest.isEmpty && (j["current"] as? String) != latest
                if j["state"] as? String != "installing" { old = false }
            }
            up = j
            upError = nil
        } catch {
            upError = (error as? BackendError)?.code ?? "failed"
        }
    }

    private func load() async {
        do {
            let s = try await model.router(routerID, "status") as? [String: Any]
            if !old {
                do {
                    sys = try await model.routerGet(routerID, "system")
                } catch let e as BackendError where e.code == "404" {
                    old = true
                } catch {}
            }
            if s?["mode"] as? String == "server", let m = try? await model.routerGet(routerID, "mode") { server = RouterMode(m) }
            status = s
            error = nil
            // Older routers have no LAN API: keep the page without it.
            if let lan = try? await model.router(routerID, "lan") as? [String: Any] {
                let list = (lan["devices"] as? [[String: Any]] ?? []).map(LanDevice.init)
                if list != devices { devices = list }
                let r = DomainRules(lan["rules"] as? [String: Any])
                if r != rules { rules = r }
                defaultMode = (lan["default_mode"] as? String).flatMap(DeviceMode.init(rawValue:))
            }
        } catch {
            if Task.isCancelled { return }
            let text = error.localizedDescription
            self.error = text.isEmpty ? L("連不上路由器，請確認已連上它的 Wi-Fi") : text
        }
    }

    private func act(_ op: String, _ args: [String: Any], _ done: String, after: (@MainActor (Any?) -> Void)? = nil) {
        working = true
        Task {
            defer { working = false }
            do {
                let r = try await model.router(routerID, op, args)
                after?(r)
                model.say(done)
                try? await Task.sleep(nanoseconds: 600_000_000)
                await load()
            } catch {
                model.say(error.localizedDescription, error: true)
            }
        }
    }

    private func set(_ key: String, _ value: Any, _ done: String) {
        act("settings", ["values": [key: value]], done)
    }

    private func saveRules(_ r: DomainRules, _ done: String) {
        act("domains", ["rules": r.json], done) { saved in
            rules = DomainRules(saved as? [String: Any])
        }
    }
}

func routerCondition(_ c: String?) -> (String, Color) {
    switch c {
    case "normal": (L("正常"), .green)
    case "udpRestricted": (L("UDP 受限"), .orange)
    case "serverUnreachable": (L("主機連不到"), .red)
    case "offline": (L("沒有網絡"), .red)
    default: (L("運行中"), .green)
    }
}

// MARK: - Adding a domain

struct AddDomainSheet: View {
    @Environment(\.dismiss) private var dismiss
    var multiHop = false
    /// The domain and its list: proxy, direct or hop.
    let onAdd: (String, String) -> Void

    @State private var text = ""
    @State private var target = "proxy"
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("網域或 IP，例如 netflix.com"), text: $text)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                        .onSubmit(submit)
                } footer: {
                    Text(error ?? L("包括所有子網域，例如 netflix.com 亦包括 www.netflix.com。"))
                        .foregroundStyle(error == nil ? Color.secondary : Color.red)
                }
                Section {
                    Picker("", selection: $target) {
                        Text(L("經 VPN")).tag("proxy")
                        Text(L("不經 VPN")).tag("direct")
                        if multiHop { Text(L("經多跳出口")).tag("hop") }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(L("新增網域規則"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { BarButton(L("取消"), symbol: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { BarButton(L("新增"), symbol: "plus", action: submit) }
            }
        }
        .presentationDetents([.medium])
        #if os(macOS)
        .frame(width: 360, height: 280)
        #endif
    }

    private func submit() {
        guard let d = Self.clean(text) else {
            error = L("請輸入網域（例如 netflix.com）或 IP")
            return
        }
        onAdd(d, target)
    }

    /// "https://www.Netflix.com/title" → "www.netflix.com"; IPs and
    /// CIDRs stay as they are (as lib/ui/router_rules.dart).
    static func clean(_ raw: String) -> String? {
        var v = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        v = v.replacingOccurrences(of: "^[a-z]+://", with: "", options: .regularExpression)
        if !matches(v, ip) {
            v = String(v.split(separator: "/", omittingEmptySubsequences: false).first ?? "")
            v = v.replacingOccurrences(of: ":[0-9]+$", with: "", options: .regularExpression)
        }
        v = v.replacingOccurrences(of: "^\\*?\\.", with: "", options: .regularExpression)
        return matches(v, domain) || matches(v, ip) ? v : nil
    }

    private static let domain = "^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z0-9]([a-z0-9-]*[a-z0-9])?$"
    private static let ip = "^([0-9]{1,3}\\.){3}[0-9]{1,3}(/[0-9]{1,2})?$|^[0-9a-f:]+:[0-9a-f:]*(/[0-9]{1,3})?$"

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }
}
