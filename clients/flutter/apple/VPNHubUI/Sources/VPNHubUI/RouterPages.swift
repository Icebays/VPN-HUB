import CoreImage.CIFilterBuiltins
import SwiftUI

// The pages behind a router's rows. Every one reads its settings from the
// router when opened, and saves with the button at the top.

extension AppModel {
    func routerGet(_ id: String, _ op: String) async throws -> [String: Any] {
        try await router(id, "get", ["name": op]) as? [String: Any] ?? [:]
    }

    @discardableResult
    func routerPost(_ id: String, _ op: String, _ body: [String: Any] = [:]) async throws -> [String: Any] {
        try await router(id, "post", ["name": op, "body": body]) as? [String: Any] ?? [:]
    }
}

/// One request at a time, and its error.
@MainActor
final class RouterTask: ObservableObject {
    @Published var busy = false
    @Published var error: String?

    func run(_ f: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await f()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Title on the left, value on the right.
struct ValueRow: View {
    let title: String
    let value: String
    var color: Color = .secondary

    init(_ title: String, _ value: String, color: Color = .secondary) {
        self.title = title
        self.value = value
        self.color = color
    }

    var body: some View {
        HStack {
            Text(title).foregroundStyle(.primary)
            Spacer(minLength: 12)
            Text(value).foregroundStyle(color).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }
}

/// A text box with its name on the left.
struct FieldLine: View {
    enum Kind { case plain, secret, number }
    let title: String
    @Binding var text: String
    var prompt = ""
    var kind = Kind.plain

    init(_ title: String, _ text: Binding<String>, prompt: String = "", kind: Kind = .plain) {
        self.title = title
        _text = text
        self.prompt = prompt
        self.kind = kind
    }

    var body: some View {
        LabeledContent(title) {
            field
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(kind == .number ? .numbersAndPunctuation : .default)
                #endif
        }
    }

    @ViewBuilder
    private var field: some View {
        if kind == .secret {
            SecureField(title, text: $text, prompt: Text(prompt))
        } else {
            TextField(title, text: $text, prompt: Text(prompt))
        }
    }
}

/// A page with its rows, the error above them, and the button that saves.
struct RouterForm<Content: View>: View {
    let title: String
    @ObservedObject var task: RouterTask
    var loading = false
    var action: String?
    var symbol = "checkmark"
    var onAction: () -> Void = {}
    @ViewBuilder var content: Content

    var body: some View {
        Form {
            if let e = task.error {
                Section { Text(e).foregroundStyle(.red) }
            }
            if !loading {
                content
            } else if task.error == nil {
                Section { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if task.busy, !loading {
                    ProgressView()
                } else if let action {
                    BarButton(action, symbol: symbol, action: onAction).disabled(loading)
                }
            }
        }
        #else
        .modifier(PushedPage(title: title, action: action, busy: task.busy || loading, onAction: onAction))
        #endif
    }
}

// MARK: - Words

enum WanMode: String, CaseIterable, Identifiable {
    case dhcp, pppoe
    case fixed = "static"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dhcp: L("自動取得 IP")
        case .pppoe: L("寬頻撥號（PPPoE）")
        case .fixed: L("固定 IP")
        }
    }
}

/// What the internet side is doing, in a few words.
func wanText(_ w: [String: Any]) -> String {
    if w["present"] as? Bool != true { return L("沒有 WAN 插口") }
    if w["up"] as? Bool == true { return L("已連接") }
    if w["link"] as? Bool != true { return L("網線未插好") }
    if w["proto"] as? String == "pppoe" { return w["error"] as? String == "AUTH_FAILED" ? L("用戶名或密碼不對") : L("正在撥號") }
    return L("正在取得 IP")
}

func encryptionLabel(_ e: String) -> String {
    ["psk2": "WPA2", "sae-mixed": "WPA2 / WPA3", "sae": "WPA3", "none": L("不加密")][e] ?? e
}

func bytesText(_ n: Int) -> String {
    var v = Double(n), i = 0
    let units = ["B", "KB", "MB", "GB", "TB"]
    while v >= 1024, i < units.count - 1 {
        v /= 1024
        i += 1
    }
    return (v < 10 && i > 0 ? String(format: "%.1f", v) : String(Int(v.rounded()))) + " " + units[i]
}

func spanText(_ seconds: Int) -> String {
    let m = seconds / 60, h = m / 60, d = h / 24
    if d > 0 { return L("\(d) 日 \(h % 24) 小時") }
    if h > 0 { return L("\(h) 小時 \(m % 60) 分鐘") }
    return L("\(m) 分鐘")
}

func dayTime(_ seconds: Int) -> String {
    let f = DateFormatter()
    f.dateFormat = "M/d HH:mm"
    return f.string(from: Date(timeIntervalSince1970: Double(seconds)))
}

func pasteText() -> String? {
    #if os(iOS)
    UIPasteboard.general.string
    #else
    NSPasteboard.general.string(forType: .string)
    #endif
}

// MARK: - Keeping a change

struct PendingChange: Identifiable {
    let id: String
    let seconds: Int
    var ssid: String?
    var key: String?

    init(_ d: [String: Any], ssid: String? = nil, key: String? = nil) {
        id = d["id"] as? String ?? ""
        seconds = d["seconds"] == nil ? 300 : int(d["seconds"])
        self.ssid = ssid
        self.key = key
    }
}

/// The router goes back to the old settings unless this device reaches it
/// again on the new ones; this asks until then.
struct KeepChangeView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    let change: PendingChange
    let onEnd: (Bool) -> Void

    @State private var left = 300
    @State private var failed: String?

    private var over: Bool { failed != nil || left <= 0 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if over {
                        Text(failed ?? L("沒有裝置用新設定連回來，路由器已還原。"))
                    } else if let ssid = change.ssid {
                        Text(L("到系統設定連接「\(ssid)」。連上後，新設定會自動保留。"))
                    } else {
                        Text(L("連回路由器後，新設定會自動保留。"))
                    }
                } footer: {
                    if !over { Text(L("\(String(format: "%d:%02d", left / 60, left % 60)) 後還原")) }
                }
                if let key = change.key, !key.isEmpty, !over {
                    Section { Button(L("複製密碼")) { copyText(key) } }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(over ? L("已還原舊設定") : L("重新連接 Wi-Fi"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("關閉")) { onEnd(false) } }
            }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled()
        #if os(macOS)
        .frame(width: 360, height: 300)
        #endif
        .task { await ask() }
    }

    private func ask() async {
        let end = Date().addingTimeInterval(Double(change.seconds))
        left = change.seconds
        var n = 0
        while !Task.isCancelled, !over {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            left = max(0, Int(end.timeIntervalSinceNow))
            n += 1
            guard n % 3 == 0, !model.demo else { continue }
            do {
                try await model.routerPost(routerID, "confirm", ["id": change.id])
                onEnd(true)
                return
            } catch let e as BackendError where e.code == "410" {
                failed = e.message
            } catch {
                // Not on the new Wi-Fi yet.
            }
        }
    }
}

// MARK: - Wi-Fi

/// One radio of the router.
struct WifiBand: Identifiable {
    let id: String
    let band: String
    var enabled: Bool
    var ssid: String
    var key: String
    var encryption: String
    var hidden: Bool
    var channel: String
    var htmode: String
    let channels: [String]
    let htmodes: [String]
    let encryptions: [String]

    init(_ d: [String: Any]) {
        id = d["id"] as? String ?? ""
        band = d["band"] as? String ?? ""
        enabled = d["enabled"] as? Bool ?? false
        ssid = d["ssid"] as? String ?? ""
        key = d["key"] as? String ?? ""
        let encryption = d["encryption"] as? String ?? "psk2"
        self.encryption = encryption
        hidden = d["hidden"] as? Bool ?? false
        let channel = d["channel"].map { "\($0)" } ?? "auto"
        self.channel = channel
        let htmode = d["htmode"] as? String ?? ""
        self.htmode = htmode
        var c = (d["channels"] as? [Any] ?? []).map { "\($0)" }
        if channel != "auto", !c.contains(channel) { c.append(channel) }
        channels = c
        var h = d["htmodes"] as? [String] ?? []
        if !htmode.isEmpty, !h.contains(htmode) { h.append(htmode) }
        htmodes = h
        var e = d["encryptions"] as? [String] ?? ["psk2"]
        if !e.contains(encryption) { e.append(encryption) }
        encryptions = e
    }

    var name: String { ["2g": "2.4 GHz", "5g": "5 GHz", "6g": "6 GHz"][band] ?? band }

    func sameName(_ o: WifiBand) -> Bool { ssid == o.ssid && key == o.key && encryption == o.encryption && hidden == o.hidden }

    /// What the router takes.
    static func json(_ bands: [WifiBand], together: Bool) -> [[String: Any]] {
        bands.map { b in
            let n = together ? bands[0] : b
            var r: [String: Any] = [
                "id": b.id, "enabled": b.enabled, "ssid": n.ssid.trimmingCharacters(in: .whitespaces),
                // 6 GHz has WPA3 only.
                "encryption": b.band == "6g" ? "sae" : n.encryption,
                "hidden": n.hidden, "channel": b.channel,
            ]
            if n.encryption != "none" { r["key"] = n.key }
            if !b.htmode.isEmpty { r["htmode"] = b.htmode }
            return r
        }
    }
}

/// One name for all bands or one for each; channel and width are each
/// band's own.
struct WifiBandRows: View {
    @Binding var bands: [WifiBand]
    @Binding var together: Bool
    var note = ""

    private var one: Bool { together || bands.count == 1 }

    var body: some View {
        if bands.count > 1 {
            Section { Toggle(L("所有頻段共用名稱"), isOn: $together) } footer: { if !one, !note.isEmpty { Text(note) } }
        }
        if one, !bands.isEmpty {
            Section { identity($bands[0]) } footer: { if !note.isEmpty { Text(note) } }
        }
        ForEach($bands) { $b in
            Section(b.name) {
                Toggle(L("開啟"), isOn: $b.enabled)
                if b.enabled {
                    if !one { identity($b) }
                    radio($b)
                }
            }
        }
    }

    @ViewBuilder
    private func identity(_ b: Binding<WifiBand>) -> some View {
        FieldLine(L("名稱"), b.ssid)
        if b.wrappedValue.encryption != "none" { FieldLine(L("密碼"), b.key) }
        Picker(L("加密"), selection: b.encryption) {
            ForEach(b.wrappedValue.encryptions, id: \.self) { Text(encryptionLabel($0)).tag($0) }
        }
        Toggle(L("隱藏名稱"), isOn: b.hidden)
    }

    @ViewBuilder
    private func radio(_ b: Binding<WifiBand>) -> some View {
        Picker(L("頻道"), selection: b.channel) {
            Text(L("自動")).tag("auto")
            ForEach(b.wrappedValue.channels, id: \.self) { Text($0).tag($0) }
        }
        if !b.wrappedValue.htmodes.isEmpty {
            Picker(L("頻道闊度"), selection: b.htmode) {
                ForEach(b.wrappedValue.htmodes, id: \.self) { m in Text("\(m.filter(\.isNumber)) MHz").tag(m) }
            }
        }
    }
}

struct RouterWifiView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var bands: [WifiBand] = []
    @State private var ready = false
    @State private var together = true
    @State private var asking = false
    @State private var pending: PendingChange?

    var body: some View {
        RouterForm(title: "Wi-Fi", task: task, loading: !ready, action: L("儲存"), onAction: { asking = true }) {
            if !bands.isEmpty { WifiBandRows(bands: $bands, together: $together) }
        }
        .task { if !ready { load() } }
        .confirmationDialog(L("更改 Wi-Fi？"), isPresented: $asking, titleVisibility: .visible) {
            Button(L("更改")) { save() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("所有裝置會斷開，要用新設定重新連接。"))
        }
        .sheet(item: $pending) { p in
            KeepChangeView(routerID: routerID, change: p) { kept in
                pending = nil
                if kept {
                    model.say(L("Wi-Fi 已更改"))
                    dismiss()
                } else {
                    load()
                }
            }
            .environmentObject(model)
        }
    }

    private func load() {
        task.run {
            let w = try await model.routerGet(routerID, "wifi")
            bands = (w["radios"] as? [[String: Any]] ?? []).map(WifiBand.init)
            together = bands.count == 1 || bands.allSatisfy { $0.sameName(bands[0]) }
            ready = true
            if let p = w["pending"] as? [String: Any] { pending = PendingChange(p) }
        }
    }

    private func save() {
        guard let first = bands.first else { return }
        let radios = WifiBand.json(bands, together: together)
        task.run {
            let r = try await model.routerPost(routerID, "wifi", ["radios": radios])
            if let p = r["pending"] as? [String: Any] {
                pending = PendingChange(p, ssid: first.ssid, key: first.encryption == "none" ? nil : first.key)
            } else {
                dismiss()
            }
        }
    }
}

/// Guest Wi-Fi: its own network, with no way to the devices at home.
struct RouterGuestView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var ready = false
    @State private var on = false
    @State private var ssid = ""
    @State private var key = ""
    @State private var encryption = "psk2"
    @State private var encryptions = ["psk2"]
    @State private var mode = "direct"

    var body: some View {
        RouterForm(title: L("訪客 Wi-Fi"), task: task, loading: !ready, action: L("儲存"), onAction: save) {
            Section {
                Toggle(L("開啟"), isOn: $on)
            } footer: {
                Text(L("訪客上得到網，但見不到家中的裝置。更改時 Wi-Fi 會短暫中斷。"))
            }
            if on {
                Section {
                    FieldLine(L("名稱"), $ssid)
                    if encryption != "none" { FieldLine(L("密碼"), $key) }
                    Picker(L("加密"), selection: $encryption) {
                        ForEach(encryptions, id: \.self) { Text(encryptionLabel($0)).tag($0) }
                    }
                    Picker(L("上網方式"), selection: $mode) {
                        Text(L("直連")).tag("direct")
                        Text(L("分流")).tag("split")
                        Text(L("全局")).tag("vpn")
                    }
                }
            }
        }
        .task { if !ready { load() } }
    }

    private func load() {
        task.run {
            let w = try await model.routerGet(routerID, "wifi")
            let g = w["guest"] as? [String: Any] ?? [:]
            on = g["enabled"] as? Bool ?? false
            ssid = g["ssid"] as? String ?? ""
            key = g["key"] as? String ?? ""
            encryption = g["encryption"] as? String ?? "psk2"
            mode = g["mode"] as? String ?? "direct"
            encryptions = (w["radios"] as? [[String: Any]])?.first?["encryptions"] as? [String] ?? ["psk2"]
            if !encryptions.contains(encryption) { encryptions.append(encryption) }
            ready = true
        }
    }

    private func save() {
        task.run {
            try await model.routerPost(routerID, "guest", ["enabled": on, "ssid": ssid.trimmingCharacters(in: .whitespaces), "key": key, "encryption": encryption, "mode": mode])
            model.say(on ? L("訪客 Wi-Fi 已開啟") : L("訪客 Wi-Fi 已關閉"))
            dismiss()
        }
    }
}

/// Lets visitors join by scanning.
struct RouterQRView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var nets: [[String: Any]]?
    @State private var index = 0

    var body: some View {
        let list = nets ?? []
        RouterForm(title: L("Wi-Fi 二維碼"), task: task, loading: nets == nil) {
            if list.count > 1 {
                Section {
                    Picker("Wi-Fi", selection: $index) {
                        ForEach(list.indices, id: \.self) { Text(list[$0]["ssid"] as? String ?? "").tag($0) }
                    }
                }
            }
            if list.indices.contains(index) {
                code(list[index])
            } else {
                Section { Text(L("Wi-Fi 已關閉")).foregroundStyle(.secondary) }
            }
        }
        .task {
            guard nets == nil else { return }
            task.run {
                let w = try await model.routerGet(routerID, "wifi")
                var l: [[String: Any]] = []
                for r in w["radios"] as? [[String: Any]] ?? [] where r["enabled"] as? Bool == true {
                    if !l.contains(where: { $0["ssid"] as? String == r["ssid"] as? String }) { l.append(r) }
                }
                if let g = w["guest"] as? [String: Any], g["enabled"] as? Bool == true { l.append(g) }
                nets = l
            }
        }
    }

    private func code(_ n: [String: Any]) -> some View {
        let ssid = n["ssid"] as? String ?? "", key = n["key"] as? String ?? "", enc = n["encryption"] as? String ?? "psk2"
        return Section {
            VStack(spacing: 14) {
                if let img = Self.qr(Self.text(ssid, key, enc, hidden: n["hidden"] as? Bool == true)) {
                    Image(decorative: img, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 220, height: 220)
                        .padding(14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                Text(ssid).font(.title3.weight(.semibold))
                if enc != "none" { Text(key).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
    }

    /// The text of a QR code that joins a phone to a Wi-Fi.
    static func text(_ ssid: String, _ key: String, _ encryption: String, hidden: Bool) -> String {
        func esc(_ s: String) -> String { s.reduce(into: "") { $0 += "\\;,:\"".contains($1) ? "\\\($1)" : "\($1)" } }
        let open = encryption == "none"
        return "WIFI:T:\(open ? "nopass" : "WPA");S:\(esc(ssid));\(open ? "" : "P:\(esc(key));")\(hidden ? "H:true;" : "");"
    }

    static func qr(_ text: String) -> CGImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let o = f.outputImage else { return nil }
        return CIContext().createCGImage(o, from: o.extent)
    }
}

// MARK: - Broadband

struct RouterWanView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var ready = false
    @State private var asking = false
    @State private var mode = WanMode.dhcp
    @State private var f: [String: String] = [:]
    @State private var hasPassword = false
    @State private var ownDNS = false
    @State private var ipv6 = true
    @State private var hasIPv6 = false

    private func field(_ k: String) -> Binding<String> { Binding(get: { f[k] ?? "" }, set: { f[k] = $0 }) }

    var body: some View {
        RouterForm(title: L("寬頻"), task: task, loading: !ready, action: L("儲存"), onAction: { asking = true }) {
            Section {
                Picker(L("上網方式"), selection: $mode) { ForEach(WanMode.allCases) { Text($0.label).tag($0) } }
            }
            account
            Section("DNS") {
                if mode != .fixed { Toggle(L("自訂 DNS"), isOn: $ownDNS) }
                if ownDNS || mode == .fixed { FieldLine("DNS", field("dns"), prompt: "1.1.1.1, 8.8.8.8", kind: .number) }
            }
            Section {
                FieldLine("VLAN", field("vlan"), prompt: L("沒有"), kind: .number)
                FieldLine("MTU", field("mtu"), prompt: L("自動"), kind: .number)
                FieldLine(L("MAC 地址"), field("mac"), prompt: L("預設"))
                if hasIPv6 { Toggle("IPv6", isOn: $ipv6) }
            } header: {
                Text(L("其他"))
            } footer: {
                Text(L("寬頻商沒有要求就不用填。"))
            }
        }
        .task { if !ready { task.run { show(try await model.routerGet(routerID, "wan")) } } }
        .confirmationDialog(L("更改上網方式？"), isPresented: $asking, titleVisibility: .visible) {
            Button(L("更改")) { save() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("互聯網會中斷一陣子。Wi-Fi 不受影響，設定不對可以再改。"))
        }
    }

    @ViewBuilder
    private var account: some View {
        if mode == .pppoe {
            Section(L("寬頻商提供的帳號")) {
                FieldLine(L("用戶名"), field("username"))
                FieldLine(L("密碼"), field("password"), prompt: hasPassword ? L("不變") : "", kind: .secret)
            }
        } else if mode == .fixed {
            Section(L("寬頻商提供的地址")) {
                FieldLine(L("IP 地址"), field("ipaddr"), kind: .number)
                FieldLine(L("子網掩碼"), field("netmask"), prompt: "255.255.255.0", kind: .number)
                FieldLine(L("閘道"), field("gateway"), kind: .number)
            }
        }
    }

    private func show(_ j: [String: Any]) {
        mode = WanMode(rawValue: j["proto"] as? String ?? "") ?? .dhcp
        for k in ["username", "ipaddr", "netmask", "gateway", "mac"] { f[k] = j[k] as? String ?? "" }
        for k in ["vlan", "mtu"] { f[k] = int(j[k]) == 0 ? "" : String(int(j[k])) }
        let dns = j["dns"] as? [String] ?? []
        f["dns"] = dns.joined(separator: ", ")
        ownDNS = !dns.isEmpty
        hasPassword = j["has_password"] as? Bool ?? false
        ipv6 = j["ipv6"] as? Bool ?? false
        hasIPv6 = j["has_ipv6"] as? Bool ?? false
        ready = true
    }

    private func save() {
        func v(_ k: String) -> String { (f[k] ?? "").trimmingCharacters(in: .whitespaces) }
        func number(_ k: String) -> Int { v(k).isEmpty ? 0 : Int(v(k)) ?? -1 }
        var b: [String: Any] = [
            "proto": mode.rawValue, "dns": ownDNS || mode == .fixed ? v("dns") : "",
            "vlan": number("vlan"), "mtu": number("mtu"), "mac": v("mac"),
        ]
        if mode == .pppoe {
            b["username"] = v("username")
            b["password"] = f["password"] ?? ""
        }
        if mode == .fixed { for k in ["ipaddr", "netmask", "gateway"] { b[k] = v(k) } }
        if hasIPv6 { b["ipv6"] = ipv6 }
        task.run {
            try await model.routerPost(routerID, "wan", b)
            model.say(L("已更改，正在連接"))
            dismiss()
        }
    }
}

// MARK: - Services

/// Netflix, banks…: always or never through the VPN.
struct RouterServicesView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    let multiHop: Bool
    @StateObject private var task = RouterTask()
    @State private var list: [[String: Any]]?

    var body: some View {
        RouterForm(title: L("常用服務"), task: task, loading: list == nil) {
            Section {
                ForEach((list ?? []).indices, id: \.self) { i in row((list ?? [])[i]) }
            } footer: {
                Text(L("「跟裝置」即是按每部裝置的上網方式。"))
            }
            .disabled(task.busy)
        }
        .task { if list == nil { task.run { show(try await model.routerGet(routerID, "services")) } } }
    }

    private func show(_ j: [String: Any]) { list = j["services"] as? [[String: Any]] ?? [] }

    private func row(_ s: [String: Any]) -> some View {
        let id = s["id"] as? String ?? "", target = s["target"] as? String ?? "none"
        return Picker(s["name"] as? String ?? id, selection: Binding(get: { target }, set: { v in
            task.run { show(try await model.routerPost(routerID, "services", ["id": id, "target": v])) }
        })) {
            Text(L("跟裝置")).tag("none")
            Text(L("經 VPN")).tag("proxy")
            Text(L("不經 VPN")).tag("direct")
            if multiHop || target == "hop" { Text(L("多跳")).tag("hop") }
        }
    }
}

// MARK: - Ports

struct PortRule: Identifiable {
    var id = ""
    var kind = "forward"
    var name = ""
    var proto = "tcp udp"
    var port = ""
    var ip = ""
    var toPort = ""
    var enabled = true

    init() {}

    init(_ d: [String: Any]) {
        id = d["id"] as? String ?? ""
        kind = d["kind"] as? String ?? kind
        name = d["name"] as? String ?? ""
        proto = d["proto"] as? String ?? proto
        port = d["port"] as? String ?? ""
        ip = d["ip"] as? String ?? ""
        let to = d["to_port"] as? String ?? ""
        toPort = to == port ? "" : to
        enabled = d["enabled"] as? Bool != false
    }
}

func protoName(_ p: String) -> String { ["tcp udp": "TCP + UDP", "tcp": "TCP", "udp": "UDP"][p] ?? p.uppercased() }

/// Ports open from the internet.
struct RouterPortsView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    let devices: [LanDevice]
    @StateObject private var task = RouterTask()
    @State private var info: [String: Any]?
    @State private var adding = false

    var body: some View {
        let rules = (info?["ports"] as? [[String: Any]] ?? []).map(PortRule.init)
        let ip = info?["wan_ip"] as? String ?? ""
        let open = info?["public"] as? Bool == true
        RouterForm(title: L("端口開放"), task: task, loading: info == nil, action: L("新增"), symbol: "plus", onAction: { adding = true }) {
            if info?["public"] as? Bool == false {
                Section {
                    Text(L("WAN 是內網地址（\(ip)），外面連不進來。請把上層路由器改為橋接，或者向寬頻商申請公網 IP。")).foregroundStyle(.orange)
                }
            }
            Section {
                if rules.isEmpty { Text(L("沒有開放端口")).foregroundStyle(.secondary) }
                ForEach(rules) { r in
                    NavigationLink {
                        RouterPortView(routerID: routerID, devices: devices, rule: r, onSaved: { info = $0 })
                    } label: {
                        row(r)
                    }
                }
            } footer: {
                if open { Text(L("外面用 \(ip) 加端口連接。")) }
            }
        }
        .task { task.run { info = try await model.routerGet(routerID, "ports") } }
        .navigationDestination(isPresented: $adding) {
            RouterPortView(routerID: routerID, devices: devices, rule: PortRule(), onSaved: { info = $0 })
        }
    }

    private func row(_ r: PortRule) -> some View {
        let to = r.kind == "open" ? L("路由器") : devices.first { $0.ip == r.ip }?.label ?? r.ip
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name.isEmpty ? r.port : r.name)
                Text("\(protoName(r.proto)) \(r.port) → \(to)\(r.toPort.isEmpty ? "" : ":\(r.toPort)")").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !r.enabled { Text(L("已關閉")).foregroundStyle(.secondary) }
        }
    }
}

struct RouterPortView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    let devices: [LanDevice]
    @State var rule: PortRule
    let onSaved: ([String: Any]) -> Void
    @StateObject private var task = RouterTask()

    var body: some View {
        RouterForm(title: rule.id.isEmpty ? L("新增端口") : L("端口"), task: task, action: L("儲存"), onAction: save) {
            target
            Section {
                Picker(L("協議"), selection: $rule.proto) {
                    ForEach(["tcp udp", "tcp", "udp"], id: \.self) { Text(protoName($0)).tag($0) }
                }
                FieldLine(L("外部端口"), $rule.port, prompt: "8080", kind: .number)
                if rule.kind == "forward" { FieldLine(L("裝置端口"), $rule.toPort, prompt: L("相同"), kind: .number) }
            } footer: {
                Text(L("可以填範圍，例如 5000-5010。裝置會固定使用現在的 IP。"))
            }
            Section {
                FieldLine(L("名稱"), $rule.name, prompt: L("選填"))
                Toggle(L("開啟"), isOn: $rule.enabled)
            }
            if !rule.id.isEmpty {
                Section { Button(L("刪除"), role: .destructive) { send(["delete": rule.id]) } }
            }
        }
    }

    private var target: some View {
        let known = devices.filter { !$0.ip.isEmpty }
        return Section {
            Picker(L("通往"), selection: $rule.kind) {
                Text(L("一部裝置")).tag("forward")
                Text(L("路由器本身")).tag("open")
            }
            if rule.kind == "forward" {
                Picker(L("裝置"), selection: $rule.ip) {
                    if rule.ip.isEmpty { Text(L("選擇")).tag("") }
                    ForEach(known) { Text("\($0.label)  \($0.ip)").tag($0.ip) }
                    if !rule.ip.isEmpty, !known.contains(where: { $0.ip == rule.ip }) { Text(rule.ip).tag(rule.ip) }
                }
            }
        }
    }

    private func save() {
        if rule.kind == "forward", rule.ip.isEmpty {
            task.error = L("請選擇裝置")
            return
        }
        var b: [String: Any] = ["kind": rule.kind, "name": rule.name, "proto": rule.proto, "port": rule.port, "enabled": rule.enabled]
        if !rule.id.isEmpty { b["id"] = rule.id }
        if rule.kind == "forward" {
            b["ip"] = rule.ip
            b["to_port"] = rule.toPort
            if let d = devices.first(where: { $0.ip == rule.ip }) { b["mac"] = d.mac }
        }
        send(b)
    }

    private func send(_ b: [String: Any]) {
        task.run {
            onSaved(try await model.routerPost(routerID, "ports", b))
            dismiss()
        }
    }
}

// MARK: - DDNS

/// A domain that follows the router's address.
struct RouterDdnsView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var j: [String: Any]?
    @State private var f: [String: String] = [:]
    @State private var provider = "cloudflare"
    @State private var on = false
    @State private var v6 = false

    private let providers = [
        ("cloudflare", "Cloudflare"), ("duckdns", "DuckDNS"), ("dynv6", "dynv6"), ("noip", "No-IP"),
        ("dynu", "Dynu"), ("dnspod", "DNSPod"), ("aliyun", L("阿里雲")), ("dyndns2", "DynDNS2"), ("custom", L("自訂網址")),
    ]

    private func field(_ k: String) -> Binding<String> { Binding(get: { f[k] ?? "" }, set: { f[k] = $0 }) }

    var body: some View {
        RouterForm(title: "DDNS", task: task, loading: j == nil, action: L("儲存"), onAction: save) {
            Section { Toggle(L("開啟"), isOn: $on) }
            Section {
                Picker(L("服務商"), selection: $provider) { ForEach(providers, id: \.0) { Text($0.1).tag($0.0) } }
                account
                Toggle("IPv6", isOn: $v6)
            }
            if let j, j["enabled"] as? Bool == true { state(j) }
        }
        .task { if j == nil { task.run { show(try await model.routerGet(routerID, "ddns")) } } }
    }

    @ViewBuilder
    private var account: some View {
        if provider == "custom" {
            FieldLine(L("更新網址"), field("url"), prompt: "https://…{ip}")
        } else {
            FieldLine(L("網域"), field("domain"), prompt: "home.example.com")
            if provider == "dyndns2" { FieldLine(L("伺服器"), field("server")) }
            if ["noip", "dynu", "dyndns2", "aliyun"].contains(provider) {
                let ali = provider == "aliyun"
                FieldLine(ali ? "AccessKey ID" : L("用戶名"), field("username"))
                FieldLine(ali ? "AccessKey Secret" : L("密碼"), field("password"), prompt: j?["has_password"] as? Bool == true ? L("不變") : "", kind: .secret)
            } else {
                if provider == "cloudflare" { CloudflareTokenLink() }
                FieldLine(provider == "dnspod" ? "ID,Token" : "Token", field("token"), prompt: j?["has_token"] as? Bool == true ? L("不變") : "", kind: .secret)
            }
        }
    }

    private func state(_ j: [String: Any]) -> some View {
        let ip = j["ipv4"] as? String ?? "", err = j["error"] as? String ?? "", at = int(j["updated_at"])
        return Section(L("狀態")) {
            ValueRow(L("現在的 IP"), ip.isEmpty ? L("未知") : ip)
            if at > 0 { ValueRow(L("上次更新"), dayTime(at)) }
            if !err.isEmpty { ValueRow(L("錯誤"), err, color: .red) }
        }
    }

    private func show(_ d: [String: Any]) {
        j = d
        if let p = d["provider"] as? String, providers.contains(where: { $0.0 == p }) { provider = p }
        on = d["enabled"] as? Bool ?? false
        v6 = d["v6"] as? Bool ?? false
        for k in ["domain", "zone", "username", "server", "url"] { f[k] = d[k] as? String ?? "" }
        f["token"] = ""
        f["password"] = ""
    }

    private func save() {
        var b: [String: Any] = ["provider": provider, "enabled": on, "ipv6": v6]
        for (k, v) in f where !v.isEmpty || (k != "token" && k != "password") { b[k] = v.trimmingCharacters(in: .whitespaces) }
        task.run {
            let r = try await model.routerPost(routerID, "ddns", b)
            show(r)
            if on, let e = r["error"] as? String, !e.isEmpty { throw BackendError(e) }
            model.say(on ? L("DDNS 已開啟") : L("已儲存"))
        }
    }
}

// MARK: - Subscription

/// A new subscription for the router: one of this device's, a link, or a
/// QR code. The router keeps the old one unless the new one works.
struct RouterImportView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var link = ""
    @State private var scanning = false

    var body: some View {
        RouterForm(title: L("訂閱"), task: task, action: L("導入"), symbol: "square.and.arrow.down", onAction: { send(link: link) }) {
            if task.busy {
                Section { Text(L("路由器正在下載並測試，約半分鐘。")) }
            }
            if !model.state.profiles.isEmpty {
                Section(L("這部裝置的訂閱")) {
                    ForEach(model.state.profiles) { p in
                        Button {
                            run("importProfile", ["profile": p.id])
                        } label: {
                            ValueRow(p.name, p.host)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .disabled(task.busy)
            }
            Section {
                TextField(L("連結"), text: $link, prompt: Text("vpnhub://import?…"), axis: .vertical)
                    .labelsHidden()
                    .lineLimit(2...5)
                    .autocorrectionDisabled()
                Button(L("貼上")) { link = pasteText()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
                #if os(iOS)
                Button(L("掃描二維碼")) { scanning = true }
                #endif
            } header: {
                Text(L("連結"))
            } footer: {
                Text(L("新訂閱用不到的話，路由器會還原舊的。"))
            }
            .disabled(task.busy)
        }
        #if os(iOS)
        .sheet(isPresented: $scanning) {
            ScannerView { text in
                scanning = false
                send(link: text)
            }
        }
        #endif
    }

    private func send(link: String) {
        let l = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if l.isEmpty {
            task.error = L("請貼上連結")
        } else {
            run("post", ["name": "import", "body": ["link": l]])
        }
    }

    private func run(_ op: String, _ args: [String: Any]) {
        task.run {
            var j = try await model.router(routerID, op, args) as? [String: Any] ?? [:]
            var n = 0
            while j["state"] as? String == "running", n < 60 {
                n += 1
                try await Task.sleep(nanoseconds: 2_000_000_000)
                // The router's network restarts with the VPN: it may miss a few.
                if let r = try? await model.routerGet(routerID, "import") { j = r }
            }
            guard j["state"] as? String == "done" else {
                let e = j["error"] as? String ?? ""
                throw BackendError(e.isEmpty ? L("導入未完成，請稍後再看") : e)
            }
            model.say(L("路由器已換用新訂閱"))
            dismiss()
        }
    }
}

// MARK: - Password, reset

/// The router's own (LuCI, SSH) password.
struct RouterPasswordView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var old = ""
    @State private var new = ""
    @State private var again = ""

    var body: some View {
        RouterForm(title: L("路由器密碼"), task: task, action: L("更改"), onAction: save) {
            Section { FieldLine(L("現在的密碼"), $old, kind: .secret) }
            Section {
                FieldLine(L("新密碼"), $new, kind: .secret)
                FieldLine(L("再輸入一次"), $again, kind: .secret)
            } footer: {
                Text(L("最少 6 個字。登入路由器網頁和 SSH 也是用這個密碼。"))
            }
        }
    }

    private func save() {
        task.run {
            if new.count < 6 { throw BackendError(L("新密碼最少 6 個字")) }
            if new != again { throw BackendError(L("兩次輸入的密碼不同")) }
            try await model.routerPost(routerID, "password", ["password": old, "new": new])
            model.say(L("路由器密碼已更改"))
            dismiss()
        }
    }
}

/// Back to the first-time setup; asks for the password.
struct RouterResetView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    let name: String
    @StateObject private var task = RouterTask()
    @State private var password = ""
    @State private var asking = false
    /// The setup Wi-Fi, once the router is on its way there.
    @State private var done: [String: Any]?

    var body: some View {
        RouterForm(title: L("重設路由器"), task: task, action: done == nil ? nil : L("完成"), onAction: finish) {
            if let done {
                after(done)
            } else {
                Section { Text(L("路由器會返回首次設定。Wi-Fi、寬頻帳號、端口、裝置規則、訂閱、密碼和所有配對都會清除，已安裝的套件會保留。")) }
                Section { FieldLine(L("路由器密碼"), $password, kind: .secret) }
                Section {
                    Button(L("重設所有設定"), role: .destructive) {
                        if password.isEmpty { task.error = L("請輸入路由器密碼") } else { asking = true }
                    }
                    .disabled(task.busy)
                }
            }
        }
        #if os(iOS)
        .navigationBarBackButtonHidden(done != nil)
        #endif
        .confirmationDialog(L("重設「\(name)」？"), isPresented: $asking, titleVisibility: .visible) {
            Button(L("重設"), role: .destructive) {
                task.run { done = try await model.router(routerID, "reset", ["password": password]) as? [String: Any] ?? [:] }
            }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("所有設定會清除，不能復原。"))
        }
    }

    @ViewBuilder
    private func after(_ d: [String: Any]) -> some View {
        let ssid = d["ssid"] as? String ?? "", key = d["key"] as? String ?? ""
        Section { Text(L("路由器正在重新啟動，約一分鐘。")) }
        if ssid.isEmpty {
            Section { Text(L("之後用網線連接 LAN 插口，再打開 App 設定")) }
        } else {
            Section(L("之後連接這個 Wi-Fi，再打開 App 設定")) {
                ValueRow(L("名稱"), ssid)
                ValueRow(L("密碼"), key)
                Button(L("複製密碼")) { copyText(key) }
            }
        }
    }

    private func finish() {
        Task {
            _ = try? await model.router(routerID, "drop")
            dismiss()
        }
    }
}

// MARK: - Notices

/// What happened on the router, and where to be told when away.
struct RouterNoticesView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var j: [String: Any]?
    @State private var service = ""
    @State private var target = ""
    @State private var chat = ""
    @State private var kinds: Set<String> = []

    private let kindNames = [("router", L("路由器離線")), ("wan", L("寬頻斷線")), ("vpn", L("VPN 斷線")), ("device", L("有新裝置連入"))]

    var body: some View {
        RouterForm(title: L("通知"), task: task, loading: j == nil, action: L("儲存"), onAction: save) {
            push
            if !service.isEmpty {
                Section {
                    ForEach(kindNames, id: \.0) { k in
                        Toggle(k.1, isOn: Binding(get: { kinds.contains(k.0) }, set: { on in
                            if on { kinds.insert(k.0) } else { kinds.remove(k.0) }
                        }))
                    }
                }
            }
            history
        }
        .task { if j == nil { task.run { show(try await model.routerGet(routerID, "notices")) } } }
    }

    private var push: some View {
        let saved = j?["push"] as? [String: Any]
        let kept = saved?["set"] as? Bool == true && saved?["service"] as? String == service
        return Section {
            Picker(L("服務"), selection: $service) {
                Text(L("關閉")).tag("")
                Text("Bark").tag("bark")
                Text("ntfy").tag("ntfy")
                Text("Telegram").tag("telegram")
            }
            if service == "bark" { FieldLine(L("網址"), $target, prompt: kept ? L("不變") : "https://api.day.app/…") }
            if service == "ntfy" { FieldLine(L("主題"), $target, prompt: kept ? L("不變") : "my-home-8f3k2") }
            if service == "telegram" {
                FieldLine("Token", $target, prompt: kept ? L("不變") : "123456:ABC…")
                FieldLine("Chat ID", $chat, prompt: "123456789", kind: .number)
            }
        } header: {
            Text(L("推送到手機"))
        } footer: {
            switch service {
            case "bark": Text(L("在 Bark App 複製你的推送網址。"))
            case "ntfy": Text(L("在 ntfy App 訂閱一個自己改的主題名稱，再填在這裏。名稱要難猜。"))
            case "telegram": Text(L("用 @BotFather 建立機械人取得 Token，並先向它發一個訊息。"))
            default: Text(L("不在家時也收得到。"))
            }
        }
    }

    private var history: some View {
        let list = j?["notices"] as? [[String: Any]] ?? []
        return Section {
            if list.isEmpty { Text(L("沒有通知")).foregroundStyle(.secondary) }
            ForEach(list.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(list[i]["title"] as? String ?? "")
                    Text("\(dayTime(int(list[i]["time"])))  \(list[i]["text"] as? String ?? "")").font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            HStack {
                Text(L("記錄"))
                Spacer()
                if !list.isEmpty {
                    Button(L("清除")) {
                        task.run {
                            try await model.routerPost(routerID, "notices", ["clear": true])
                            show(try await model.routerGet(routerID, "notices"))
                        }
                    }
                    .font(.footnote.weight(.semibold))
                }
            }
        }
    }

    private func show(_ d: [String: Any]) {
        j = d
        let p = d["push"] as? [String: Any] ?? [:]
        service = p["service"] as? String ?? ""
        chat = p["chat"] as? String ?? ""
        kinds = Set(p["kinds"] as? [String] ?? [])
        target = ""
    }

    private func save() {
        var b: [String: Any] = ["service": service, "kinds": kinds.sorted(), "test": !service.isEmpty]
        let t = target.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { b["target"] = t }
        if service == "telegram" { b["chat"] = chat.trimmingCharacters(in: .whitespaces) }
        task.run {
            show(try await model.routerPost(routerID, "notices", b))
            model.say(service.isEmpty ? L("已關閉推送") : L("已發出一個測試通知"))
        }
    }
}

// MARK: - Backups

/// Copies of the settings on this device.
struct RouterBackupsView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    let name: String
    @StateObject private var task = RouterTask()
    @State private var list: [[String: Any]]?
    @State private var asking: String?
    @State private var pending: PendingChange?

    var body: some View {
        RouterForm(title: L("備份"), task: task, loading: list == nil) {
            Section {
                Button(L("立即備份")) {
                    task.run {
                        list = try await model.router(routerID, "backupNow") as? [[String: Any]]
                        model.say(L("已備份"))
                    }
                }
                .disabled(task.busy)
            } footer: {
                Text(L("備份存在這部裝置，包括 Wi-Fi、裝置、規則、端口、DDNS 和訪客 Wi-Fi。每部路由器最多保留 10 個。"))
            }
            if let list, !list.isEmpty {
                Section { ForEach(list.indices, id: \.self) { row(list[$0]) } }
            }
        }
        .task { if list == nil { task.run { list = try await model.router(routerID, "backups") as? [[String: Any]] ?? [] } } }
        .confirmationDialog(L("還原這個備份？"), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { id in
            Button(L("還原到「\(name)」")) { restore(id) }
            Button(L("刪除備份"), role: .destructive) {
                task.run { list = try await model.router(routerID, "deleteBackup", ["backup": id]) as? [[String: Any]] }
            }
            Button(L("取消"), role: .cancel) {}
        } message: { _ in
            Text(L("Wi-Fi、裝置、規則和端口會換成備份時的設定。"))
        }
        .sheet(item: $pending) { p in
            KeepChangeView(routerID: routerID, change: p) { kept in
                pending = nil
                if kept { model.say(L("已還原")) }
            }
            .environmentObject(model)
        }
    }

    private func row(_ b: [String: Any]) -> some View {
        Button {
            asking = b["id"] as? String
        } label: {
            ValueRow(b["name"] as? String ?? "OpenWrt", dayTime(int(b["time"]) / 1000)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(task.busy)
    }

    private func restore(_ id: String) {
        task.run {
            let r = try await model.router(routerID, "restoreBackup", ["backup": id]) as? [String: Any] ?? [:]
            let skipped = int(r["skipped_ports"])
            model.say(skipped == 0 ? L("已還原") : L("已還原，\(skipped) 個端口不適用於這個網絡，已略過"))
            if let p = r["pending"] as? [String: Any] { pending = PendingChange(p) }
        }
    }
}

// MARK: - Diagnosis

/// Finds where the internet stops, and offers to fix it.
struct RouterDiagnoseView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var j: [String: Any]?
    @State private var rebooting = false

    private let fixNames = [
        "wan": L("重新連接寬頻"), "dns": L("改用公共 DNS"), "service": L("重新啟動 VPN"), "update": L("更新訂閱"),
        "vpn_off": L("暫時關閉 VPN"), "vpn_on": L("開啟 VPN"), "reboot": L("重新啟動路由器"),
    ]

    var body: some View {
        let steps = j?["steps"] as? [[String: Any]] ?? []
        RouterForm(title: L("診斷網絡"), task: task, action: L("再檢查"), symbol: "arrow.clockwise", onAction: { task.run { try await check() } }) {
            if let v = j?["verdict"] as? [String: Any] {
                verdict(v)
            } else {
                Section { Text(task.busy ? L("正在檢查…") : L("未能完成檢查")) }
            }
            if !steps.isEmpty {
                Section {
                    ForEach(steps.indices, id: \.self) { i in
                        let ok = steps[i]["ok"] as? Bool == true
                        HStack {
                            Image(systemName: ok ? "checkmark" : "xmark").fontWeight(.semibold).foregroundStyle(ok ? .green : .red)
                            ValueRow(steps[i]["name"] as? String ?? "", steps[i]["detail"] as? String ?? "")
                        }
                    }
                }
            }
        }
        .task { if j == nil { task.run { try await check() } } }
        .confirmationDialog(L("重新啟動路由器？"), isPresented: $rebooting, titleVisibility: .visible) {
            Button(L("重新啟動")) {
                task.run {
                    try await model.routerPost(routerID, "fix", ["what": "reboot"])
                    dismiss()
                }
            }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("網絡會中斷約一分鐘。"))
        }
    }

    @ViewBuilder
    private func verdict(_ v: [String: Any]) -> some View {
        let fixes = v["fixes"] as? [String] ?? []
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(v["title"] as? String ?? "").font(.title3.weight(.semibold)).foregroundStyle(v["ok"] as? Bool == true ? .green : .red)
                Text(v["text"] as? String ?? "")
            }
            .padding(.vertical, 4)
        }
        if !fixes.isEmpty {
            Section {
                ForEach(fixes, id: \.self) { f in
                    Button(fixNames[f] ?? f) { f == "reboot" ? (rebooting = true) : fix(f) }
                }
            }
            .disabled(task.busy)
        }
    }

    private func check() async throws {
        var d = try await model.routerPost(routerID, "diagnose")
        j = d
        while d["state"] as? String == "running" {
            try await Task.sleep(nanoseconds: 1_200_000_000)
            d = try await model.routerGet(routerID, "diagnose")
            j = d
        }
    }

    private func fix(_ what: String) {
        task.run {
            try await model.routerPost(routerID, "fix", ["what": what])
            j = nil
            try await Task.sleep(nanoseconds: 8_000_000_000)
            try await check()
        }
    }
}

// MARK: - A device

/// How the router treats one device: its name, its way out, a pause and a
/// daily time without internet.
struct RouterDeviceView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    let device: LanDevice
    let bypassCN: Bool
    let multiHop: Bool
    /// The router can pause and time devices.
    let net: Bool
    @StateObject private var task = RouterTask()
    @State private var mode: DeviceMode
    @State private var name: String
    @State private var plan: DaySchedule

    init(routerID: String, device: LanDevice, bypassCN: Bool, multiHop: Bool, net: Bool) {
        self.routerID = routerID
        self.device = device
        self.bypassCN = bypassCN
        self.multiHop = multiHop
        self.net = net
        _mode = State(initialValue: device.mode)
        _name = State(initialValue: device.name.isEmpty ? device.hostname : device.name)
        _plan = State(initialValue: device.schedule ?? DaySchedule())
    }

    var body: some View {
        RouterForm(title: device.label, task: task, action: L("儲存"), onAction: { save() }) {
            Section {
                FieldLine(L("名稱"), $name)
                ValueRow("IP", device.online ? device.ip : L("離線"))
                ValueRow(L("MAC 地址"), device.mac.uppercased())
            }
            modes
            if net {
                pause
                schedule
                Section(L("用量")) {
                    ValueRow(L("今日"), "↓ \(bytesText(device.today[1]))  ↑ \(bytesText(device.today[0]))")
                    ValueRow(L("本月"), "↓ \(bytesText(device.month[1]))  ↑ \(bytesText(device.month[0]))")
                }
            }
        }
    }

    private func help(_ m: DeviceMode) -> String {
        if m == .split, !bypassCN { return L("「國內網站直連」已關閉，目前等同全局") }
        if m == .hop, !multiHop { return L("管理員未開啟多跳，暫時等同全局") }
        return m.help
    }

    private var modes: some View {
        Section(L("上網方式")) {
            ForEach(DeviceMode.allCases.filter { $0 != .hop || multiHop || device.mode == .hop }) { m in
                Button {
                    mode = m
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.label).foregroundStyle(.primary)
                            Text(help(m)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if m == mode { Image(systemName: "checkmark").foregroundStyle(Color.brand).fontWeight(.semibold) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var pause: some View {
        Section {
            if device.paused {
                Button(L("恢復上網")) { save(["paused": false]) }
            } else {
                Menu {
                    Button(L("30 分鐘")) { save(["paused": true, "minutes": 30]) }
                    Button(L("1 小時")) { save(["paused": true, "minutes": 60]) }
                    Button(L("2 小時")) { save(["paused": true, "minutes": 120]) }
                    Button(L("直到我恢復")) { save(["paused": true, "minutes": 0]) }
                } label: {
                    Text(L("暫停上網"))
                }
            }
        } footer: {
            if device.paused, device.pausedUntil > 0 {
                Text(L("\(hhmm(Date(timeIntervalSince1970: Double(device.pausedUntil)))) 恢復"))
            }
        }
        .disabled(task.busy)
    }

    private var schedule: some View {
        Section {
            Toggle(L("定時斷網"), isOn: $plan.enabled)
            if plan.enabled {
                DatePicker(L("開始"), selection: time(\.from), displayedComponents: .hourAndMinute)
                DatePicker(L("結束"), selection: time(\.to), displayedComponents: .hourAndMinute)
                HStack {
                    ForEach(0..<7, id: \.self) { i in
                        day(i)
                        if i < 6 { Spacer(minLength: 0) }
                    }
                }
            }
        }
    }

    private func day(_ i: Int) -> some View {
        let on = plan.days.contains(i)
        return Button {
            if on { plan.days.remove(i) } else { plan.days.insert(i) }
        } label: {
            Text([L("日"), L("一"), L("二"), L("三"), L("四"), L("五"), L("六")][i])
                .frame(width: 36, height: 36)
                .foregroundStyle(on ? Color.white : Color.primary)
                .background(on ? Color.brand : Color.secondary.opacity(0.15), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func time(_ k: WritableKeyPath<DaySchedule, String>) -> Binding<Date> {
        Binding(
            get: {
                let p = plan[keyPath: k].split(separator: ":").compactMap { Int($0) }
                return Calendar.current.date(bySettingHour: p.first ?? 0, minute: p.last ?? 0, second: 0, of: Date()) ?? Date()
            },
            set: { plan[keyPath: k] = hhmm($0) }
        )
    }

    /// [pause]: what to do about a pause, at once.
    private func save(_ pause: [String: Any]? = nil) {
        let name = name.trimmingCharacters(in: .whitespaces)
        let renamed = name != (device.name.isEmpty ? device.hostname : device.name)
        let timed = plan != (device.schedule ?? DaySchedule())
        if timed, plan.enabled, plan.days.isEmpty {
            task.error = L("請最少選一日")
            return
        }
        if timed, plan.enabled, plan.from == plan.to {
            task.error = L("開始和結束時間相同")
            return
        }
        task.run {
            if mode != device.mode || renamed {
                var a: [String: Any] = ["mac": device.mac, "mode": mode.rawValue]
                if renamed { a["name"] = name }
                _ = try await model.router(routerID, "device", a)
            }
            if pause != nil || timed {
                var b: [String: Any] = ["mac": device.mac, "tz_offset": TimeZone.current.secondsFromGMT() / 60]
                if timed { b["schedule"] = plan.json }
                b.merge(pause ?? [:]) { $1 }
                try await model.routerPost(routerID, "device_net", b)
            }
            dismiss()
        }
    }
}
