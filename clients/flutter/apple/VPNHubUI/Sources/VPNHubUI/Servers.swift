import CoreImage.CIFilterBuiltins
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - The panel API's data (server/hub/internal/web/api.go)

/// Go's times ("2026-12-19T08:00:00.123456789Z"; the zero time is unset)
/// and durations ("6h0m0s").
enum GoValue {
    static func date(_ s: String?) -> Date? {
        guard var s, !s.hasPrefix("0001") else { return nil }
        if let r = s.range(of: #"\.\d+"#, options: .regularExpression) { s.removeSubrange(r) }
        return ISO8601DateFormatter().date(from: s)
    }

    static func seconds(_ s: String?) -> Double? {
        guard let s, !s.isEmpty else { return nil }
        var total = 0.0, number = ""
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c.isNumber || c == "." {
                number.append(c)
                i = s.index(after: i)
                continue
            }
            var unit = String(c)
            let next = s.index(after: i)
            if c == "m", next < s.endIndex, s[next] == "s" { unit = "ms" }
            let v = Double(number) ?? 0
            switch unit {
            case "h": total += v * 3600
            case "m": total += v * 60
            case "s": total += v
            case "ms": total += v / 1000
            default: break
            }
            number = ""
            i = s.index(i, offsetBy: unit.count)
        }
        return total
    }

    static func bytes(_ n: Int64?) -> String {
        ByteCountFormatter.string(fromByteCount: n ?? 0, countStyle: .binary)
    }
}

struct PortSpan: Decodable, Equatable {
    var start: Int
    var end: Int
    var label: String { start == end ? "\(start)" : "\(start)–\(end)" }
}

struct HubProto: Decodable, Identifiable, Equatable {
    var proto: String
    var name: String?
    var enabled: Bool?
    var l4: [String]?
    var hop: Bool?
    var current: [PortSpan]?
    var lastRotated: String?
    var id: String { proto }
    var title: String { name ?? proto }
    var ports: String { (current ?? []).map(\.label).joined(separator: "、") }

    /// Its key in the settings ("vless-reality" → "vless_reality").
    var settingsKey: String { proto.replacingOccurrences(of: "-", with: "_") }
}

struct HubAlert: Decodable, Equatable {
    var level: String?
    var kind: String?
    var proto: String?
    var users: Int?
    var last: String?
}

struct HubHealth: Decodable, Equatable {
    var alerts: [HubAlert]?
    var burnedPorts: Int?
    var reports24h: Int?
}

struct HubRunner: Decodable, Equatable {
    var running: Bool?
    var lastError: String?
}

struct HubStatus: Decodable, Equatable {
    var version: String?
    var name: String?
    var publicHost: String?
    var firewallError: String?
    var directMode: Bool?
    var singBox: HubRunner?
    var nextRotation: String?
    var users: Int?
    var activeUsers: Int?
    var protocols: [HubProto]?
    var health: HubHealth?
}

struct HubLive: Decodable, Equatable {
    var online: Bool?
    var conns: Int?
    var protocols: [String]?
    var devices: Int?
    var upBps: Int64?
    var downBps: Int64?
    var upload: Int64?
    var download: Int64?
}

struct HubUser: Decodable, Identifiable, Equatable {
    var id: String
    var name: String
    var note: String?
    var enabled: Bool?
    var expiresAt: String?
    var lastSeen: String?
    var upload: Int64?
    var download: Int64?
    var active: Bool?
    var subUrl: String?
    var appLink: String?
    var openUrl: String?
    var live: HubLive?
    var multiHop: Bool?
    var hopExit: String?

    var online: Bool { live?.online == true }
    var used: Int64 { live?.upload ?? upload ?? 0 }
    var got: Int64 { live?.download ?? download ?? 0 }
}

struct HubUpdate: Decodable, Equatable {
    var current: String?
    var latest: String?
    var kind: String?
    var notes: String?
    var scheduledAt: String?
    var checkedAt: String?
    var state: String?
    var error: String?
    var canApply: Bool?
    var reason: String?
    var window: String?
    /// The version being installed or scheduled.
    var target: String?
    /// The releases newer than the server's, newest first.
    var versions: [HubVersion]?
    /// Set when the newest is not installed by itself.
    var skip: String?
}

struct HubVersion: Decodable, Equatable, Identifiable {
    var tag: String
    var kind: String?
    var url: String?
    var id: String { tag }
}

struct HubReport: Decodable, Equatable {
    var time: String?
    var user: String?
    var kind: String?
    var proto: String?
    var port: Int?
    var ip: String?
    var network: String?
    var detail: String?
}

/// A protocol's name as the panel shows it.
func protoName(_ p: String?) -> String {
    switch p {
    case "vless-reality": "VLESS-Reality"
    case "vmess-ws": "VMess-WS"
    case "shadowsocks": "Shadowsocks"
    case "hysteria2": "Hysteria2"
    case "wireguard": "WireGuard"
    case "openvpn": "OpenVPN"
    default: p ?? ""
    }
}

extension AppModel {
    /// One call to a managed server's panel API: the JSON as data.
    func api(_ id: String, _ method: String = "GET", _ path: String, body: Any? = nil) async throws -> Data? {
        var args: [String: Any] = ["id": id, "method": method, "path": path]
        if let body {
            let d = try JSONSerialization.data(withJSONObject: body, options: [.fragmentsAllowed])
            args["json"] = String(decoding: d, as: UTF8.self)
        }
        let r = try await backend.call("server", args)
        return (r as? String)?.data(using: .utf8)
    }

    func api<T: Decodable>(_ id: String, _ path: String, as type: T.Type) async throws -> T {
        guard let d = try await api(id, "GET", path) else { throw BackendError(L("伺服器沒有回應")) }
        let dec = JSONDecoder()
        dec.keyDecodingStrategy = .convertFromSnakeCase
        return try dec.decode(T.self, from: d)
    }

    /// The settings as a dictionary, to change a few values and send back
    /// whole (keeping the ones the app does not show).
    func apiObject(_ id: String, _ path: String) async throws -> [String: Any] {
        guard let d = try await api(id, "GET", path),
              let o = try JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { throw BackendError(L("伺服器沒有回應")) }
        return o
    }

    func signIn(url: String, username: String, password: String, trust: String? = nil) async throws -> String {
        var args: [String: Any] = ["url": url, "username": username, "password": password]
        if let trust { args["trust"] = trust }
        let r = try await backend.call("signIn", args) as? [String: Any]
        return r?["name"] as? String ?? ""
    }
}

extension Error {
    var expiredSignIn: Bool { (self as? BackendError)?.code == "expired" }
}

/// A QR code, made on the device.
func qrImage(_ text: String) -> Image? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(text.utf8)
    f.correctionLevel = "M"
    guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
          let cg = CIContext().createCGImage(out, from: out.extent)
    else { return nil }
    return Image(decorative: cg, scale: 1)
}

func copyText(_ s: String) {
    #if os(iOS)
    UIPasteboard.general.string = s
    #else
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
    #endif
}

// MARK: - The 管理 tab

/// Servers (signed in with the panel's admin account) and VPN-HUB routers
/// (paired once).
struct ManageTab: View {
    @EnvironmentObject var model: AppModel
    @State private var adding = false
    @State private var pairing = false
    @State private var scanning = false

    var body: some View {
        let s = model.state
        Form {
            Section {
                ForEach(s.servers) { server in
                    NavigationLink {
                        ServerView(serverID: server.id)
                    } label: {
                        HStack(spacing: 12) {
                            RowIcon(symbol: "server.rack", tint: server.signedIn ? .brand : .orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(server.name).font(.body.weight(.semibold))
                                Text(server.signedIn ? "\(server.username) · \(server.host)" : L("登入已過期，按這裏重新登入"))
                                    .font(.caption)
                                    .foregroundStyle(server.signedIn ? Color.secondary : Color.orange)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                Button {
                    adding = true
                } label: {
                    Label(L("新增伺服器"), systemImage: "plus.circle.fill")
                }
            } header: {
                Text(L("伺服器"))
            } footer: {
                Text(L("用管理面板的用戶名和密碼登入任何 VPN-HUB 伺服器（Linux、Docker、OpenWrt），在 App 查看狀態、管理用戶、換端口、更新和更改密碼。"))
            }

            Section {
                if s.routers.isEmpty {
                    unpairedRows
                } else {
                    ForEach(s.routers) { r in
                        NavigationLink {
                            RouterView(routerID: r.id)
                        } label: {
                            HStack(spacing: 12) {
                                RowIcon(symbol: "wifi.router", tint: .green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.name).font(.body.weight(.semibold))
                                    Text(r.host).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            } header: {
                Text(L("路由器"))
            }
        }
        .formStyle(.grouped)
        #if os(iOS)
        .navigationTitle(L("管理"))
        #endif
        .navigationDestination(isPresented: Binding(get: { model.startServer != nil }, set: { if !$0 { model.startServer = nil } })) {
            ServerView(serverID: model.startServer ?? "")
        }
        .navigationDestination(isPresented: Binding(get: { model.startRouter != nil }, set: { if !$0 { model.startRouter = nil } })) {
            RouterView(routerID: model.startRouter ?? "")
        }
        .sheet(isPresented: $adding) {
            SignInView(server: nil).environmentObject(model)
        }
        .sheet(isPresented: $pairing) {
            PairRouterView(host: model.state.lanRouter?.host ?? "", name: model.state.lanRouter?.name ?? "OpenWrt")
                .environmentObject(model)
        }
        #if os(iOS)
        .sheet(isPresented: $scanning) {
            ScannerView(title: L("掃描路由器配對二維碼")) { code in
                scanning = false
                Task {
                    if let r = await model.run("pairRouterLink", ["link": code], failure: L("配對失敗")).value as? [String: Any] {
                        model.say(L("已和路由器「\(r["name"] as? String ?? "")」配對"))
                    }
                }
            }
        }
        #endif
    }

    /// No router paired: say so, and how to pair (keeps the connect page's
    /// "router found → pair" too).
    @ViewBuilder
    private var unpairedRows: some View {
        let lan = model.state.lanRouter.flatMap { $0.paired ? nil : $0 }
        HStack(alignment: .top, spacing: 12) {
            RowIcon(symbol: "wifi.router", tint: .secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(L("未有配對路由器")).font(.body.weight(.semibold))
                Text(L("VPN-HUB 路由器要先和這部裝置配對，才可以在 App 查看線路、切換節點和設定每部裝置的上網方式。只需配對一次。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        if let lan {
            Button {
                if lan.setup { model.setUp(lan) } else { pairing = true }
            } label: {
                Label(lan.setup ? L("設定新路由器") : L("配對「\(lan.name)」（\(lan.host)）"), systemImage: lan.setup ? "wifi.router" : "link")
            }
        } else {
            Label(L("連上 VPN-HUB 路由器的 Wi-Fi 後，這裡和連接頁會出現配對按鈕。"), systemImage: "wifi")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        #if os(iOS)
        Button {
            scanning = true
        } label: {
            Label(L("掃描配對二維碼"), systemImage: "qrcode.viewfinder")
        }
        #endif
    }
}

/// A page pushed in the 管理 tab. The Mac's menu bar window has no
/// toolbar for the back button: draw one.
struct PushedPage: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var shown = true
    /// What saves the page, on the right.
    var action: String?
    var busy = false
    var onAction: () -> Void = {}

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(macOS)
        if shown { bar(content) } else { content }
        #else
        content
        #endif
    }

    #if os(macOS)
    private func bar(_ content: Content) -> some View {
        content.navigationBarBackButtonHidden(true).safeAreaInset(edge: .top, spacing: 0) {
            ZStack {
                Text(title).font(.headline).lineLimit(1).padding(.horizontal, 70)
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Label(L("返回"), systemImage: "chevron.left")
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                    if busy {
                        ProgressView().controlSize(.small)
                    } else if let action {
                        Button(action, action: onAction).buttonStyle(.borderless)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }
    #endif
}

extension View {
    func pushedPage(_ title: String) -> some View { modifier(PushedPage(title: title)) }
}

struct RowIcon: View {
    var symbol: String
    var tint: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 34, height: 34)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// MARK: - Sign in

struct SignInView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    /// Signing in again to this one; nil: a new server.
    var server: ServerRef?
    var done: (() -> Void)?

    @State private var url = ""
    @State private var username = "admin"
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var fingerprint: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("面板網址"), text: $url, prompt: Text("https://203.0.113.10:8443/xxxx/"))
                        .disabled(server != nil)
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                    TextField(L("用戶名"), text: $username)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                    SecureField(L("密碼"), text: $password)
                        .onSubmit { Task { await submit() } }
                } footer: {
                    Text(L("安裝伺服器時畫面顯示的「Admin panel」網址、用戶名和密碼。App 不會保存密碼，只保存 90 日有效的登入憑證；在伺服器更改管理員密碼後要重新登入。"))
                }
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .busyOverlay(busy)
            .navigationTitle(server == nil ? L("新增伺服器") : L("重新登入"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    BarButton(L("取消"), symbol: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    BarButton(L("登入"), symbol: "arrow.right", busy: busy) { Task { await submit() } }
                        .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty || username.isEmpty || password.isEmpty)
                }
            }
            .alert(L("信任這部伺服器的憑證？"), isPresented: Binding(get: { fingerprint != nil }, set: { if !$0 { fingerprint = nil } })) {
                Button(L("信任並登入")) {
                    let fp = fingerprint
                    fingerprint = nil
                    Task { await submit(trust: fp) }
                }
                Button(L("取消"), role: .cancel) {}
            } message: {
                Text(L("這部伺服器用自簽憑證。請確認以下指紋和安裝時顯示的「Panel cert … SHA-256」相同：\n\n\(fingerprint ?? "")"))
            }
        }
        #if os(macOS)
        .frame(width: 360, height: 400)
        #endif
        .onAppear {
            if let server {
                url = server.url
                username = server.username
            }
        }
    }

    private func submit(trust: String? = nil) async {
        guard !busy else { return }
        busy = true
        error = nil
        do {
            let name = try await model.signIn(url: url, username: username, password: password, trust: trust)
            model.say(L("已登入「\(name)」"))
            done?()
            dismiss()
        } catch let e as BackendError where e.code == "untrusted" {
            fingerprint = e.details
        } catch let e as BackendError where e.code == "passkey" {
            // Password right; the passkey in the browser sheet comes next.
            do {
                let name = try await model.finishWithPasskey(e)
                model.say(L("已登入「\(name)」"))
                done?()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}

// MARK: - A server

struct ServerView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let serverID: String

    @State private var status: HubStatus?
    @State private var users: [HubUser] = []
    @State private var update: HubUpdate?
    @State private var updateNote: String?
    @State private var error: String?
    @State private var expired = false
    @State private var signingIn = false
    @State private var addingUser = false
    @State private var forgetting = false
    @State private var confirmUpdate = false
    /// The version to update to; empty for the newest.
    @State private var version = ""

    private var ref: ServerRef? { model.state.servers.first { $0.id == serverID } }

    var body: some View {
        Form {
            if expired || ref?.signedIn == false {
                Section {
                    Label(L("登入已過期或管理員密碼已更改"), systemImage: "lock.fill").foregroundStyle(.orange)
                    Button(L("重新登入")) { signingIn = true }
                }
            } else if let error {
                Section {
                    Label(error, systemImage: "wifi.slash").foregroundStyle(.red)
                    Button(L("再試一次")) { Task { await load() } }
                }
            }
            if let s = status {
                overview(s)
                // Demo screenshots: what is further down, without scrolling.
                if !(model.demo && UserDefaults.standard.bool(forKey: "serverUpdates")) {
                    alerts(s)
                    usersSection
                    portsSection(s)
                }
                updateSection
                Section {
                    NavigationLink {
                        PasswordView(serverID: serverID)
                    } label: {
                        Label(L("更改管理員密碼"), systemImage: "key.fill")
                    }
                    NavigationLink {
                        PasskeysView(serverID: serverID)
                    } label: {
                        Label(L("通行密鑰（二步驗證）"), systemImage: "person.badge.key.fill")
                    }
                    NavigationLink {
                        CertificateView(serverID: serverID)
                    } label: {
                        Label(L("TLS 證書"), systemImage: "lock.shield.fill")
                    }
                } header: {
                    Text(L("管理員"))
                } footer: {
                    Text(L("登入帳號：\(ref?.username ?? "")"))
                }
            } else if error == nil, !expired {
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
                Button(L("從這部裝置移除"), role: .destructive) { forgetting = true }
            } footer: {
                Text(L("只會刪除這部裝置的登入資料，不會改動伺服器。"))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(status?.name ?? ref?.name ?? L("伺服器"))
        .pushedPage(status?.name ?? ref?.name ?? L("伺服器"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationDestination(isPresented: Binding(get: { model.startUser != nil }, set: { if !$0 { model.startUser = nil } })) {
            UserView(serverID: serverID, userID: model.startUser ?? "")
        }
        .navigationDestination(isPresented: Binding(get: { model.startCertificate }, set: { model.startCertificate = $0 })) {
            CertificateView(serverID: serverID)
        }
        .refreshable { await load() }
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        .sheet(isPresented: $signingIn) {
            SignInView(server: ref) {
                expired = false
                Task { await load() }
            }
            .environmentObject(model)
        }
        .sheet(isPresented: $addingUser) {
            AddUserView(serverID: serverID) { await load() }.environmentObject(model)
        }
        .confirmationDialog(L("從這部裝置移除「\(ref?.name ?? "")」？"), isPresented: $forgetting, titleVisibility: .visible) {
            Button(L("移除"), role: .destructive) {
                Task {
                    if await model.run("forgetServer", ["id": serverID]).succeeded { dismiss() }
                }
            }
        }
        .confirmationDialog(version.isEmpty ? L("現在更新伺服器？") : L("現在更新伺服器到 \(version)？"), isPresented: $confirmUpdate, titleVisibility: .visible) {
            Button(L("立即更新")) { Task { await updateAction("now") } }
        } message: {
            Text(L("服務會中斷幾秒，已連接的用戶會自動重連。"))
        }
    }

    func load() async {
        guard ref?.signedIn != false else { return }
        do {
            async let st = model.api(serverID, "/api/status", as: HubStatus.self)
            async let us = model.api(serverID, "/api/users", as: [HubUser].self)
            let (s, u) = try await (st, us)
            status = s
            users = u
            error = nil
            expired = false
        } catch {
            if error.expiredSignIn {
                expired = true
            } else if status == nil || !(error is CancellationError) {
                self.error = error.localizedDescription
            }
            return
        }
        do {
            update = try await model.api(serverID, "/api/update", as: HubUpdate.self)
            updateNote = nil
        } catch {
            update = nil
            updateNote = error.localizedDescription
        }
    }

    private func overview(_ s: HubStatus) -> some View {
        let running = s.singBox?.running != false
        let online = users.filter(\.online).count
        let up = users.reduce(Int64(0)) { $0 + ($1.live?.upBps ?? 0) }
        let down = users.reduce(Int64(0)) { $0 + ($1.live?.downBps ?? 0) }
        return Section {
            HStack(spacing: 12) {
                RowIcon(symbol: running ? "checkmark.shield.fill" : "exclamationmark.shield.fill", tint: running ? .green : .red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(running ? L("運行中") : L("代理服務已停止")).font(.headline)
                    Text([s.publicHost, s.version].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            LabeledContent(L("用戶")) {
                Text(L("\(s.users ?? users.count) 位，\(online) 位在線"))
            }
            if online > 0 {
                LabeledContent(L("目前速度")) {
                    Text("↑ \(GoValue.bytes(up))/s  ↓ \(GoValue.bytes(down))/s").monospacedDigit()
                }
            }
            if s.directMode != true, let next = GoValue.date(s.nextRotation) {
                LabeledContent(L("下次換端口")) {
                    Text(next, style: .relative)
                }
            }
        }
    }

    @ViewBuilder
    private func alerts(_ s: HubStatus) -> some View {
        let items = alertItems(s)
        if !items.isEmpty {
            Section(L("提示")) {
                ForEach(items.indices, id: \.self) { i in
                    let a = items[i]
                    VStack(alignment: .leading, spacing: 3) {
                        Label(a.title, systemImage: a.danger ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(a.danger ? Color.red : Color.orange)
                        Text(a.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func alertItems(_ s: HubStatus) -> [(title: String, detail: String, danger: Bool)] {
        var out: [(String, String, Bool)] = []
        if s.singBox?.running == false {
            out.append((L("sing-box 沒有運行"), s.singBox?.lastError ?? L("代理服務已停止，用戶暫時無法連接。"), true))
        }
        if let f = s.firewallError, !f.isEmpty { out.append((L("防火牆規則套用失敗"), f, true)) }
        for a in s.health?.alerts ?? [] {
            let who = L("\(a.users ?? 0) 位用戶")
            switch a.kind {
            case "server": out.append((L("伺服器 IP 可能被封鎖"), L("\(who)回報完全無法連接。如持續發生，請更換伺服器 IP。"), true))
            case "protocol": out.append((L("\(protoName(a.proto)) 可能被識別"), L("\(who)回報這個協議的所有端口都無法連接，已自動換端口。反覆出現時可暫時停用此協議。"), false))
            default: out.append((L("\(protoName(a.proto)) 有端口被封"), L("\(who)回報，已換上新端口。"), false))
            }
        }
        return out
    }

    private var usersSection: some View {
        Section {
            ForEach(users) { u in
                NavigationLink {
                    UserView(serverID: serverID, userID: u.id)
                } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(u.enabled == false ? Color.secondary.opacity(0.4) : u.online ? Color.green : Color.secondary.opacity(0.25))
                            .frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(u.name).font(.body.weight(.medium))
                            Text(userLine(u)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            Button {
                addingUser = true
            } label: {
                Label(L("新增用戶"), systemImage: "person.crop.circle.badge.plus")
            }
        } header: {
            Text(L("用戶"))
        }
    }

    private func userLine(_ u: HubUser) -> String {
        if u.enabled == false { return L("已停用") }
        if u.active == false { return L("已過期") }
        if u.online, let l = u.live {
            return L("在線 · \((l.protocols ?? []).joined(separator: "、")) · ↓ \(GoValue.bytes(l.downBps))/s")
        }
        var bits = [L("共 \(GoValue.bytes(u.used + u.got))")]
        if let seen = GoValue.date(u.lastSeen) {
            bits.append(L("最後連線 \(seen.formatted(.relative(presentation: .named).locale(appLocale)))"))
        }
        return bits.joined(separator: " · ")
    }

    private func portsSection(_ s: HubStatus) -> some View {
        Section {
            ForEach(s.protocols ?? []) { p in
                HStack {
                    Text(p.title).foregroundStyle(p.enabled == false ? .secondary : .primary)
                    Spacer()
                    Text(p.enabled == false ? L("已停用") : p.ports)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            NavigationLink {
                PortsView(serverID: serverID)
            } label: {
                Label(L("端口和協議設定"), systemImage: "slider.horizontal.3")
            }
            NavigationLink {
                ReportsView(serverID: serverID)
            } label: {
                HStack {
                    Label(L("封鎖回報"), systemImage: "exclamationmark.bubble")
                    Spacer()
                    if let n = s.health?.reports24h, n > 0 {
                        Text(L("24 小時內 \(n) 次")).font(.caption).foregroundStyle(.orange)
                    }
                }
            }
        } header: {
            Text(L("端口和協議"))
        }
    }

    private var updateSection: some View {
        Section {
            if let u = update {
                VStack(alignment: .leading, spacing: 3) {
                    Text(updateHead(u)).font(.body.weight(.semibold))
                    Text(L("目前版本 \(u.current ?? "")") + (GoValue.date(u.checkedAt).map { L("，上次檢查 \($0.formatted(.relative(presentation: .named).locale(appLocale)))") } ?? ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if u.canApply == false, let r = u.reason, u.kind != "none", u.kind != nil {
                        Text(r).font(.caption).foregroundStyle(.secondary)
                    }
                    if let e = u.error, !e.isEmpty {
                        Text(e).font(.caption).foregroundStyle(.red)
                    }
                }
                .padding(.vertical, 2)
                if u.state != "installing", u.state != "restarting" { versionRows(u) }
                if let kind = picked(u)?.kind ?? u.kind, u.kind != "none", u.canApply == true, u.state != "installing", u.state != "restarting" {
                    if u.scheduledAt != nil {
                        Button(L("立即更新")) { confirmUpdate = true }
                        Button(L("取消排程")) { Task { await updateAction("cancel") } }
                    } else {
                        Button(L("立即更新")) { confirmUpdate = true }
                        if kind == "major" {
                            Button(L("在維護時段更新（\((u.window ?? "").split(separator: "-").first.map(String.init) ?? L("深夜"))）")) {
                                Task { await updateAction("tonight") }
                            }
                        }
                    }
                }
                Button(L("檢查更新")) { Task { await updateAction("check") } }
            } else {
                Text(updateNote ?? L("讀取中…")).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text(L("軟件更新"))
        }
    }

    /// The version the buttons are about: picked, scheduled, or the newest.
    private func picked(_ u: HubUpdate) -> HubVersion? {
        let all = u.versions ?? []
        let want = version.isEmpty && u.scheduledAt != nil ? u.target ?? "" : version
        return all.first { $0.tag == want } ?? all.first
    }

    /// Which version, when there is a choice. There is no way back to an old one.
    @ViewBuilder
    private func versionRows(_ u: HubUpdate) -> some View {
        let all = u.versions ?? []
        if let v = picked(u) {
            if all.count > 1 {
                Picker(selection: Binding(get: { v.tag }, set: { version = $0 == all[0].tag ? "" : $0 })) {
                    ForEach(all) { Text($0 == all[0] ? L("\($0.tag)（最新）") : $0.tag).tag($0.tag) }
                } label: {
                    Text(L("要安裝的版本"))
                    Text(L("只可以更新到較新的版本，不可以裝回舊版。"))
                }
            }
            if u.skip != nil {
                Text(L("\(u.latest ?? "") 不會自動安裝，之後的新版本才會。")).font(.caption).foregroundStyle(.secondary)
            }
            if let s = v.url, let url = URL(string: s) {
                Link(L("\(v.tag) 有甚麼新東西"), destination: url)
            }
        }
    }

    private func updateHead(_ u: HubUpdate) -> String {
        if u.state == "installing" { return L("正在下載並安裝 \(u.target ?? u.latest ?? "")…") }
        if u.state == "restarting" { return L("已安裝 \(u.target ?? u.latest ?? "")，正在重新啟動…") }
        guard let kind = u.kind, kind != "none" else { return u.latest == nil ? L("按「檢查更新」查看新版本") : L("已是最新版本") }
        var head = L("\(u.latest ?? "") \(kind == "hotfix" ? L("修正版") : L("功能更新"))可用")
        if let at = GoValue.date(u.scheduledAt) {
            head += L("，將於 \(at.formatted(.dateTime.month().day().hour().minute().locale(appLocale))) 安裝")
        }
        return head
    }

    private func updateAction(_ when: String) async {
        do {
            let path = when == "check" ? "/api/update/check" : "/api/update/apply"
            let d = try await model.api(serverID, "POST", path, body: when == "check" ? [:] as [String: Any] : ["when": when, "version": version])
            if let d {
                let dec = JSONDecoder()
                dec.keyDecodingStrategy = .convertFromSnakeCase
                update = try? dec.decode(HubUpdate.self, from: d)
            }
            switch when {
            case "now": model.say(L("正在更新，伺服器會自動重新啟動"))
            case "tonight": model.say(L("已排程，將在維護時段安裝"))
            case "cancel": model.say(L("已取消排程"))
            default: break
            }
        } catch {
            model.say(error.localizedDescription, error: true)
        }
    }
}

// MARK: - A user

struct UserView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let serverID: String
    let userID: String

    @State private var user: HubUser?
    #if os(iOS) && canImport(CoreNFC)
    @State private var nfc = NFCSession()
    #endif
    @State private var resetting = false
    @State private var deleting = false
    @State private var working = false
    /// The server's Multi Hop: nil until known (or before Multi Hop).
    @State private var hopReady: Bool?
    @State private var hopExits: [HopExitItem] = []
    @State private var pickingExit = false

    var body: some View {
        Form {
            if let u = user {
                Section {
                    VStack(spacing: 10) {
                        Group {
                            if let link = u.appLink, let img = qrImage(link) {
                                img.interpolation(.none).resizable().scaledToFit()
                            } else {
                                Image(systemName: "qrcode").font(.system(size: 60)).foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 200, height: 200)
                        .padding(10)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Text(L("用 VPN-HUB App 掃描即可導入")).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    if let open = u.openUrl, let url = URL(string: open) {
                        // An https link: chat apps make it tappable, and it
                        // opens the app (or the download) on the user's phone.
                        ShareLink(item: url, message: Text(L("按這個連結把 VPN 加到 VPN-HUB App"))) {
                            Label(L("傳送分享連結"), systemImage: "square.and.arrow.up")
                        }
                    }
                    if let link = u.appLink {
                        ShareLink(item: link) {
                            Label(L("分享導入鏈接（vpnhub://）"), systemImage: "link")
                        }
                    }
                    if let sub = u.subUrl {
                        Button {
                            copyText(sub)
                            model.say(L("已複製訂閱鏈接"))
                        } label: {
                            Label(L("複製訂閱鏈接（Clash、Shadowrocket 等）"), systemImage: "doc.on.doc")
                        }
                    }
                }
                #if os(iOS) && canImport(CoreNFC)
                if NFCSession.available, let link = stickerLink(appLink: u.appLink, openUrl: u.openUrl) {
                    Section {
                        Button {
                            Task {
                                do {
                                    try await nfc.write(link)
                                    model.say(L("已寫入 NFC 貼紙"))
                                } catch let e as BackendError where e.code == "cancelled" {
                                } catch {
                                    model.say(L("寫入失敗：\(error.localizedDescription)"), error: true)
                                }
                            }
                        } label: {
                            Label(L("寫入 NFC 貼紙"), systemImage: "wave.3.right")
                        }
                    } footer: {
                        Text(L("用戶的手機碰一碰貼紙就會打開 App 導入（未安裝會先去下載）。iPhone 不能像 Android 一樣直接用 NFC 傳送給另一部手機：Apple 只准支付、門匙和交通卡 App 這樣做。"))
                    }
                }
                #endif
                Section(L("狀態")) {
                    LabeledContent(L("連線")) {
                        if u.online, let l = u.live {
                            Text(L("在線，\(l.devices ?? 1) 部裝置")).foregroundStyle(.green)
                        } else if let seen = GoValue.date(u.lastSeen) {
                            Text(L("最後連線 \(seen.formatted(.relative(presentation: .named).locale(appLocale)))"))
                        } else {
                            Text(L("未曾連線"))
                        }
                    }
                    if u.online, let l = u.live {
                        LabeledContent(L("協議")) { Text((l.protocols ?? []).joined(separator: "、")) }
                        LabeledContent(L("速度")) {
                            Text("↑ \(GoValue.bytes(l.upBps))/s  ↓ \(GoValue.bytes(l.downBps))/s").monospacedDigit()
                        }
                    }
                    LabeledContent(L("用量")) {
                        Text("↑ \(GoValue.bytes(u.used))  ↓ \(GoValue.bytes(u.got))").monospacedDigit()
                    }
                    LabeledContent(L("有效期")) {
                        if let e = GoValue.date(u.expiresAt) {
                            Text(e.formatted(.dateTime.year().month().day().locale(appLocale)) + (u.active == false ? L("（已過期）") : ""))
                                .foregroundStyle(u.active == false ? .red : .primary)
                        } else {
                            Text(L("不限"))
                        }
                    }
                }
                if let ready = hopReady {
                    hopSection(u, ready: ready)
                }
                Section {
                    Toggle(L("啟用"), isOn: Binding(get: { u.enabled != false }, set: { on in patch(["enabled": on]) }))
                        .disabled(working)
                    Menu {
                        Button(L("不限")) { patch(["days": 0]) }
                        Button(L("由今日起 30 日")) { patch(["days": 30]) }
                        Button(L("由今日起 90 日")) { patch(["days": 90]) }
                        Button(L("由今日起 1 年")) { patch(["days": 365]) }
                    } label: {
                        Label(L("更改有效期"), systemImage: "calendar")
                    }
                    .disabled(working)
                } footer: {
                    if let note = u.note, !note.isEmpty { Text(L("備註：\(note)")) }
                }
                Section {
                    Button(L("重設連結")) { resetting = true }
                    Button(L("刪除用戶"), role: .destructive) { deleting = true }
                } footer: {
                    Text(L("重設後舊的二維碼和訂閱鏈接立即失效，要把新的發給這位用戶。"))
                }
            } else {
                Section {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .padding(.vertical, 30)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(user?.name ?? L("用戶"))
        .pushedPage(user?.name ?? L("用戶"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        .task { await loadHop() }
        .sheet(isPresented: $pickingExit) {
            HopExitPicker(
                current: (user?.hopExit ?? "").isEmpty ? nil : user?.hopExit,
                loader: {
                    let r = try await model.serverHop(serverID)
                    hopExits = r.exits
                    return r.exits
                },
                saver: { id in
                    let ok = await call("PATCH", "", ["hop_exit": id])
                    if ok { model.say(id.isEmpty ? L("已取消出口") : L("已更改出口")) }
                    return ok
                }
            )
            .environmentObject(model)
        }
        .confirmationDialog(L("重設「\(user?.name ?? "")」的連結？"), isPresented: $resetting, titleVisibility: .visible) {
            Button(L("重設"), role: .destructive) {
                Task {
                    if await call("POST", "/reset", [:]) {
                        model.say(L("已重設，請把新的二維碼發給用戶"))
                    }
                }
            }
        }
        .confirmationDialog(L("刪除「\(user?.name ?? "")」？"), isPresented: $deleting, titleVisibility: .visible) {
            Button(L("刪除"), role: .destructive) {
                Task {
                    if await call("DELETE", "", nil) {
                        model.say(L("已刪除用戶"))
                        dismiss()
                    }
                }
            }
        } message: {
            Text(L("這位用戶會立即斷線，不能復原。"))
        }
    }

    private var path: String {
        "/api/users/" + (userID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? userID)
    }

    @ViewBuilder
    private func hopSection(_ u: HubUser, ready: Bool) -> some View {
        Section {
            if ready {
                Toggle(isOn: Binding(get: { u.multiHop == true }, set: { on in patch(["multi_hop": on]) })) {
                    Text(L("多跳"))
                    Text(L("允許\(u.name)經另一個國家的出口上網（包括配對了這個訂閱的路由器）"))
                }
                .disabled(working)
                if u.multiHop == true {
                    let id = u.hopExit ?? ""
                    let exit = hopExits.first { $0.id == id }
                    Button {
                        pickingExit = true
                    } label: {
                        HStack {
                            Text(L("出口")).foregroundStyle(.primary)
                            Spacer()
                            Text(id.isEmpty ? L("未選擇（用戶可在 App 自己揀）") : exit.map { "\($0.label) · \($0.providerLabel)" } ?? id)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    .disabled(working)
                }
            } else {
                Text(L("先在管理面板的「設定 → 多跳」連接 NordVPN、Surfshark 或上載 WireGuard 檔案，才可以為用戶開啟。"))
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L("多跳"))
        }
    }

    private func loadHop() async {
        // Servers before Multi Hop: no section.
        if let r = try? await model.serverHop(serverID) {
            hopReady = r.ready
            hopExits = r.exits
        }
    }

    private func load() async {
        if let all = try? await model.api(serverID, "/api/users", as: [HubUser].self) {
            user = all.first { $0.id == userID }
        }
    }

    private func patch(_ body: [String: Any]) {
        Task {
            if await call("PATCH", "", body) { model.say(L("已更新")) }
        }
    }

    @discardableResult
    private func call(_ method: String, _ suffix: String, _ body: [String: Any]?) async -> Bool {
        working = true
        defer { working = false }
        do {
            _ = try await model.api(serverID, method, path + suffix, body: body)
            if method != "DELETE" { await load() }
            return true
        } catch {
            model.say(error.localizedDescription, error: true)
            return false
        }
    }
}

struct AddUserView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let serverID: String
    var added: () async -> Void

    @State private var name = ""
    @State private var note = ""
    @State private var days = 0
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("名稱"), text: $name, prompt: Text(L("例如 alice")))
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                    TextField(L("備註（可選）"), text: $note)
                    Picker(L("有效期"), selection: $days) {
                        Text(L("不限")).tag(0)
                        Text(L("30 日")).tag(30)
                        Text(L("90 日")).tag(90)
                        Text(L("1 年")).tag(365)
                    }
                } footer: {
                    Text(L("新增後在用戶頁顯示二維碼，用 VPN-HUB App 掃描即可使用。"))
                }
            }
            .formStyle(.grouped)
            .busyOverlay(busy)
            .navigationTitle(L("新增用戶"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    BarButton(L("取消"), symbol: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    BarButton(L("新增"), symbol: "plus", busy: busy) { Task { await add() } }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(width: 360, height: 320)
        #endif
    }

    private func add() async {
        busy = true
        defer { busy = false }
        do {
            _ = try await model.api(serverID, "POST", "/api/users", body: ["name": name.trimmingCharacters(in: .whitespaces), "note": note, "days": days])
            model.say(L("已新增用戶「\(name)」"))
            await added()
            dismiss()
        } catch {
            model.say(error.localizedDescription, error: true)
        }
    }
}

// MARK: - Ports and protocols

struct PortsView: View {
    @EnvironmentObject var model: AppModel
    let serverID: String

    @State private var status: HubStatus?
    @State private var settings: [String: Any]?
    @State private var working = false
    @State private var portMin = ""
    @State private var portMax = ""

    private static var intervals: [(String, String)] { [("1h", L("1 小時")), ("3h", L("3 小時")), ("6h", L("6 小時")), ("12h", L("12 小時")), ("24h", L("1 日")), ("48h", L("2 日"))] }

    var body: some View {
        Form {
            if let s = status, let set = settings {
                Section {
                    ForEach(s.protocols ?? []) { p in
                        HStack(spacing: 10) {
                            Toggle(isOn: Binding(
                                get: { (set.value(["protocols", p.settingsKey, "enabled"]) as? Bool) ?? (p.enabled ?? false) },
                                set: { save(["protocols", p.settingsKey, "enabled"], $0) }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.title)
                                    Text(p.enabled == false ? (p.l4 ?? []).joined(separator: "+").uppercased() : L("端口 \(p.ports)"))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if p.enabled != false, s.directMode != true {
                                Button {
                                    rotate(p.proto)
                                } label: {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                }
                                .buttonStyle(.borderless)
                                .help(L("立即換 \(p.title) 的端口"))
                                .accessibilityLabel(L("立即換 \(p.title) 的端口"))
                            }
                        }
                    }
                } header: {
                    Text(L("協議"))
                } footer: {
                    Text(L("按 ⟳ 立即換那個協議的端口；舊端口保留一段時間，用戶更新訂閱後自動用新端口。"))
                }
                if s.directMode != true {
                    Section {
                        Button {
                            rotate("")
                        } label: {
                            Label(L("全部協議立即換端口"), systemImage: "arrow.triangle.2.circlepath")
                        }
                        Toggle(L("定時自動換端口"), isOn: Binding(
                            get: { set.value(["rotation", "enabled"]) as? Bool ?? true },
                            set: { save(["rotation", "enabled"], $0) }
                        ))
                        Picker(L("間隔"), selection: Binding(
                            get: { intervalKey(set.value(["rotation", "interval"]) as? String) },
                            set: { save(["rotation", "interval"], $0) }
                        )) {
                            ForEach(intervalChoices(set.value(["rotation", "interval"]) as? String), id: \.0) { Text($0.1).tag($0.0) }
                        }
                        Toggle(L("收到封鎖回報時立即換"), isOn: Binding(
                            get: { set.value(["rotation", "auto_rotate_on_report"]) as? Bool ?? true },
                            set: { save(["rotation", "auto_rotate_on_report"], $0) }
                        ))
                        Stepper(
                            L("每個協議同時開 \((set.value(["rotation", "ports_per_protocol"]) as? Int) ?? 1) 個端口"),
                            value: Binding(
                                get: { (set.value(["rotation", "ports_per_protocol"]) as? Int) ?? 1 },
                                set: { save(["rotation", "ports_per_protocol"], $0) }
                            ),
                            in: 1 ... 8
                        )
                        HStack {
                            Text(L("端口範圍"))
                            Spacer()
                            TextField(L("起點"), text: $portMin)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 70)
                                .onSubmit { saveRange() }
                            Text("–")
                            TextField(L("終點"), text: $portMax)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 70)
                                .onSubmit { saveRange() }
                        }
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        if rangeChanged(set) {
                            Button(L("套用端口範圍")) { saveRange() }
                        }
                    } header: {
                        Text(L("自動換端口"))
                    } footer: {
                        Text(L("更改即時套用。端口範圍要在伺服器防火牆和雲端安全組放行。"))
                    }
                }
            } else {
                Section {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .padding(.vertical, 30)
                }
            }
        }
        .formStyle(.grouped)
        .disabled(working)
        .navigationTitle(L("端口和協議"))
        .pushedPage(L("端口和協議"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            async let st = model.api(serverID, "/api/status", as: HubStatus.self)
            async let set = model.apiObject(serverID, "/api/settings")
            let (s, o) = try await (st, set)
            status = s
            settings = o
            portMin = "\(o.value(["rotation", "port_min"]) as? Int ?? 0)"
            portMax = "\(o.value(["rotation", "port_max"]) as? Int ?? 0)"
        } catch {
            model.say(error.localizedDescription, error: true)
        }
    }

    private func intervalKey(_ go: String?) -> String {
        let secs = GoValue.seconds(go) ?? 0
        return Self.intervals.first { GoValue.seconds($0.0) == secs }?.0 ?? (go ?? "6h")
    }

    private func intervalChoices(_ go: String?) -> [(String, String)] {
        let key = intervalKey(go)
        if Self.intervals.contains(where: { $0.0 == key }) { return Self.intervals }
        let h = (GoValue.seconds(go) ?? 0) / 3600
        return Self.intervals + [(key, h >= 1 ? L("\(Int(h)) 小時") : L("\(Int(h * 60)) 分鐘"))]
    }

    private func rangeChanged(_ set: [String: Any]) -> Bool {
        "\(set.value(["rotation", "port_min"]) as? Int ?? 0)" != portMin || "\(set.value(["rotation", "port_max"]) as? Int ?? 0)" != portMax
    }

    private func saveRange() {
        guard let lo = Int(portMin), let hi = Int(portMax), lo >= 1024, hi <= 65535, hi > lo else {
            model.say(L("端口範圍要在 1024–65535 之間，終點大過起點"), error: true)
            return
        }
        guard var set = settings else { return }
        set = set.setting(["rotation", "port_min"], lo).setting(["rotation", "port_max"], hi)
        put(set)
    }

    private func save(_ path: [String], _ value: Any) {
        guard let set = settings else { return }
        put(set.setting(path, value))
    }

    private func put(_ next: [String: Any]) {
        let before = settings
        settings = next
        working = true
        Task {
            defer { working = false }
            do {
                _ = try await model.api(serverID, "PUT", "/api/settings", body: next)
                model.say(L("已套用"))
                await load()
            } catch {
                settings = before
                model.say(error.localizedDescription, error: true)
            }
        }
    }

    private func rotate(_ proto: String) {
        working = true
        Task {
            defer { working = false }
            do {
                _ = try await model.api(serverID, "POST", "/api/rotate", body: ["proto": proto])
                model.say(proto.isEmpty ? L("已為所有協議換上新端口") : L("已為 \(protoName(proto)) 換上新端口"))
                await load()
            } catch {
                model.say(error.localizedDescription, error: true)
            }
        }
    }
}

extension Dictionary where Key == String, Value == Any {
    func value(_ path: [String]) -> Any? {
        var cur: Any? = self
        for k in path { cur = (cur as? [String: Any])?[k] }
        return cur
    }

    func setting(_ path: [String], _ v: Any) -> [String: Any] {
        guard let first = path.first else { return self }
        var d = self
        if path.count == 1 {
            d[first] = v
        } else {
            d[first] = (d[first] as? [String: Any] ?? [:]).setting(Array(path.dropFirst()), v)
        }
        return d
    }
}

// MARK: - Reports

struct ReportsView: View {
    @EnvironmentObject var model: AppModel
    let serverID: String
    @State private var reports: [HubReport]?

    var body: some View {
        Form {
            if let reports {
                if reports.isEmpty {
                    Section {
                        Text(L("暫時沒有封鎖紀錄。客戶端偵測到端口被封時，紀錄會顯示在這裏。"))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        ForEach(reports.indices, id: \.self) { i in
                            row(reports[i])
                        }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("封鎖回報"))
        .pushedPage(L("封鎖回報"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            reports = try await model.api(serverID, "/api/reports", as: [HubReport].self)
        } catch {
            reports = reports ?? []
            model.say(error.localizedDescription, error: true)
        }
    }

    private func row(_ r: HubReport) -> some View {
        let title = switch r.kind {
        case "server": L("完全無法連接伺服器")
        case "protocol": L("\(protoName(r.proto)) 所有端口無法連接")
        default: L("\(protoName(r.proto)) 端口 \(r.port ?? 0) 被封")
        }
        let net = ["wifi": "Wi-Fi", "cellular": L("流動數據"), "ethernet": L("有線網絡"), "router": L("OpenWrt 路由器")][r.network ?? ""] ?? r.network
        let bits = [r.user, net, r.ip].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "，")
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                if let t = GoValue.date(r.time) {
                    Text(t.formatted(.relative(presentation: .named).locale(appLocale))).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(bits + ((r.detail ?? "").isEmpty ? "" : "：\(r.detail!)"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Admin password

struct PasswordView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let serverID: String
    @State private var old = ""
    @State private var new = ""
    @State private var again = ""
    @State private var busy = false
    @State private var error: String?

    private var ref: ServerRef? { model.state.servers.first { $0.id == serverID } }

    var body: some View {
        Form {
            Section {
                SecureField(L("目前的密碼"), text: $old)
                SecureField(L("新密碼（最少 8 個字元）"), text: $new)
                SecureField(L("再輸入新密碼"), text: $again)
            } footer: {
                Text(L("更改後，網頁面板和其他已登入的裝置要用新密碼重新登入；這部裝置會自動重新登入。"))
            }
            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            }
            Section {
                Button {
                    Task { await change() }
                } label: {
                    HStack {
                        Text(L("更改密碼"))
                        if busy {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(busy || old.isEmpty || new.count < 8 || new != again)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("管理員密碼"))
        .pushedPage(L("管理員密碼"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func change() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            _ = try await model.api(serverID, "POST", "/api/password", body: ["old": old, "new": new])
        } catch {
            self.error = error.localizedDescription
            return
        }
        // The old sign-in ended with the old password: sign in again.
        if let ref {
            _ = try? await model.signIn(url: ref.url, username: ref.username, password: new)
        }
        model.say(L("已更改管理員密碼"))
        dismiss()
    }
}
