import SwiftUI

/// First-time setup of a router (new, or reset): internet, Wi-Fi, its
/// password, the VPN. The same steps as the page the router shows by
/// itself on its setup Wi-Fi.
struct RouterSetupView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String

    private enum Step: Int { case wan, wifi, password, vpn, done }

    @StateObject private var task = RouterTask()
    @State private var info: [String: Any]?
    /// `-setupStep N` in the demo.
    @State private var step = Step(rawValue: UserDefaults.standard.integer(forKey: "setupStep")) ?? .wan
    @State private var f: [String: String] = ["netmask": "255.255.255.0"]
    @State private var proto = WanMode.dhcp
    @State private var bands: [WifiBand] = []
    @State private var together = true
    @State private var mode = DeviceMode.split
    /// The subscription of this device to give the router; "" for a link.
    @State private var profile = ""
    @State private var scanning = false

    private var wan: [String: Any] { info?["wan"] as? [String: Any] ?? [:] }
    private var isUp: Bool { wan["up"] as? Bool == true }
    private var hasWifi: Bool { info?["wifi"] as? Bool == true }

    private func field(_ k: String) -> Binding<String> { Binding(get: { f[k] ?? "" }, set: { f[k] = $0 }) }
    private func v(_ k: String) -> String { (f[k] ?? "").trimmingCharacters(in: .whitespaces) }

    private var title: String {
        switch step {
        case .wan: L("連接寬頻")
        case .wifi: L("設定 Wi-Fi")
        case .password: L("路由器密碼")
        case .vpn: L("加入 VPN")
        case .done: L("設定完成")
        }
    }

    private var action: String {
        switch step {
        case .wan: isUp ? L("下一步") : L("略過")
        case .vpn: L("完成設定")
        case .done: L("關閉")
        default: L("下一步")
        }
    }

    var body: some View {
        RouterForm(title: title, task: task, loading: info == nil) {
            switch step {
            case .wan: wanRows
            case .wifi: wifiRows
            case .password: passwordRows
            case .vpn: vpnRows
            case .done: doneRows
            }
            Section {
                Button(action: next) {
                    Text(action).fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(task.busy)
                if step != .wan, step != .done {
                    Button { go(-1) } label: { Text(L("上一步")).frame(maxWidth: .infinity) }.disabled(task.busy)
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        .task { await poll() }
        #if os(iOS)
        .sheet(isPresented: $scanning) {
            ScannerView { text in
                scanning = false
                f["link"] = text
            }
        }
        #endif
    }

    // MARK: Steps

    @ViewBuilder
    private var wanRows: some View {
        Section {
            ValueRow(L("狀態"), wanText(wan), color: isUp ? .green : .orange)
            if isUp { ValueRow("IP", wan["ip"] as? String ?? "") }
        }
        if !isUp, wan["present"] as? Bool == true {
            Section {
                Picker(L("上網方式"), selection: $proto) { ForEach(WanMode.allCases) { Text($0.label).tag($0) } }
                if proto == .pppoe {
                    FieldLine(L("用戶名"), field("username"))
                    FieldLine(L("密碼"), field("password"))
                }
                if proto == .fixed {
                    FieldLine(L("IP 地址"), field("ipaddr"), kind: .number)
                    FieldLine(L("子網掩碼"), field("netmask"), kind: .number)
                    FieldLine(L("閘道"), field("gateway"), kind: .number)
                    FieldLine("DNS", field("dns"), prompt: L("選填"), kind: .number)
                }
                Button(L("連接"), action: connect).disabled(task.busy)
            } footer: {
                Text(L("不肯定的話選自動。寬頻商給了你用戶名和密碼，就選 PPPoE。"))
            }
        }
    }

    private var wifiRows: some View {
        WifiBandRows(bands: $bands, together: $together, note: L("密碼最少 8 個字。"))
    }

    /// The names the router will show, one for each when they differ.
    private var names: [WifiBand] { together ? Array(bands.prefix(1)) : bands.filter(\.enabled) }

    private var wifiError: String? {
        guard bands.contains(where: \.enabled) else { return L("要最少開啟一個 Wi-Fi 頻段") }
        for b in names {
            let ssid = b.ssid.trimmingCharacters(in: .whitespaces)
            if ssid.isEmpty { return L("請輸入 Wi-Fi 名稱") }
            if ssid.utf8.count > 32 { return L("名稱太長，最多 32 個英文字母或 10 個中文字") }
            if b.key.range(of: "^[ -~]{8,63}$", options: .regularExpression) == nil { return L("密碼要 8 至 63 個英文字母、數字或符號") }
        }
        return nil
    }

    private var passwordRows: some View {
        Section {
            FieldLine(L("路由器密碼"), field("router"))
        } footer: {
            Text(info?["password_set"] as? Bool == true ? L("已經有密碼。留空就保留現在的密碼。") : L("用來登入路由器和重設設定，不是 Wi-Fi 密碼。最少 6 個字。"))
        }
    }

    @ViewBuilder
    private var vpnRows: some View {
        let profiles = model.state.profiles
        if info?["configured"] as? Bool != true {
            Section {
                if !profiles.isEmpty {
                    Picker(L("使用"), selection: $profile) {
                        ForEach(profiles) { Text($0.name).tag($0.id) }
                        Text(L("其他連結")).tag("")
                    }
                }
                if profile.isEmpty {
                    FieldLine(L("連結"), field("link"), prompt: "vpnhub://import?…")
                    #if os(iOS)
                    Button(L("掃描二維碼")) { scanning = true }
                    #endif
                }
            } header: {
                Text(L("訂閱"))
            } footer: {
                Text(L("未有連結可以留空，之後再加。"))
            }
        }
        Section {
            Picker(L("裝置的上網方式"), selection: $mode) {
                ForEach([DeviceMode.split, .global, .direct]) { Text($0.label).tag($0) }
            }
        } footer: {
            Text(mode.help)
        }
    }

    @ViewBuilder
    private var doneRows: some View {
        Section { Text(hasWifi ? L("路由器正在換上新的 Wi-Fi，約 20 秒。到系統設定連接它，再返回這裏。") : L("路由器正在套用設定，約 20 秒。")) }
        if hasWifi {
            ForEach(names) { b in
                Section(together ? "" : b.name) {
                    ValueRow(L("名稱"), b.ssid.trimmingCharacters(in: .whitespaces))
                    ValueRow(L("密碼"), b.key)
                    Button(L("複製密碼")) { copyText(b.key) }
                }
            }
        }
    }

    // MARK: Actions

    /// Follows the broadband while it connects, and looks for the router
    /// again when it is set up (RouterView then shows its own page).
    private func poll() async {
        if profile.isEmpty { profile = model.state.activeId ?? "" }
        while !Task.isCancelled {
            if info == nil || (step == .wan && !task.busy) {
                do {
                    let j = try await model.routerGet(routerID, "setup")
                    if j["setup"] as? Bool == true {
                        if bands.isEmpty { bands = (j["radios"] as? [[String: Any]] ?? []).map(WifiBand.init) }
                        if model.demo { fillDemo() }
                        info = j
                    }
                } catch {
                    if info == nil { task.error = error.localizedDescription }
                }
            } else if step == .done {
                _ = try? await model.backend.call("scanRouter", nil)
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    /// For the screenshots; `-setupEach YES`: a name for each band.
    private func fillDemo() {
        guard step != .wan, bands.first?.ssid == "" else { return }
        together = !UserDefaults.standard.bool(forKey: "setupEach")
        for i in bands.indices {
            bands[i].ssid = i == 0 ? "Lok Home" : "Lok Home 5G"
            bands[i].key = "coffee-2026"
            if i > 0 { bands[i].channel = "149" }
        }
        f["router"] = "router-admin"
    }

    private func go(_ by: Int) {
        task.error = nil
        var n = step.rawValue + by
        if n == Step.wifi.rawValue, !hasWifi { n += by }
        step = Step(rawValue: n) ?? step
    }

    private func matches(_ k: String, _ pattern: String) -> Bool { (f[k] ?? "").range(of: pattern, options: .regularExpression) != nil }

    private func next() {
        switch step {
        case .wan:
            go(1)
        case .wifi:
            if let e = wifiError { task.error = e } else { go(1) }
        case .password:
            let keep = (f["router"] ?? "").isEmpty && info?["password_set"] as? Bool == true
            if keep || matches("router", "^[ -~]{6,100}$") {
                go(1)
            } else {
                task.error = L("密碼要最少 6 個英文字母、數字或符號")
            }
        case .vpn:
            finish()
        case .done:
            dismiss()
        }
    }

    private func connect() {
        task.run {
            var b: [String: Any] = ["proto": proto.rawValue, "password": f["password"] ?? ""]
            for k in ["username", "ipaddr", "netmask", "gateway", "dns"] { b[k] = v(k) }
            try await model.routerPost(routerID, "setup_wan", b)
            model.say(L("正在連接"))
        }
    }

    private func finish() {
        task.run {
            var link = ""
            if info?["configured"] as? Bool != true {
                link = profile.isEmpty ? v("link") : try await model.router(routerID, "profileLink", ["profile": profile]) as? String ?? ""
            }
            try await model.routerPost(routerID, "setup_finish", [
                "radios": hasWifi ? WifiBand.json(bands, together: together) : [], "password": f["router"] ?? "",
                "link": link, "default_mode": mode.rawValue, "tz_offset": TimeZone.current.secondsFromGMT() / 60,
            ])
            step = .done
        }
    }
}
