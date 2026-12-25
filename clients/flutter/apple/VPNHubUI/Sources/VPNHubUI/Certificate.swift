import SwiftUI

// The panel's certificate: which one is in use, and a free one from
// Let's Encrypt. The server does the work; this page watches it.

struct HubCert: Decodable, Equatable {
    var names: [String]?
    var notAfter: String?
    var why: String?
}

struct HubACME: Decodable, Equatable {
    var auto: Bool?
    var method: String?
    var provider: String?
    var domain: String?
    var busy: Bool?
    var step: String?
    var error: String?
    var ddnsProvider: String?
    var providers: [String]?
}

struct HubTLS: Decodable, Equatable {
    var mode: String?
    var cert: HubCert?
    var error: String?
    var warning: String?
    var acme: HubACME?
}

struct CertificateView: View {
    @EnvironmentObject var model: AppModel
    let serverID: String

    @State private var info: HubTLS?
    @State private var error: String?
    @State private var way = "http"
    @State private var domain = ""
    @State private var token = ""
    @State private var keyID = ""
    @State private var secret = ""
    @State private var sending = false
    @State private var confirmReplace = false
    @State private var confirmSelf = false

    private var acme: HubACME { info?.acme ?? HubACME() }
    private var busy: Bool { acme.busy == true }

    private func name(_ p: String) -> String {
        ["cloudflare": "Cloudflare", "dnspod": "DNSPod", "aliyun": L("阿里雲"), "duckdns": "DuckDNS"][p] ?? p
    }

    private var ways: [(String, String)] {
        var out: [(String, String)] = []
        if let p = acme.ddnsProvider { out.append(("ddns", L("用 DDNS 的 \(name(p)) 帳戶"))) }
        for p in acme.providers ?? [] { out.append((p, name(p))) }
        out.append(("http", L("80 端口")))
        return out
    }

    var body: some View {
        Form {
            if let info {
                current(info)
                request
                if info.mode == "file", !busy {
                    Section {
                        Button(L("改回自簽證書"), role: .destructive) { confirmSelf = true }
                    }
                }
            } else if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Button(L("再試一次")) { Task { await load(first: true) } }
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
        .navigationTitle(L("TLS 證書"))
        .pushedPage(L("TLS 證書"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await load(first: true) }
        .task(id: busy) {
            while busy, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if !Task.isCancelled { await load() }
            }
        }
        .confirmationDialog(L("換成 Let's Encrypt 證書？"), isPresented: $confirmReplace, titleVisibility: .visible) {
            Button(L("申請")) { Task { await start() } }
        } message: {
            Text(L("申請成功後會取代現在的證書。用現在這張證書匯入的 App 可能要重新匯入。"))
        }
        .confirmationDialog(L("改回自簽證書？"), isPresented: $confirmSelf, titleVisibility: .visible) {
            Button(L("改回自簽"), role: .destructive) { Task { await selfSigned() } }
        } message: {
            Text(L("證書會從伺服器刪除，也不再自動續期。用這張證書匯入的 App 要重新匯入，通行密鑰也會暫停使用。"))
        }
    }

    private func current(_ t: HubTLS) -> some View {
        let own = t.mode == "file", auto = acme.auto == true
        let kind = own ? (auto ? "Let's Encrypt" : L("自己的證書"))
            : t.mode == "acme" ? "Let's Encrypt" : t.mode == "off" ? L("沒有使用 TLS") : L("自簽證書")
        let why = [t.error, t.cert?.why, t.warning].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        return Section {
            ValueRow(L("證書"), kind)
            if own, let c = t.cert {
                ValueRow(L("網域"), (c.names ?? []).joined(separator: ", "))
                if let d = GoValue.date(c.notAfter) {
                    ValueRow(L("有效期至"), d.formatted(.dateTime.year().month().day().locale(appLocale)),
                             color: d.timeIntervalSinceNow < 21 * 86400 ? .red : .secondary)
                }
            }
        } header: {
            Text(L("現在使用"))
        } footer: {
            if !why.isEmpty {
                Text(why).foregroundStyle(.red)
            } else if !own {
                Text(L("用瀏覽器開啟面板會有警告；App 用證書指紋核對，不受影響。"))
            } else if auto {
                Text(L("到期前會自動續期。"))
            }
        }
    }

    private var request: some View {
        let again = acme.provider == way ? L("不變") : ""
        return Section {
            Group {
                FieldLine(L("網域"), $domain, prompt: "vpn.example.com")
                Picker(L("驗證方法"), selection: $way) { ForEach(ways, id: \.0) { Text($0.1).tag($0.0) } }
                if way == "aliyun" {
                    FieldLine("AccessKey ID", $keyID)
                    FieldLine("AccessKey Secret", $secret, prompt: again, kind: .secret)
                } else if way != "http", way != "ddns" {
                    if way == "cloudflare" { CloudflareTokenLink() }
                    FieldLine("Token", $token, prompt: again, kind: .secret)
                }
            }
            .disabled(busy)
            if busy {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(acme.step ?? "").foregroundStyle(.secondary)
                }
            } else {
                if let e = acme.error, !e.isEmpty {
                    Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                Button(acme.auto == true ? L("重新申請") : L("申請證書")) {
                    if info?.mode == "file", acme.auto != true { confirmReplace = true } else { Task { await start() } }
                }
                .disabled(sending || domain.isEmpty)
            }
        } header: {
            Text(L("申請免費證書（Let's Encrypt）"))
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(hint)
                if let u = URL(string: "https://letsencrypt.org/repository/") {
                    Link(L("按下即表示同意 Let's Encrypt 服務條款"), destination: u).font(.footnote)
                }
            }
        }
    }

    private var hint: String {
        switch way {
        case "http": return L("網域要直接指向這部伺服器，80 端口要能從外面連到，而且沒有被其他程式使用。續期時也一樣。")
        case "aliyun": return L("請用只有 AliyunDNSFullAccess 權限的 RAM 子用戶 AccessKey，不要用主帳戶的。")
        case "dnspod": return L("Token 格式是 ID,Token。不用開端口。")
        default: return L("不用開端口，網域也可以開啟 Cloudflare 的橙色雲。")
        }
    }

    private func load(first: Bool = false) async {
        do {
            let t = try await model.api(serverID, "/api/tls", as: HubTLS.self)
            guard t.acme != nil else { throw BackendError(L("這部伺服器的版本未支援申請證書，請先更新伺服器")) }
            show(t, first: first)
        } catch {
            guard info == nil, !(error is CancellationError) else { return }
            let e = error.localizedDescription
            self.error = e.contains("404") ? L("這部伺服器的版本未支援申請證書，請先更新伺服器") : e
        }
    }

    private func show(_ t: HubTLS, first: Bool = false) {
        let was = busy
        info = t
        error = nil
        if first {
            domain = acme.domain ?? ""
            let used = acme.method == "http" ? "http" : acme.provider ?? "ddns"
            way = acme.auto == true && ways.contains { $0.0 == used } ? used : ways[0].0
        }
        if was, !busy {
            let e = acme.error ?? ""
            model.say(e.isEmpty ? L("已換上 Let's Encrypt 證書") : e, error: !e.isEmpty)
        }
    }

    private func start() async {
        sending = true
        defer { sending = false }
        func t(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        do {
            _ = try await model.api(serverID, "POST", "/api/tls/acme", body: [
                "domain": t(domain), "method": way == "http" ? "http" : "dns", "provider": way == "http" || way == "ddns" ? "" : way,
                "token": t(token), "username": t(keyID), "password": t(secret),
            ])
            await load()
        } catch {
            model.say(error.localizedDescription, error: true)
        }
    }

    private func selfSigned() async {
        do {
            _ = try await model.api(serverID, "DELETE", "/api/tls")
            model.say(L("已改回自簽證書"))
            await load()
        } catch {
            model.say(error.localizedDescription, error: true)
        }
    }
}

/// Opens Cloudflare's page for a new token, with the two permissions
/// filled in (DNS edit, zone read).
struct CloudflareTokenLink: View {
    private static let page = URL(string: "https://dash.cloudflare.com/profile/api-tokens?permissionGroupKeys=%5B%7B%22key%22%3A%22dns%22%2C%22type%22%3A%22edit%22%7D%2C%7B%22key%22%3A%22zone%22%2C%22type%22%3A%22read%22%7D%5D&accountId=*&zoneId=all&name=VPN-HUB")!

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Link(L("到 Cloudflare 建立 Token"), destination: Self.page)
            Text(L("權限已填好，登入後確認建立，再把 Token 複製貼上。")).font(.footnote).foregroundStyle(.secondary)
        }
    }
}
