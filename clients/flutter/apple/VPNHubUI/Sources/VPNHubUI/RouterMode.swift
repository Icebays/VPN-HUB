import SwiftUI

/// 客戶端, 伺服器: what a router is used as.
func modeName(_ mode: String) -> String {
    switch mode {
    case "server": return L("伺服器")
    case "both": return L("兩個都在運行")
    default: return L("客戶端")
    }
}

/// What the router answers for `mode`.
struct RouterMode {
    var mode = "client"
    /// There is room for the server's program.
    var ready = false
    /// It has been a server before: with its users and settings.
    var set = false
    var running = false
    var host = ""
    var panel: URL?
    var users = 0

    init(_ j: [String: Any]) {
        mode = j["mode"] as? String ?? "client"
        guard let v = j["server"] as? [String: Any] else { return }
        ready = v["ready"] as? Bool == true
        set = v["set"] as? Bool == true
        running = v["running"] as? Bool == true
        host = v["host"] as? String ?? ""
        users = v["users"] as? Int ?? 0
        if let p = v["panel"] as? String, !p.isEmpty { panel = URL(string: p) }
    }
}

/// The VPN-HUB server on this router; nil while it is being read.
struct RouterServerSection: View {
    let mode: RouterMode?

    var body: some View {
        Section {
            if let m = mode {
                ValueRow(L("狀態"), m.running ? L("運行中") : L("沒有運行"), color: m.running ? .green : .red)
                ValueRow(L("地址"), m.host)
                ValueRow(L("用戶"), "\(m.users)")
                if let url = m.panel {
                    Link(destination: url) { Label(L("管理面板"), systemImage: "arrow.up.right.square") }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } header: {
            Text(L("伺服器"))
        } footer: {
            Text(L("其他裝置用這個地址連回這部路由器。用戶、端口和協議在管理面板設定。"))
        }
    }
}

/// Client or server: one at a time.
struct RouterModeView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let routerID: String
    @StateObject private var task = RouterTask()
    @State private var now: RouterMode?
    @State private var to = ""
    @State private var host = ""
    @State private var password = ""
    @State private var asking = false

    private var changed: Bool { now != nil && !to.isEmpty && to != now?.mode }
    private var fresh: Bool { changed && to == "server" && now?.set == false }

    var body: some View {
        RouterForm(title: L("這部路由器用作"), task: task, loading: now == nil, action: changed ? L("更改") : nil, onAction: check) {
            Section {
                Picker(L("這部路由器用作"), selection: $to) {
                    choice("client", L("客戶端"), L("家裏的裝置經 VPN 上網"))
                    if now?.ready == true {
                        choice("server", L("伺服器"), L("你在外面的手機和電腦連回這部路由器上網"))
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .disabled(task.busy)
            } footer: {
                Text(footer)
            }
            if fresh {
                Section {
                    FieldLine(L("公開 IP 或域名"), $host, prompt: "home.example.com")
                    FieldLine(L("管理密碼"), $password, prompt: L("最少 8 個字"), kind: .secret)
                } header: {
                    Text(L("新的伺服器"))
                } footer: {
                    Text(L("寬頻 IP 會變的話，先在 DDNS 設定域名。管理面板的用戶名稱是 admin。"))
                }
                .disabled(task.busy)
            }
        }
        .task {
            task.run {
                let m = RouterMode(try await model.routerGet(routerID, "mode"))
                host = m.host
                to = m.mode
                if model.demo, UserDefaults.standard.bool(forKey: "toServer") { to = "server" }
                now = m
            }
        }
        .confirmationDialog(to == "server" ? L("改做伺服器？") : L("改做客戶端？"), isPresented: $asking, titleVisibility: .visible) {
            Button(L("更改"), action: change)
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(to == "server" ? L("路由器自己的 VPN 會停止，全屋直接上網。訂閱和設定會保留。") : L("伺服器會停止，連接著它的裝置會斷線。用戶和設定會保留。"))
        }
    }

    private func choice(_ tag: String, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
        .tag(tag)
    }

    private var footer: String {
        if task.busy, now != nil { return L("正在更改，約半分鐘。") }
        if now?.mode == "both" { return L("兩個都在運行。揀一個，另一個就會停止。") }
        return now?.ready == true ? L("兩個只可以用一個，設定會各自保留。") : L("路由器空間不足，沒有安裝伺服器程式")
    }

    private func check() {
        task.error = nil
        if fresh, host.trimmingCharacters(in: .whitespaces).isEmpty {
            task.error = L("請輸入公開 IP 或域名")
        } else if fresh, password.count < 8 {
            task.error = L("管理密碼最少 8 個字")
        } else {
            asking = true
        }
    }

    private func change() {
        var a: [String: Any] = ["mode": to]
        if fresh {
            a["host"] = host.trimmingCharacters(in: .whitespaces)
            a["password"] = password
        }
        task.run {
            _ = try await model.router(routerID, "become", a)
            model.say(to == "server" ? L("這部路由器現在是伺服器") : L("這部路由器現在是客戶端"))
            dismiss()
        }
    }
}
