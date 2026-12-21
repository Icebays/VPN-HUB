import SwiftUI

// The VPN-HUB router this device controls over the LAN (see
// lib/router_client.dart for the API, which the Dart side calls).

func protoLabel(_ p: String) -> String {
    [
        "vless-reality": "VLESS-Reality",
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
        case .global: "全局"
        case .split: "分流"
        case .direct: "直連"
        case .hop: "多跳"
        }
    }

    var help: String {
        switch self {
        case .global: "所有流量都經 VPN"
        case .split: "跟路由器的分流規則"
        case .direct: "不經 VPN，走普通網絡"
        case .hop: "經主機再到多跳出口國家"
        }
    }

    var color: Color {
        switch self {
        case .global: Color.brand
        case .split: .teal
        case .direct: .secondary
        case .hop: .purple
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
    }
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
                    SecureField("路由器管理密碼", text: $password)
                        .textContentType(.password)
                        .focused($focused)
                        .onSubmit(pair)
                        .disabled(busy)
                } header: {
                    Text("只需配對一次")
                } footer: {
                    Text("登入 LuCI 用的 root 密碼。配對後可以在 App 查看線路、切換節點和修改路由器設定。")
                }
                #if os(iOS)
                Section {
                    Button {
                        scanning = true
                    } label: {
                        Label("改為掃描二維碼", systemImage: "qrcode.viewfinder")
                    }
                    .disabled(busy)
                } footer: {
                    Text("二維碼在路由器 LuCI「服務 → VPN-HUB 客戶端 → 顯示配對二維碼」。")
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
            .navigationTitle("配對「\(name)」")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    BarButton("取消", symbol: "xmark", busy: busy) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    BarButton("配對", symbol: "link", busy: busy, action: pair).disabled(password.isEmpty)
                }
            }
            #if os(iOS)
            .sheet(isPresented: $scanning) {
                ScannerView(title: "掃描路由器配對二維碼") { text in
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
                model.say("已和路由器「\(r?["name"] as? String ?? name)」配對")
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - The router's page

struct RouterView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    /// Shown as a sheet (with 完成) rather than pushed.
    var asSheet = true

    @State private var status: [String: Any]?
    @State private var devices: [LanDevice]?
    @State private var rules = DomainRules()
    @State private var error: String?
    @State private var working = false
    @State private var editing: LanDevice?
    @State private var adding = false
    @State private var forgetting = false
    /// Multi Hop of the router's hub user ({enabled, exit, exits}); the
    /// router asks the hub, so it loads once rather than every poll.
    @State private var hop: [String: Any]?
    @State private var hopError: String?
    @State private var pickingExit = false
    /// The router's VPN-HUB version and the latest release.
    @State private var up: [String: Any]?
    @State private var upError: String?
    @State private var confirmUpgrade = false

    private var ref: RouterRef? { model.state.routers.first { $0.id == routerID } }

    var body: some View {
        Form {
            if let error {
                Section {
                    Label(error, systemImage: "wifi.slash").foregroundStyle(.red)
                }
            }
            if let s = status {
                summary(s)
                lines(s)
                hopSection()
                if let devices { lan(devices) }
                settings(s)
                upgradeSection()
            } else if error == nil {
                Section {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .padding(.vertical, 30)
                }
            }
            Section {
                Button("取消配對", role: .destructive) { forgetting = true }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(ref?.name ?? "路由器")
        .modifier(PushedPage(title: ref?.name ?? "路由器", shown: !asSheet))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if asSheet {
                ToolbarItem(placement: .confirmationAction) {
                    BarButton("完成", symbol: "checkmark") { dismiss() }
                }
            }
        }
        .refreshable { await load() }
        .task {
            // Poll while the page is open, as the router changes on its own.
            // The hub (Multi Hop) and GitHub (version) can be slow: not in the loop.
            Task { await loadHop() }
            Task { await loadUpgrade() }
            while !Task.isCancelled {
                await load()
                if up?["state"] as? String == "installing" { await loadUpgrade(offline: true) }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        .sheet(item: $editing) { d in
            DeviceSheet(device: d, bypassCN: status?["bypass_cn"] as? Bool != false, multiHop: rules.multiHop) { mode, name in
                editing = nil
                save(d, mode, name)
            }
        }
        .sheet(isPresented: $adding) {
            AddDomainSheet(multiHop: rules.multiHop) { domain, target in
                adding = false
                let what = target == "hop" ? "經多跳出口" : target == "direct" ? "一定不經 VPN" : "一定經 VPN"
                saveRules(rules.with(domain, target), "\(domain) \(what)")
            }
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
                        model.say(id.isEmpty ? "已取消多跳" : "路由器已更改出口，正在重新載入設定")
                        return true
                    } catch {
                        model.say(error.localizedDescription, error: true)
                        return false
                    }
                }
            )
            .environmentObject(model)
        }
        .confirmationDialog("更新路由器到 \(up?["latest"] as? String ?? "")？", isPresented: $confirmUpgrade, titleVisibility: .visible) {
            Button("更新") {
                act(op: "upgrade", [:], "路由器正在更新") { r in
                    if let r = r as? [String: Any] { up = (up ?? [:]).merging(r) { $1 } }
                }
            }
            Button("稍後", role: .cancel) {}
        } message: {
            Text("路由器會下載新版本並重新安裝 VPN-HUB，設定和配對都會保留。期間網絡會中斷約一分鐘。")
        }
        .confirmationDialog("取消配對？", isPresented: $forgetting, titleVisibility: .visible) {
            Button("取消配對", role: .destructive) {
                Task {
                    if await model.run("forgetRouter", ["id": routerID]).succeeded { dismiss() }
                }
            }
            Button("保留", role: .cancel) {}
        } message: {
            Text("這部裝置將不能再控制路由器，需要重新配對。")
        }
    }

    // MARK: Sections

    @ViewBuilder
    private func summary(_ s: [String: Any]) -> some View {
        let st = s["state"] as? [String: Any] ?? [:]
        let running = s["running"] as? Bool == true
        let enabled = s["enabled"] as? Bool != false
        let current = s["current"] as? String ?? ""
        let (condText, condColor) = routerCondition(st["condition"] as? String)
        Section {
            Toggle(isOn: Binding(get: { enabled }, set: { v in set("enabled", v, v ? "已啟用" : "已停用") })) {
                Label {
                    Text(running ? "整個網絡已經翻牆" : enabled ? "路由器 VPN 沒有運行" : "路由器 VPN 已停用")
                        .font(.headline)
                } icon: {
                    Image(systemName: "wifi.router.fill").foregroundStyle(running ? .green : .secondary)
                }
            }
            .disabled(working)
            HStack(spacing: 6) {
                Tag(text: "網絡\(condText)", color: condColor)
                if !current.isEmpty { Tag(text: current, color: .primary) }
                Tag(text: "伺服器 \(s["hub"] as? String ?? "")", color: .secondary)
            }
        }
    }

    @ViewBuilder
    private func lines(_ s: [String: Any]) -> some View {
        let st = s["state"] as? [String: Any] ?? [:]
        let nodes = st["nodes"] as? [[String: Any]] ?? []
        let running = s["running"] as? Bool == true
        let current = s["current"] as? String ?? ""
        let smart = (s["selection"] as? String ?? "smart") == "smart"
        Section {
            if nodes.isEmpty { Text("尚未偵測").foregroundStyle(.secondary) }
            ForEach(nodes.indices, id: \.self) { i in
                let n = nodes[i]
                let tag = n["tag"] as? String ?? ""
                let delay = (n["delay"] as? NSNumber)?.intValue ?? -1
                Button {
                    act(op: "select", ["node": tag], "已切換（手動模式）")
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(protoLabel(n["proto"] as? String ?? "")).foregroundStyle(.primary)
                            Text("\((n["network"] as? String ?? "").uppercased()) \(String(describing: n["port"] ?? ""))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if tag == current { Tag(text: "使用中", color: Color.brand) }
                        if smart && tag == st["best"] as? String { Tag(text: "最佳", color: Color.brand) }
                        if n["suspect"] as? Bool == true { Tag(text: "疑似被封", color: .red) }
                        Text(delay < 0 ? "逾時" : "\(delay) ms")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(delay < 0 ? Color.red : Color.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!running || tag == current || working)
            }
        } header: {
            HStack {
                Text("線路")
                Spacer()
                Button {
                    act(op: "check", [:], "路由器正在偵測，約 15 秒")
                } label: {
                    Label("立即偵測", systemImage: "dot.radiowaves.left.and.right")
                        .font(.footnote.weight(.semibold))
                }
                .disabled(working)
            }
        }
    }

    @ViewBuilder
    private func lan(_ devices: [LanDevice]) -> some View {
        let sorted = devices.sorted {
            $0.online != $1.online ? $0.online : $0.label.lowercased() < $1.label.lowercased()
        }
        Section {
            if sorted.isEmpty { Text("未見到任何裝置").foregroundStyle(.secondary) }
            ForEach(sorted) { d in
                Button {
                    editing = d
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: d.online ? "laptopcomputer.and.iphone" : "desktopcomputer")
                            .foregroundStyle(d.online ? .primary : .secondary)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.label).foregroundStyle(.primary).lineLimit(1)
                            Text(d.online ? d.ip : "離線").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Tag(text: d.mode.label, color: d.mode.color)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(working)
            }
        } header: {
            HStack {
                Text("裝置")
                Spacer()
                Text("\(devices.filter(\.online).count) 部在線")
            }
        } footer: {
            Text(rules.multiHop
                ? "點選裝置可設定：全局（全部經 VPN）、分流（跟路由器規則）、直連（不用 VPN）或多跳（經主機再到出口國家）。"
                : "點選裝置可設定：全局（全部經 VPN）、分流（跟路由器規則）或直連（不用 VPN）。")
        }

        Section {
            ruleRows("一定經 VPN", rules.proxy)
            ruleRows("一定不經 VPN", rules.direct)
            if rules.multiHop || !rules.hop.isEmpty {
                ruleRows("經多跳出口", rules.hop)
            }
        } header: {
            HStack {
                Text("網域規則")
                Spacer()
                Button {
                    adding = true
                } label: {
                    Label("新增", systemImage: "plus").font(.footnote.weight(.semibold))
                }
                .disabled(working)
            }
        } footer: {
            Text("規則對所有分流和全局裝置生效；設為直連的裝置一律不經 VPN。")
        }
    }

    @ViewBuilder
    private func ruleRows(_ title: String, _ list: [String]) -> some View {
        LabeledContent(title) {
            if list.isEmpty { Text("未有規則") }
        }
        ForEach(list, id: \.self) { d in
            HStack {
                Text(d).font(.body.monospaced())
                Spacer()
                Button(role: .destructive) {
                    saveRules(rules.without(d), "已刪除 \(d)")
                } label: {
                    Image(systemName: "minus.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
                .accessibilityLabel("刪除 \(d)")
                .disabled(working)
            }
            .padding(.leading, 12)
        }
    }

    @ViewBuilder
    private func settings(_ s: [String: Any]) -> some View {
        let selection = s["selection"] as? String ?? "smart"
        let preference = s["preference"] as? String ?? "balanced"
        Section("路由器設定") {
            Picker("線路選擇", selection: Binding(get: { selection }, set: { v in
                if v == "manual" {
                    model.say("在上面的線路列表點選節點即可手動選擇")
                } else {
                    act(op: "select", ["node": v], v == "smart" ? "已改為智能選擇" : "已改為最低延遲")
                }
            })) {
                Text("智能").tag("smart")
                Text("最低延遲").tag("auto")
                Text("手動").tag("manual")
            }
            Picker("智能選擇偏好", selection: Binding(get: { preference }, set: { v in set("preference", v, "已更新偏好") })) {
                Text("平衡").tag("balanced")
                Text("速度優先").tag("speed")
                Text("隱蔽優先").tag("stealth")
            }
            Toggle(isOn: Binding(get: { s["bypass_cn"] as? Bool != false }, set: { v in set("bypass_cn", v, "已更新，路由器正在重新連接") })) {
                Text("國內網站直連")
                Text("中國大陸網站和 IP 不經過代理")
            }
            Toggle(isOn: Binding(get: { s["auto_report"] as? Bool != false }, set: { v in set("auto_report", v, "已更新") })) {
                Text("自動回報封鎖")
                Text("端口或協議連續兩次失敗時通知伺服器更換端口")
            }
            Button {
                act(op: "update", [:], "路由器正在更新訂閱")
            } label: {
                Label("更新訂閱", systemImage: "arrow.triangle.2.circlepath")
            }
        }
        .disabled(working)
    }

    @ViewBuilder
    private func hopSection() -> some View {
        Section("多跳") {
            if let h = hop {
                if h["enabled"] as? Bool == true {
                    let exit = HopExitItem.one(h["exit"])
                    Button {
                        pickingExit = true
                    } label: {
                        HStack(spacing: 12) {
                            FlagView(code: exit?.country, width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(exit?.label ?? "選擇出口").foregroundStyle(.primary)
                                Text(exit.map { e in e.error ?? (e.providerLabel + (e.ready ? "" : " · 準備中")) }
                                    ?? "選好後，把裝置設為「多跳」或加入「經多跳出口」的網域")
                                    .font(.caption)
                                    .foregroundStyle(exit?.error != nil ? Color.orange : Color.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(working)
                } else {
                    Text("管理員未為這部路由器的用戶開啟多跳。可以在「管理 → 伺服器 → 用戶」打開。")
                        .foregroundStyle(.secondary)
                }
            } else if let hopError {
                Button {
                    Task { await loadHop() }
                } label: {
                    Label(hopError, systemImage: "exclamationmark.triangle")
                }
            } else {
                HStack {
                    Text("正在向伺服器查詢…").foregroundStyle(.secondary)
                    Spacer()
                    ProgressView()
                }
            }
        }
    }

    @ViewBuilder
    private func upgradeSection() -> some View {
        let installing = up?["state"] as? String == "installing"
        Section {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("路由器版本")
                    Text(upgradeText(installing)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if installing {
                    ProgressView()
                } else if up?["available"] as? Bool == true {
                    Button("更新") { confirmUpgrade = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(working)
                } else if up != nil {
                    Button {
                        Task { await loadUpgrade() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("檢查更新")
                }
            }
        }
    }

    private func upgradeText(_ installing: Bool) -> String {
        if upError == "old" { return "這部路由器的 VPN-HUB 未支援一鍵更新。請在路由器的 SSH 再執行一次安裝指令，之後就可以在 App 更新。" }
        guard let u = up else { return upError ?? "正在檢查更新…" }
        let latest = u["latest"] as? String ?? ""
        if installing { return latest.isEmpty ? "正在更新，約一分鐘…" : "正在更新到 \(latest)，約一分鐘…" }
        let cur = (u["current"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "未知"
        let err = (u["error"] as? String).flatMap { $0.isEmpty ? nil : "。上次更新失敗：\($0)" } ?? ""
        if u["available"] as? Bool == true { return "目前 \(cur)，有新版本 \(latest)\(err)" }
        return "目前 \(cur)\(latest.isEmpty ? "" : "（已是最新）")\(err)"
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
            }
            up = j
            upError = nil
        } catch {
            let text = error.localizedDescription
            upError = text.contains("太舊") ? "old" : text
        }
    }

    private func load() async {
        do {
            let s = try await model.router(routerID, "status") as? [String: Any]
            status = s
            error = nil
            // Older routers have no LAN API: keep the page without it.
            if let lan = try? await model.router(routerID, "lan") as? [String: Any] {
                let list = (lan["devices"] as? [[String: Any]] ?? []).map(LanDevice.init)
                if list != devices { devices = list }
                let r = DomainRules(lan["rules"] as? [String: Any])
                if r != rules { rules = r }
            }
        } catch {
            let host = ref?.host ?? ""
            let text = error.localizedDescription
            self.error = text.isEmpty ? "連不上路由器（\(host)）。請確認已連上它的 Wi-Fi。" : text
        }
    }

    private func act(op: String, _ args: [String: Any], _ done: String, after: (@MainActor (Any?) -> Void)? = nil) {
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
        act(op: "settings", ["values": [key: value]], done)
    }

    private func save(_ d: LanDevice, _ mode: DeviceMode, _ name: String) {
        let renamed = name != (d.name.isEmpty ? d.hostname : d.name)
        guard mode != d.mode || renamed else { return }
        let who = name.isEmpty ? d.label : name
        var args: [String: Any] = ["mac": d.mac, "mode": mode.rawValue]
        if renamed { args["name"] = name }
        act(op: "device", args, mode == d.mode ? "已改名為「\(who)」" : "「\(who)」改為\(mode.label)，路由器正在套用")
    }

    private func saveRules(_ r: DomainRules, _ done: String) {
        act(op: "domains", ["rules": r.json], done) { saved in
            rules = DomainRules(saved as? [String: Any])
        }
    }
}

func routerCondition(_ c: String?) -> (String, Color) {
    switch c {
    case "normal": ("正常", .green)
    case "udpRestricted": ("UDP 受限", .orange)
    case "serverUnreachable": ("伺服器無法連接", .red)
    case "offline": ("路由器沒有網絡", .red)
    default: ("未偵測", .secondary)
    }
}

// MARK: - Device and domain sheets

struct DeviceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let device: LanDevice
    let bypassCN: Bool
    var multiHop = false
    let onSave: (DeviceMode, String) -> Void

    @State private var mode: DeviceMode
    @State private var name: String

    init(device: LanDevice, bypassCN: Bool, multiHop: Bool = false, onSave: @escaping (DeviceMode, String) -> Void) {
        self.device = device
        self.bypassCN = bypassCN
        self.multiHop = multiHop
        self.onSave = onSave
        _mode = State(initialValue: device.mode)
        _name = State(initialValue: device.name.isEmpty ? device.hostname : device.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名稱", text: $name)
                } footer: {
                    Text([device.ip, device.mac.uppercased()].filter { !$0.isEmpty }.joined(separator: "　"))
                }
                Section("上網方式") {
                    ForEach(DeviceMode.allCases.filter { $0 != .hop || multiHop || device.mode == .hop }) { m in
                        Button {
                            mode = m
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.label).foregroundStyle(.primary)
                                    Text(m == .split && !bypassCN ? "跟路由器的分流規則。「國內網站直連」已關閉，目前等同全局" : m.help)
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if m == mode {
                                    Image(systemName: "checkmark").foregroundStyle(Color.brand).fontWeight(.semibold)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(device.label)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { BarButton("取消", symbol: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    BarButton("儲存", symbol: "checkmark") { onSave(mode, name.trimmingCharacters(in: .whitespaces)) }
                }
            }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(width: 360, height: 420)
        #endif
    }
}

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
                    TextField("網域或 IP，例如 netflix.com", text: $text)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                        .onSubmit(submit)
                } footer: {
                    Text(error ?? "包括所有子網域，例如 netflix.com 亦包括 www.netflix.com。")
                        .foregroundStyle(error == nil ? Color.secondary : Color.red)
                }
                Section {
                    Picker("", selection: $target) {
                        Text("經 VPN").tag("proxy")
                        Text("不經 VPN").tag("direct")
                        if multiHop { Text("經多跳出口").tag("hop") }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            .formStyle(.grouped)
            .navigationTitle("新增網域規則")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { BarButton("取消", symbol: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { BarButton("新增", symbol: "plus", action: submit) }
            }
        }
        .presentationDetents([.medium])
        #if os(macOS)
        .frame(width: 360, height: 280)
        #endif
    }

    private func submit() {
        guard let d = Self.clean(text) else {
            error = "請輸入網域（例如 netflix.com）或 IP"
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
