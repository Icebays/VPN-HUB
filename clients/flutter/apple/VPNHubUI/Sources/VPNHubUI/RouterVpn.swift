import SwiftUI
import UniformTypeIdentifiers

// The VPNs of a router: a hub's subscription and the person's own ones
// (Surfshark, NordVPN, any WireGuard or OpenVPN file, share links), one of
// them in use. The router tries a change before it keeps it.

/// One of the router's own VPNs, or the one in use.
struct RouterVpnItem: Identifiable, Equatable {
    var id: String
    var kind: String
    var name: String
    var lines: Int
    var active: Bool
    /// It has places to choose from.
    var places: Bool
    var place: HopExitItem?
    /// It did not work the last time it was tried.
    var failed: Bool

    init?(_ any: Any?) {
        guard let d = any as? [String: Any], let i = d["id"] as? String else { return nil }
        id = i
        kind = d["kind"] as? String ?? ""
        name = d["name"] as? String ?? ""
        lines = int(d["lines"])
        active = d["active"] as? Bool ?? false
        places = d["places"] as? Bool ?? false
        place = HopExitItem.one(d["place"])
        failed = !(d["failed"] as? String ?? "").isEmpty
    }

    var kindLabel: String {
        kind == "links" ? L("分享連結") : (["surfshark": "Surfshark", "nordvpn": "NordVPN", "wireguard": "WireGuard", "openvpn": "OpenVPN"][kind] ?? "")
    }

    var detail: String {
        var l: [String] = []
        if kindLabel != name { l.append(kindLabel) }
        if let place { l.append(place.label) }
        if lines > 1 { l.append(L("\(lines) 條線路")) }
        if failed { l.append(L("上次連不到")) }
        return l.filter { !$0.isEmpty }.joined(separator: "  ")
    }
}

extension AppModel {
    /// Answers once the router has tried it.
    func changeVpn(_ router: String, _ body: [String: Any], op: String = "vpn") async throws {
        _ = try await self.router(router, "changeVpn", ["name": op, "body": body])
    }

    func vpnPlaces(_ router: String, _ vpn: String) async throws -> [HopExitItem] {
        let j = try await self.router(router, "vpnPlaces", ["vpn": vpn]) as? [String: Any]
        return HopExitItem.list(j?["exits"])
    }
}

/// Said while the router tries another VPN.
struct VpnTrying: View {
    var body: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text(L("路由器正在連接並測試，最多約一分鐘。"))
        }
    }
}

struct RouterVpnView: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var list: [RouterVpnItem]?
    @State private var hub = ""
    @State private var source = ""
    @State private var trying = false
    @State private var adding = false
    @State private var moving: RouterVpnItem?
    @State private var removing: Leaving?

    private struct Leaving: Identifiable {
        let id: String
        let name: String
        let active: Bool
    }

    var body: some View {
        RouterForm(title: L("這部路由器的 VPN"), task: task, loading: list == nil) {
            if trying { Section { VpnTrying() } }
            Section {
                if !hub.isEmpty {
                    row("hub", "VPN-HUB", hub, active: source == "hub", vpn: nil)
                }
                ForEach(list ?? []) { v in
                    row(v.id, v.name, v.detail, active: v.active, vpn: v)
                }
                Button {
                    adding = true
                } label: {
                    Label(L("加入 VPN"), systemImage: "plus")
                }
            } footer: {
                Text(L("每次用其中一個。新的用不到的話，路由器會還原之前那個。"))
            }
            .disabled(task.busy)
        }
        .onAppear { if list == nil { task.run { try await load() } } }
        .sheet(isPresented: $adding, onDismiss: { Task { try? await load() } }) {
            AddVpnSheet(routerID: routerID) { task.run { try await load() } }
                .environmentObject(model)
        }
        .sheet(item: $moving) { v in
            HopExitPicker(
                current: v.place?.id, places: true,
                loader: { try await model.vpnPlaces(routerID, v.id) },
                saver: { place in
                    change(["id": v.id, "place": place], L("已更改"))
                    return true
                }
            )
            .environmentObject(model)
        }
        .confirmationDialog(
            L("移除「\(removing?.name ?? "")」？"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing
        ) { v in
            Button(L("移除"), role: .destructive) {
                task.run {
                    show(try await model.routerPost(routerID, "vpn", ["remove": v.id]))
                    model.say(L("已移除"))
                }
            }
            Button(L("取消"), role: .cancel) {}
        } message: { v in
            Text(v.active ? L("它正在使用。移除之後，全屋裝置會直接上網。") : L("之後要用就要重新加入。"))
        }
    }

    private func row(_ id: String, _ name: String, _ detail: String, active: Bool, vpn: RouterVpnItem?) -> some View {
        HStack(spacing: 10) {
            Button {
                if !active { change(["use": id], L("已改用「\(name)」")) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.brand).opacity(active ? 1 : 0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).foregroundStyle(.primary)
                        if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? .isSelected : [])
            Menu {
                if let vpn, vpn.places {
                    Button(L("更換地點"), systemImage: "mappin.and.ellipse") { moving = vpn }
                }
                Button(L("移除"), systemImage: "trash", role: .destructive) { removing = Leaving(id: id, name: name, active: active) }
            } label: {
                Image(systemName: "ellipsis").frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(L("更多"))
        }
    }

    private func change(_ body: [String: Any], _ done: String) {
        task.run {
            trying = true
            defer { trying = false }
            do {
                try await model.changeVpn(routerID, body)
            } catch {
                // What did not work is in the list, marked.
                try? await load()
                throw error
            }
            model.say(done)
            try await load()
        }
    }

    private func load() async throws { show(try await model.routerGet(routerID, "vpn")) }

    private func show(_ j: [String: Any]) {
        hub = j["hub"] as? String ?? ""
        source = j["source"] as? String ?? ""
        list = (j["list"] as? [Any] ?? []).compactMap { RouterVpnItem($0) }
    }
}

/// Which kind of VPN to add, then its form.
struct AddVpnSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    let onAdded: () -> Void
    @State private var form = UserDefaults.standard.string(forKey: "vpnForm").flatMap(VpnKind.init(rawValue:))
    @State private var shown = UserDefaults.standard.string(forKey: "vpnForm") != nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(VpnKind.allCases) { k in
                        Button {
                            form = k
                            shown = true
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: k.symbol)
                                    .font(.system(size: 19))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(k.label).foregroundStyle(.primary)
                                    Text(k.help).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } footer: {
                    Text(L("加入之後，全屋裝置就可以經 VPN 上網。可以加多過一個，每次用其中一個。"))
                }
            }
            .formStyle(.grouped)
            .navigationTitle(L("加入 VPN"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    BarButton(L("取消"), symbol: "xmark") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $shown) {
                VpnForm(routerID: routerID, kind: form ?? .hub) {
                    dismiss()
                    onAdded()
                }
            }
        }
        #if os(macOS)
        .frame(width: 380, height: 520)
        #endif
    }
}

enum VpnKind: String, CaseIterable, Identifiable {
    case hub, surfshark, nordvpn, file, links
    var id: String { rawValue }

    var label: String {
        switch self {
        case .hub: "VPN-HUB"
        case .surfshark: "Surfshark"
        case .nordvpn: "NordVPN"
        case .file: L("WireGuard 或 OpenVPN 檔案")
        case .links: L("分享連結或訂閱網址")
        }
    }

    var help: String {
        switch self {
        case .hub: L("管理員給你的連結或二維碼")
        case .surfshark: L("全部地點都可以選")
        case .nordvpn: L("全部城市都可以選")
        case .file: L("任何服務商的 .conf 或 .ovpn")
        case .links: "Shadowsocks, VLESS, VMess, Trojan, Hysteria2, TUIC, AnyTLS"
        }
    }

    var symbol: String {
        switch self {
        case .hub: "server.rack"
        case .surfshark, .nordvpn: "key"
        case .file: "doc"
        case .links: "link"
        }
    }

    var field: String {
        switch self {
        case .surfshark: L("私鑰（Private key）")
        case .nordvpn: "Access token"
        case .file: L("檔案內容")
        case .hub, .links: L("連結")
        }
    }

    var missing: String {
        switch self {
        case .surfshark: L("請貼上私鑰")
        case .nordvpn: L("請貼上 access token")
        case .file: L("請選擇檔案或者貼上內容")
        case .hub, .links: L("請貼上連結")
        }
    }
}

private struct VpnForm: View {
    @EnvironmentObject var model: AppModel
    let routerID: String
    let kind: VpnKind
    let onDone: () -> Void
    @StateObject private var task = RouterTask()
    @State private var text = ""
    @State private var name = ""
    @State private var user = ""
    @State private var password = ""
    /// The OpenVPN file asks for a login.
    @State private var login = false
    @State private var choosing = false
    @State private var scanning = false
    /// Where to go out, of Surfshark and NordVPN; nil: the router picks.
    @State private var place: HopExitItem?
    @State private var places: [HopExitItem] = []
    @State private var placing = false

    var body: some View {
        RouterForm(title: kind.label, task: task, action: L("加入"), symbol: "plus", onAction: add) {
            if task.busy { Section { VpnTrying() } }
            Group {
                if kind == .hub, !model.state.profiles.isEmpty {
                    Section(L("這部裝置的訂閱")) {
                        ForEach(model.state.profiles) { p in
                            Button {
                                send { _ = try await model.router(routerID, "importProfile", ["profile": p.id]) }
                            } label: {
                                ValueRow(p.name, p.host)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                site
                content
                if kind == .surfshark || kind == .nordvpn {
                    Section {
                        Button {
                            placing = true
                        } label: {
                            HStack {
                                Text(L("地點")).foregroundStyle(.primary)
                                Spacer(minLength: 12)
                                Text(place?.label ?? L("自動選擇（最近的）")).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } footer: {
                        Text(L("之後隨時可以更換"))
                    }
                }
                if login {
                    Section {
                        FieldLine(L("用戶名"), $user)
                        FieldLine(L("密碼"), $password, kind: .secret)
                    } footer: {
                        Text(L("這個 OpenVPN 檔案要用戶名和密碼"))
                    }
                }
                if kind == .file || kind == .links {
                    Section { FieldLine(L("名稱"), $name, prompt: L("可以不填")) }
                }
            }
            .disabled(task.busy)
        }
        .interactiveDismissDisabled(task.busy)
        .onChange(of: text) { t in
            login = kind == .file && t.range(of: "(?m)^\\s*auth-user-pass", options: .regularExpression) != nil
        }
        .sheet(isPresented: $placing) {
            HopExitPicker(
                current: place?.id, places: true, automatic: L("自動選擇（最近的）"),
                loader: {
                    if places.isEmpty { places = try await model.vpnPlaces(routerID, kind.rawValue) }
                    return places
                },
                saver: { id in
                    place = places.first { $0.id == id }
                    return true
                }
            )
            .environmentObject(model)
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.data, .text]) { r in read(r) }
        #if os(iOS)
        .sheet(isPresented: $scanning) {
            ScannerView { code in
                scanning = false
                text = code
                if kind != .file { add() }
            }
        }
        #endif
    }

    @ViewBuilder
    private var site: some View {
        if kind == .surfshark {
            Section {
                Link(L("打開 Surfshark 網站"), destination: URL(string: "https://my.surfshark.com/")!)
            } footer: {
                Text(L("在 Surfshark 網站的「手動設定」選 WireGuard，產生一組金鑰，把私鑰貼到這裡。"))
            }
        } else if kind == .nordvpn {
            Section {
                Link(L("打開 Nord Account"), destination: URL(string: "https://my.nordaccount.com/")!)
            } footer: {
                Text(L("在 Nord Account 的 NordVPN 選「手動設定」，產生一個 access token，貼到這裡。"))
            }
        }
    }

    private var content: some View {
        let long = kind == .file || kind == .links
        let prompt = [VpnKind.hub: "vpnhub://import?…", .file: "[Interface]…", .links: "vless://…"][kind] ?? ""
        return Section {
            TextField(kind.field, text: $text, prompt: Text(prompt), axis: .vertical)
                .labelsHidden()
                .lineLimit(long ? 4...8 : 1...4)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            if kind == .file { Button(L("選擇檔案")) { choosing = true } }
            Button(L("貼上")) { text = pasteText()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
            #if os(iOS)
            if kind != .nordvpn { Button(L("掃描二維碼")) { scanning = true } }
            #endif
        } header: {
            Text(kind.field)
        } footer: {
            switch kind {
            case .hub: EmptyView()
            case .links: Text(L("每行一條，也可以是一個訂閱網址"))
            default: Text(L("只會存放在這部路由器"))
            }
        }
    }

    private func read(_ r: Result<URL, Error>) {
        guard case let .success(url) = r else { return }
        let held = url.startAccessingSecurityScopedResource()
        defer { if held { url.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: url), d.count <= 100_000, let s = String(data: d, encoding: .utf8) else {
            task.error = L("這個檔案不是 WireGuard 或 OpenVPN 設定")
            return
        }
        task.error = nil
        text = s
        if name.isEmpty { name = url.deletingPathExtension().lastPathComponent }
    }

    private func add() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else {
            task.error = kind.missing
            return
        }
        if kind == .hub {
            send { try await model.changeVpn(routerID, ["link": t], op: "import") }
            return
        }
        var a: [String: Any] = ["kind": kind.rawValue, "text": t, "name": name.trimmingCharacters(in: .whitespaces)]
        if let place { a["place"] = place.id }
        if login {
            a["username"] = user.trimmingCharacters(in: .whitespaces)
            a["password"] = password
        }
        send { try await model.changeVpn(routerID, ["add": a]) }
    }

    private func send(_ f: @escaping @MainActor () async throws -> Void) {
        task.run {
            do {
                try await f()
            } catch let e as BackendError where e.code == "login" {
                login = true
                throw e
            }
            model.say(L("已連接"))
            onDone()
        }
    }
}
