import AuthenticationServices
import SwiftUI

// Admin passkeys. A self-hosted panel's domain is not one the app can
// claim for native passkeys, so the panel's passkey page opens in the
// system's web authentication sheet: it shares Safari's passkeys (iCloud
// Keychain) and closes itself when the page returns to vpnhub://.

/// The panel's passkey page in the system browser sheet.
final class PasskeyBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    /// [closed] gets true when the person closed the sheet themselves.
    func start(_ url: URL, closed: @escaping (Bool) -> Void) {
        let s = ASWebAuthenticationSession(url: url, callbackURLScheme: "vpnhub") { _, error in
            let cancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
            Task { @MainActor in closed(cancelled) }
        }
        s.presentationContextProvider = self
        // Keep Safari's state: its passkeys and the panel's cookies.
        s.prefersEphemeralWebBrowserSession = false
        session = s
        if !s.start() { closed(true) }
    }

    func cancel() {
        session?.cancel()
        session = nil
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first ?? ASPresentationAnchor()
        #else
        return NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
        #endif
    }
}

/// Resumes once, from whichever finishes first: the sign-in or the sheet.
@MainActor
private final class Once {
    var cont: CheckedContinuation<String, Error>?
    let browser = PasskeyBrowser()
    init(_ c: CheckedContinuation<String, Error>) { cont = c }
    func finish(_ r: Result<String, Error>) {
        guard let c = cont else { return }
        cont = nil
        browser.cancel()
        c.resume(with: r)
    }
}

extension AppModel {
    /// After a sign-in answered "passkey": shows the passkey page and
    /// waits for the server. Returns the server's name.
    func finishWithPasskey(_ e: BackendError) async throws -> String {
        guard let s = e.details, let url = URL(string: s),
              let ticket = URLComponents(string: "x:?" + (url.fragment ?? ""))?.queryItems?.first(where: { $0.name == "ticket" })?.value
        else { throw e }
        return try await withCheckedThrowingContinuation { cont in
            let once = Once(cont)
            once.browser.start(url) { cancelled in
                if cancelled { once.finish(.failure(BackendError(L("已取消")))) }
            }
            Task {
                do {
                    let r = try await self.backend.call("adminPasskeyWait", ["ticket": ticket]) as? [String: Any]
                    once.finish(.success(r?["name"] as? String ?? ""))
                } catch {
                    once.finish(.failure(error))
                }
            }
        }
    }

    /// The panel's "add to the phone app" link (vpnhub://admin?…).
    func addServer(link: String) async {
        do {
            let r = try await backend.call("openLink", ["link": link])
            tab = .manage
            say(r as? String ?? L("已加入管理"))
        } catch let e as BackendError where e.code == "passkey" {
            do {
                let name = try await finishWithPasskey(e)
                tab = .manage
                say(L("已加入管理：\(name)"))
            } catch {
                say(L("加入失敗：\(error.localizedDescription)"), error: true)
            }
        } catch {
            say(L("加入失敗：\(error.localizedDescription)"), error: true)
        }
    }
}

// MARK: - Managing a server's passkeys

struct PasskeyItem: Decodable, Identifiable, Equatable {
    var id: String
    var name: String
    var rpId: String?
    var usable: Bool?
    var lastUsed: String?
}

struct PasskeyInfo: Decodable, Equatable {
    var eligible: Bool?
    var reason: String?
    var rpId: String?
    var required: Bool?
    var active: Bool?
    var passkeys: [PasskeyItem]?
}

struct PasskeysView: View {
    @EnvironmentObject var model: AppModel
    let serverID: String

    @State private var info: PasskeyInfo?
    @State private var error: String?
    @State private var busy = false
    @State private var confirmOn = false
    @State private var confirmOff = false
    @State private var deleting: PasskeyItem?
    @State private var browser = PasskeyBrowser()

    var body: some View {
        Form {
            if let k = info {
                let eligible = k.eligible == true
                let list = k.passkeys ?? []
                Section {
                    Toggle(L("登入時需要通行密鑰"), isOn: Binding(
                        get: { k.required == true },
                        set: { $0 ? (confirmOn = true) : (confirmOff = true) }
                    ))
                    .disabled(!eligible || (!list.contains { $0.usable == true } && k.required != true))
                } footer: {
                    if !eligible {
                        Text(k.reason ?? L("需要網域和有效憑證")).foregroundStyle(.orange)
                    } else if k.required == true, k.active != true {
                        Text(L("這個網域沒有可用的通行密鑰，暫時只需要密碼。請新增一個。")).foregroundStyle(.orange)
                    } else {
                        Text(L("開啟後，在面板或 App 登入時，輸入密碼後要用通行密鑰確認（Face ID、Touch ID 或螢幕鎖）。這部裝置確認一次之後不用再登入。"))
                    }
                }
                Section(L("已登記")) {
                    ForEach(list) { p in
                        HStack(spacing: 12) {
                            RowIcon(symbol: "person.badge.key.fill", tint: p.usable == true ? .brand : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.body.weight(.semibold))
                                Text(p.usable == true ? (p.rpId ?? "") : L("為 \(p.rpId ?? "") 建立，現在的網域用不到"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) { deleting = p } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(L("刪除\(p.name)"))
                        }
                    }
                    Button {
                        Task { await add() }
                    } label: {
                        Label(L("新增通行密鑰"), systemImage: "plus.circle.fill")
                    }
                    .disabled(!eligible)
                }
            } else if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Button(L("再試一次")) { Task { await load() } }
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
        .busyOverlay(busy)
        .navigationTitle(L("通行密鑰"))
        .pushedPage(L("通行密鑰"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog(L("登入時需要通行密鑰？"), isPresented: $confirmOn, titleVisibility: .visible) {
            Button(L("開啟通行密鑰")) { Task { await setRequired(true) } }
        } message: {
            Text(L("其他已登入的瀏覽器和 App 會被登出，要用密碼加通行密鑰再登入。這部裝置會保持登入。"))
        }
        .confirmationDialog(L("關閉通行密鑰？"), isPresented: $confirmOff, titleVisibility: .visible) {
            Button(L("關閉"), role: .destructive) { Task { await setRequired(false) } }
        } message: {
            Text(L("之後只用密碼就可以登入。"))
        }
        .confirmationDialog(L("刪除「\(deleting?.name ?? "")」？"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button(L("刪除"), role: .destructive) {
                if let p = deleting { Task { await delete(p) } }
            }
        } message: {
            Text(L("之後不能再用它登入。"))
        }
    }

    private func load() async {
        do {
            info = try await model.api(serverID, "/api/passkeys", as: PasskeyInfo.self)
            error = nil
        } catch {
            self.error = error.localizedDescription.contains("404") ? L("這部伺服器的版本未支援通行密鑰，請先更新伺服器") : error.localizedDescription
        }
    }

    private func add() async {
        do {
            guard let d = try await model.api(serverID, "POST", "/api/passkeys/browser", body: [String: Any]()),
                  let o = try JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let s = o["url"] as? String, let url = URL(string: s)
            else { throw BackendError(L("伺服器沒有回應")) }
            browser.start(url) { _ in Task { await load() } }
        } catch {
            model.say(error.localizedDescription, error: true)
        }
    }

    private func setRequired(_ on: Bool) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await model.api(serverID, "PUT", "/api/passkeys/required", body: ["required": on])
            model.say(on ? L("已開啟通行密鑰") : L("已關閉通行密鑰"))
        } catch {
            model.say(error.localizedDescription, error: true)
        }
        await load()
    }

    private func delete(_ p: PasskeyItem) async {
        busy = true
        defer { busy = false }
        let id = p.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? p.id
        do {
            _ = try await model.api(serverID, "DELETE", "/api/passkeys/\(id)")
            model.say(L("已刪除"))
        } catch {
            model.say(error.localizedDescription, error: true)
        }
        await load()
    }
}
