import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let s = model.state.settings
        Form {
            Section {
                Picker("智能選擇偏好", selection: bind(s.preference, "preference")) {
                    Text("平衡").tag("balanced")
                    Text("速度優先").tag("speed")
                    Text("隱蔽優先").tag("stealth")
                }
                .pickerStyle(.segmented)
                #if os(iOS)
                .labelsHidden()
                #endif
            } header: {
                Text("線路選擇")
            } footer: {
                Text(preferenceHelp(s.preference))
            }

            Section {
                Toggle(isOn: bind(s.autoReport, "auto_report")) {
                    Text("自動偵測並回報封鎖")
                    Text("端口或協議連續兩次偵測失敗時，通知伺服器立即更換端口")
                }
                Toggle(isOn: bind(s.bypassCN, "bypass_cn")) {
                    Text("國內網站直連")
                    Text("中國大陸網站和 IP 不經過代理")
                }
            }

            Section("VPN-HUB 路由器") {
                Toggle(isOn: bind(s.autoPauseOnRouter, "auto_pause_on_router")) {
                    Text("在 VPN-HUB 路由器的網絡自動暫停")
                    Text("連上已翻牆的路由器（包括其下的子路由或旁路由）時暫停本機 VPN，離開後自動恢復。自己按連接則不會暫停")
                }
                ForEach(model.state.routers) { r in
                    NavigationLink {
                        RouterView(routerID: r.id, asSheet: false)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name)
                                Text("\(r.host) · 已配對").font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "wifi.router.fill").foregroundStyle(Color.brand)
                        }
                    }
                }
                if model.state.routers.isEmpty {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("尚未配對路由器")
                            Text(model.state.lanRouter == nil ? "連上 VPN-HUB 路由器的 Wi-Fi 後，連接頁會出現配對入口" : "在連接頁按路由器卡片配對")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "wifi.router").foregroundStyle(.secondary)
                    }
                }
            }

            #if os(macOS)
            Section("連接方式") {
                Picker("連接方式", selection: bind(s.desktopMode, "desktop_mode")) {
                    VStack(alignment: .leading) {
                        Text("系統代理模式")
                        Text("不需要管理員權限；瀏覽器和大部分應用可用").font(.caption).foregroundStyle(.secondary)
                    }
                    .tag("proxy")
                    VStack(alignment: .leading) {
                        Text("TUN 全局模式")
                        Text("接管所有流量；連接時會要求輸入管理員密碼").font(.caption).foregroundStyle(.secondary)
                    }
                    .tag("tun")
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            }
            #endif

            Section("關於防封") {
                Text(about(s))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .padding(.vertical, 4)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("設定")
    }

    /// A binding to one setting that saves through the Dart side.
    private func bind<T>(_ value: T, _ key: String) -> Binding<T> {
        Binding(get: { value }, set: { model.set([key: $0]) })
    }

    private func preferenceHelp(_ p: String) -> String {
        switch p {
        case "speed": "主要按延遲和穩定度挑選；適合網絡環境寬鬆的地方。"
        case "stealth": "盡量避開特徵明顯的 WireGuard 和 OpenVPN；適合敏感時期。"
        default: "優先使用難以識別的 VLESS-Reality 和 Hysteria2，只有明顯更快時才改用其他協議。"
        }
    }

    private func about(_ s: SettingsItem) -> String {
        var t = "伺服器會定時更換公開端口，舊端口保留一段寬限期。連接期間 App 每兩分鐘測試一次所有線路，"
            + "網絡變更（例如 Wi-Fi 轉流動數據）時立即重新評估：本機網絡不通時不會誤報；"
            + "只有 UDP 協議失敗時判斷為網絡限制 UDP；所有線路都失敗時判斷為伺服器 IP 被封，並在恢復後通知管理員。"
        #if os(macOS)
        t += "\n\n本地代理：SOCKS5 / HTTP 127.0.0.1:\(s.mixedPort)"
        #endif
        return t
    }
}
