import SwiftUI

// The home network and the router itself: address, DHCP, DMZ, UPnP, routes,
// clock and log.

private func list(_ v: Any?) -> [[String: Any]] { v as? [[String: Any]] ?? [] }
private func trimmed(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespaces) }

// MARK: - LAN

/// A device that always gets the same address.
struct FixedHost: Identifiable, Hashable {
    let mac: String
    let ip: String
    let name: String
    var id: String { mac }

    init(_ d: [String: Any]) {
        mac = d["mac"] as? String ?? ""
        ip = d["ip"] as? String ?? ""
        name = d["name"] as? String ?? ""
    }
}

/// The router's own address, what it hands out (DHCP), and the devices that
/// always get the same one.
struct RouterLanView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    let devices: [LanDevice]
    @StateObject private var task = RouterTask()
    @State private var j: [String: Any]?
    @State private var f: [String: String] = [:]
    @State private var was: [String: String] = [:]
    @State private var mask = "255.255.255.0"
    @State private var dhcp = true
    @State private var lease = 720
    @State private var asking = false
    @State private var turningOff = false
    @State private var adding = false
    @State private var pending: PendingChange?

    private let masks = ["255.255.255.0", "255.255.254.0", "255.255.252.0", "255.255.248.0", "255.255.240.0", "255.255.0.0", "255.255.255.128"]
    private var had: [String: Any] { j?["dhcp"] as? [String: Any] ?? [:] }
    private var moves: Bool { trimmed(f["ip"]) != was["ip"] || mask != j?["netmask"] as? String }
    private func field(_ k: String) -> Binding<String> { Binding(get: { f[k] ?? "" }, set: { f[k] = $0 }) }

    var body: some View {
        RouterForm(title: L("內網"), task: task, loading: j == nil, action: L("儲存"), onAction: ask) {
            address
            handedOut
            fixed
        }
        .task { if j == nil { task.run { try await load() } } }
        .navigationDestination(isPresented: $adding) { fixedView(nil) }
        .confirmationDialog(L("更改內網 IP？"), isPresented: $asking, titleVisibility: .visible) {
            Button(L("更改")) { save() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("所有裝置會斷線約半分鐘，再重新取得地址。固定 IP 和開放的端口會一齊搬。"))
        }
        .confirmationDialog(L("關閉 DHCP？"), isPresented: $turningOff, titleVisibility: .visible) {
            Button(L("關閉"), role: .destructive) { save() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("新連接的裝置不會再自動取得地址。除非有另一部路由器負責，否則不要關閉。"))
        }
        .sheet(item: $pending) { p in
            KeepChangeView(routerID: routerID, change: p) { kept in
                pending = nil
                if kept, let to = p.address { model.say(L("內網 IP 已改為 \(to)")) }
                task.run { try await load() }
            }
            .environmentObject(model)
        }
    }

    private var address: some View {
        Section {
            FieldLine(L("IP 地址"), field("ip"), kind: .number)
            Picker(L("子網掩碼"), selection: $mask) {
                ForEach(masks.contains(mask) ? masks : masks + [mask], id: \.self) { Text($0).tag($0) }
            }
            ValueRow(L("MAC 地址"), (j?["mac"] as? String ?? "").uppercased())
        } header: {
            Text(L("內網 IP"))
        } footer: {
            Text(L("這是路由器網頁的地址。和寬頻機用同一個網段的話就要更改，例如 192.168.8.1。"))
        }
    }

    private var handedOut: some View {
        Section {
            Toggle(L("自動派 IP 給裝置"), isOn: $dhcp)
            if dhcp {
                FieldLine(L("開始地址"), field("start"), kind: .number)
                FieldLine(L("結束地址"), field("end"), kind: .number)
                Picker(L("租期"), selection: $lease) {
                    Text(L("1 小時")).tag(60)
                    Text(L("2 小時")).tag(120)
                    Text(L("12 小時")).tag(720)
                    Text(L("1 日")).tag(1440)
                    Text(L("7 日")).tag(10080)
                    if ![60, 120, 720, 1440, 10080].contains(lease) { Text(L("\(lease) 分鐘")).tag(lease) }
                }
                FieldLine(L("閘道"), field("gateway"), prompt: L("路由器"), kind: .number)
                FieldLine("DNS", field("dns"), prompt: L("路由器"), kind: .number)
            }
        } header: {
            Text("DHCP")
        } footer: {
            if dhcp { Text(L("閘道和 DNS 留空就是用路由器。改用其他 DNS，分流會不準確。")) }
        }
    }

    private var fixed: some View {
        Section {
            ForEach(list(j?["hosts"]).map(FixedHost.init)) { h in
                NavigationLink {
                    fixedView(h)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.name.isEmpty ? h.mac.uppercased() : h.name)
                            Text(h.mac.uppercased()).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(h.ip).foregroundStyle(.secondary)
                    }
                }
            }
            Button(L("加入固定 IP")) { adding = true }
        } header: {
            Text(L("固定 IP"))
        } footer: {
            Text(L("這些裝置每次都拿到同一個地址。"))
        }
    }

    private func fixedView(_ h: FixedHost?) -> some View {
        let taken = Set(list(j?["hosts"]).map { FixedHost($0).mac })
        return FixedIPView(routerID: routerID, free: devices.filter { !taken.contains($0.mac) }, host: h) { task.run { try await load() } }
    }

    private func load() async throws {
        let d = try await model.routerGet(routerID, "lan_net")
        j = d
        mask = d["netmask"] as? String ?? mask
        dhcp = had["enabled"] as? Bool == true
        lease = int(had["lease"])
        was = [
            "ip": d["ip"] as? String ?? "", "start": had["start"] as? String ?? "", "end": had["end"] as? String ?? "",
            "gateway": had["gateway"] as? String ?? "", "dns": (had["dns"] as? [String] ?? []).joined(separator: ", "),
        ]
        f = was
    }

    private func ask() {
        if moves {
            asking = true
        } else if !dhcp, had["enabled"] as? Bool == true {
            turningOff = true
        } else {
            save()
        }
    }

    /// What was left alone stays out: on a new network the router works it out.
    private func save() {
        var h: [String: Any] = [:]
        if dhcp != (had["enabled"] as? Bool == true) { h["enabled"] = dhcp }
        if lease != int(had["lease"]) { h["lease"] = lease }
        for k in ["start", "end", "gateway", "dns"] where trimmed(f[k]) != was[k] { h[k] = trimmed(f[k]) }
        var b: [String: Any] = [:]
        if moves {
            b["ip"] = trimmed(f["ip"])
            b["netmask"] = mask
        }
        if !h.isEmpty { b["dhcp"] = h }
        task.run {
            let r = try await model.routerPost(routerID, "lan_net", b)
            if let p = r["pending"] as? [String: Any] {
                pending = PendingChange(p, address: r["ip"] as? String)
            } else {
                try await load()
                model.say(L("已儲存，裝置重新連接後生效"))
            }
        }
    }
}

struct FixedIPView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    let free: [LanDevice]
    let host: FixedHost?
    let onSaved: () -> Void
    @StateObject private var task = RouterTask()
    @State private var mac: String
    @State private var other = ""
    @State private var ip: String

    init(routerID: String, free: [LanDevice], host: FixedHost?, onSaved: @escaping () -> Void) {
        self.routerID = routerID
        self.free = free
        self.host = host
        self.onSaved = onSaved
        _mac = State(initialValue: host?.mac ?? free.first?.mac ?? "")
        _ip = State(initialValue: host?.ip ?? free.first?.ip ?? "")
    }

    var body: some View {
        RouterForm(title: host == nil ? L("加入固定 IP") : L("固定 IP"), task: task, action: L("儲存"), onAction: save) {
            Section {
                if let host {
                    ValueRow(L("裝置"), host.name.isEmpty ? host.mac.uppercased() : host.name)
                } else {
                    Picker(L("裝置"), selection: $mac) {
                        ForEach(free) { Text($0.label).tag($0.mac) }
                        Text(L("其他裝置")).tag("")
                    }
                    .onChange(of: mac) { v in ip = free.first { $0.mac == v }?.ip ?? "" }
                }
                if mac.isEmpty { FieldLine(L("MAC 地址"), $other, prompt: "AA:BB:CC:DD:EE:FF") }
                FieldLine(L("IP 地址"), $ip, kind: .number)
            }
            if host != nil {
                Section { Button(L("刪除"), role: .destructive) { send("") } }
            }
        }
    }

    private func save() {
        if trimmed(ip).isEmpty {
            task.error = L("請填寫 IP 地址")
        } else {
            send(trimmed(ip))
        }
    }

    private func send(_ to: String) {
        task.run {
            try await model.routerPost(routerID, "device_net", ["mac": mac.isEmpty ? trimmed(other) : mac, "fixed_ip": to])
            onSaved()
            dismiss()
        }
    }
}

// MARK: - DMZ and UPnP

/// Every port to one device, and ports devices open by themselves: below the
/// port rules.
struct DmzUpnpSections: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    let devices: [LanDevice]
    /// Nil on a router that is a server: its ports are its own.
    let dmz: [String: Any]?
    @ObservedObject var task: RouterTask
    @State private var ip = ""
    @State private var wanted: String?
    @State private var u: [String: Any]?

    private var installing: Bool { u?["install"] as? String == "running" }
    private func who(_ ip: String) -> String { devices.first { $0.ip == ip }?.label ?? ip }

    var body: some View {
        Group {
            if dmz != nil { toOne }
            if let u { byThemselves(u) }
        }
        .task {
            if dmz?["enabled"] as? Bool == true { ip = dmz?["ip"] as? String ?? "" }
            // A router before 3.8 has none.
            u = try? await model.routerGet(routerID, "upnp")
        }
        .task(id: installing) {
            while installing, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if let n = try? await model.routerGet(routerID, "upnp") { u = n }
            }
        }
    }

    private var toOne: some View {
        let known = devices.filter { !$0.ip.isEmpty }
        return Section {
            Picker(L("裝置"), selection: Binding(get: { ip }, set: { v in if v.isEmpty { send(v) } else { wanted = v } })) {
                Text(L("關閉")).tag("")
                ForEach(known) { Text("\($0.label)  \($0.ip)").tag($0.ip) }
                if !ip.isEmpty, !known.contains(where: { $0.ip == ip }) { Text(ip).tag(ip) }
            }
            .confirmationDialog(L("開啟 DMZ？"), isPresented: Binding(get: { wanted != nil }, set: { if !$0 { wanted = nil } }), titleVisibility: .visible, presenting: wanted) { v in
                Button(L("開啟")) { send(v) }
                Button(L("取消"), role: .cancel) {}
            } message: { _ in
                Text(L("外面可以連到這部裝置的每一個端口。裝置自己要有防火牆。"))
            }
        } header: {
            Text("DMZ")
        } footer: {
            Text(L("其他所有端口都交給這部裝置。遊戲機連線有問題時可以試，用完就關閉。"))
        }
    }

    private func byThemselves(_ u: [String: Any]) -> some View {
        let ports = list(u["ports"])
        return Section {
            Toggle(isOn: Binding(get: { installing || u["enabled"] as? Bool == true }, set: { v in
                task.run { self.u = try await model.routerPost(routerID, "upnp", ["enabled": v]) }
            })) {
                Text(L("開啟"))
                if installing {
                    Text(L("正在安裝"))
                } else if u["installed"] as? Bool != true {
                    Text(L("第一次開啟要下載一個小程式"))
                }
            }
            .disabled(installing)
            ForEach(ports.indices, id: \.self) { i in
                let p = ports[i]
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(who(p["ip"] as? String ?? ""))
                        Text(p["name"] as? String ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\((p["proto"] as? String ?? "").uppercased()) \(String(int(p["port"])))").foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("UPnP")
        } footer: {
            if u["install"] as? String == "failed" {
                Text(u["error"] as? String ?? "").foregroundStyle(.red)
            } else {
                Text(L("遊戲機和下載軟件可以自己開放需要的端口。"))
            }
        }
    }

    private func send(_ to: String) {
        wanted = nil
        var b: [String: Any] = ["enabled": !to.isEmpty, "ip": to]
        if let d = devices.first(where: { $0.ip == to }) { b["mac"] = d.mac }
        task.run {
            try await model.routerPost(routerID, "dmz", b)
            ip = to
        }
    }
}

// MARK: - Routes

struct StaticRoute: Identifiable, Hashable {
    var id = ""
    var target = ""
    var gateway = ""
    var via = ""
    var enabled = true
    var managed = true

    init() {}

    init(_ d: [String: Any]) {
        id = d["id"] as? String ?? ""
        target = d["target"] as? String ?? ""
        gateway = d["gateway"] as? String ?? ""
        via = d["via"] as? String ?? ""
        enabled = d["enabled"] as? Bool != false
        managed = d["managed"] as? Bool == true
    }
}

/// Static routes, to a network behind another router at home.
struct RouterRoutesView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var j: [String: Any]?
    @State private var adding = false

    var body: some View {
        let routes = list(j?["routes"]).map(StaticRoute.init), table = list(j?["table"])
        RouterForm(title: L("靜態路由"), task: task, loading: j == nil, action: L("新增"), symbol: "plus", onAction: { adding = true }) {
            Section {
                if routes.isEmpty { Text(L("沒有靜態路由")).foregroundStyle(.secondary) }
                ForEach(routes) { r in
                    if r.managed {
                        NavigationLink {
                            RouterRouteView(routerID: routerID, route: r, onSaved: { j = $0 })
                        } label: {
                            row(r)
                        }
                    } else {
                        row(r)
                    }
                }
            } footer: {
                Text(L("屋企有另一部路由器，後面還有一個網絡，就在這裏設定怎樣去。去這些網絡不會經 VPN。"))
            }
            Section(L("路由表")) {
                ForEach(table.indices, id: \.self) { i in
                    let r = table[i], gw = r["gateway"] as? String ?? ""
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r["target"] as? String == "default" ? L("所有其他地址") : r["target"] as? String ?? "")
                            Text(gw.isEmpty ? L("直接連接") : gw).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(r["dev"] as? String ?? "").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task { if j == nil { task.run { j = try await model.routerGet(routerID, "routes") } } }
        .navigationDestination(isPresented: $adding) { RouterRouteView(routerID: routerID, route: StaticRoute(), onSaved: { j = $0 }) }
    }

    private func row(_ r: StaticRoute) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.target)
                Text(L("經 \(r.gateway.isEmpty ? r.via : r.gateway)")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !r.enabled { Text(L("已關閉")).foregroundStyle(.secondary) }
        }
    }
}

struct RouterRouteView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    @State var route: StaticRoute
    let onSaved: ([String: Any]) -> Void
    @StateObject private var task = RouterTask()

    var body: some View {
        RouterForm(title: route.id.isEmpty ? L("新增路由") : L("路由"), task: task, action: L("儲存"), onAction: save) {
            Section {
                FieldLine(L("目的網絡"), $route.target, prompt: "10.0.5.0/24", kind: .number)
                FieldLine(L("閘道"), $route.gateway, prompt: "192.168.1.2", kind: .number)
                Toggle(L("開啟"), isOn: $route.enabled)
            } footer: {
                Text(L("閘道是另一部路由器在這個網絡的 IP。"))
            }
            if !route.id.isEmpty {
                Section { Button(L("刪除"), role: .destructive) { send(["delete": route.id]) } }
            }
        }
    }

    private func save() {
        var b: [String: Any] = ["target": trimmed(route.target), "gateway": trimmed(route.gateway), "enabled": route.enabled]
        if !route.id.isEmpty { b["id"] = route.id }
        send(b)
    }

    private func send(_ b: [String: Any]) {
        task.run {
            onSaved(try await model.routerPost(routerID, "routes", b))
            dismiss()
        }
    }
}

// MARK: - Clock

/// Time zones by their IANA name, as the router lists them.
func zoneName(_ z: String) -> String {
    switch z {
    case "Asia/Hong_Kong": L("香港")
    case "Asia/Shanghai": L("北京、上海")
    case "Asia/Taipei": L("台北")
    case "Asia/Macau": L("澳門")
    case "Asia/Singapore": L("新加坡")
    case "Asia/Kuala_Lumpur": L("吉隆坡")
    case "Asia/Tokyo": L("東京")
    case "Asia/Seoul": L("首爾")
    case "Asia/Bangkok": L("曼谷")
    case "Europe/London": L("倫敦")
    case "Europe/Paris": L("巴黎")
    case "Europe/Berlin": L("柏林")
    case "America/New_York": L("紐約")
    case "America/Los_Angeles": L("洛杉磯")
    case "America/Toronto": L("多倫多")
    case "America/Vancouver": L("溫哥華")
    case "Australia/Sydney": L("悉尼")
    default: z
    }
}

/// The clock, a restart at night, the name and the lights.
struct RouterClockView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var j: [String: Any]?
    @State private var name = ""
    @State private var zone = "UTC"
    @State private var ntp = true
    @State private var leds = true
    @State private var reboot = false
    @State private var at = "04:30"
    @State private var days: Set<Int> = [1]

    private var hasLeds: Bool { (j?["leds"] as? [String: Any])?["supported"] as? Bool == true }

    var body: some View {
        let zones = j?["zones"] as? [String] ?? []
        RouterForm(title: L("時間和定時重啟"), task: task, loading: j == nil, action: L("儲存"), onAction: save) {
            Section {
                ValueRow(L("路由器時間"), String((j?["time"] as? String ?? "").prefix(16)))
                Picker(L("時區"), selection: $zone) {
                    ForEach(zones.contains(zone) ? zones : [zone] + zones, id: \.self) { Text(zoneName($0)).tag($0) }
                }
                Toggle(L("自動對時"), isOn: $ntp)
                Button(L("用這部裝置的時間")) {
                    task.run {
                        show(try await model.routerPost(routerID, "sys", ["now": Int(Date().timeIntervalSince1970)]))
                        model.say(L("時間已更新"))
                    }
                }
            } header: {
                Text(L("時間"))
            } footer: {
                Text(L("定時重啟、裝置定時斷網和用量都跟這個時間。"))
            }
            Section {
                Toggle(L("定時重新啟動"), isOn: $reboot)
                if reboot {
                    DatePicker(L("時間"), selection: clockBinding($at), displayedComponents: .hourAndMinute)
                    DaysRow(days: $days)
                }
            } footer: {
                Text(L("每星期重新啟動一次可以清理記憶體。期間斷網約兩分鐘。"))
            }
            Section {
                FieldLine(L("名稱"), $name)
                if hasLeds { Toggle(L("指示燈"), isOn: $leds) }
            } header: {
                Text(L("路由器"))
            } footer: {
                Text(L("名稱只可以用英文字母、數字和連字號。"))
            }
        }
        .task { if j == nil { task.run { show(try await model.routerGet(routerID, "sys")) } } }
    }

    private func show(_ d: [String: Any]) {
        let r = d["reboot"] as? [String: Any] ?? [:]
        j = d
        name = d["name"] as? String ?? ""
        zone = (d["zone"] as? String ?? "UTC").replacingOccurrences(of: " ", with: "_")
        ntp = d["ntp"] as? Bool == true
        reboot = r["enabled"] as? Bool == true
        at = r["time"] as? String ?? at
        let l = Set((r["days"] as? [Any] ?? []).map { int($0) })
        if !l.isEmpty { days = l }
        leds = (d["leds"] as? [String: Any])?["on"] as? Bool != false
    }

    private func save() {
        if reboot, days.isEmpty {
            task.error = L("請最少選一日")
            return
        }
        var b: [String: Any] = ["ntp": ntp, "reboot": ["enabled": reboot, "time": at, "days": days.sorted()] as [String: Any]]
        if trimmed(name) != j?["name"] as? String { b["name"] = trimmed(name) }
        if (j?["zones"] as? [String] ?? []).contains(zone) { b["zone"] = zone }
        if hasLeds { b["leds"] = leds }
        task.run {
            show(try await model.routerPost(routerID, "sys", b))
            model.say(L("已儲存"))
        }
    }
}

/// "04:30" as the date a DatePicker wants.
func clockBinding(_ s: Binding<String>) -> Binding<Date> {
    Binding(
        get: {
            let p = s.wrappedValue.split(separator: ":").compactMap { Int($0) }
            return Calendar.current.date(bySettingHour: p.first ?? 0, minute: p.last ?? 0, second: 0, of: Date()) ?? Date()
        },
        set: { s.wrappedValue = hhmm($0) }
    )
}

/// The days of the week, any of them; Sunday is 0.
struct DaysRow: View {
    @Binding var days: Set<Int>

    var body: some View {
        HStack {
            ForEach(0..<7, id: \.self) { i in
                day(i)
                if i < 6 { Spacer(minLength: 0) }
            }
        }
    }

    private func day(_ i: Int) -> some View {
        let on = days.contains(i)
        return Button {
            if on { days.remove(i) } else { days.insert(i) }
        } label: {
            Text([L("日"), L("一"), L("二"), L("三"), L("四"), L("五"), L("六")][i])
                .frame(width: 36, height: 36)
                .foregroundStyle(on ? Color.white : Color.primary)
                .background(on ? Color.brand : Color.secondary.opacity(0.15), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Log

/// The router's own log, newest first.
struct RouterLogView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var text: String?

    var body: some View {
        RouterForm(title: L("系統日誌"), task: task, loading: text == nil, action: L("複製"), symbol: "doc.on.doc", onAction: copy) {
            Section {
                Text(text ?? "").font(.caption.monospaced()).textSelection(.enabled)
            }
        }
        .task { if text == nil { task.run { text = (try await model.routerGet(routerID, "log")["lines"] as? [String] ?? []).joined(separator: "\n") } } }
    }

    private func copy() {
        copyText(text ?? "")
        model.say(L("已複製"))
    }
}
