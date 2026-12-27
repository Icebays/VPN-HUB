import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let s = model.state.settings
        Form {
            Section {
                Wordmark(height: 34)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }

            Section {
                Picker(L("語言"), selection: Binding(get: { s.language }, set: { model.setLanguage($0) })) {
                    Text(L("跟隨系統")).tag("")
                    ForEach(Lang.allCases) { Text($0.label).tag($0.rawValue) }
                }
            }

            Section {
                Picker(L("智能選擇偏好"), selection: bind(s.preference, "preference")) {
                    Text(L("平衡")).tag("balanced")
                    Text(L("速度優先")).tag("speed")
                    Text(L("隱蔽優先")).tag("stealth")
                }
                .pickerStyle(.segmented)
                #if os(iOS)
                .labelsHidden()
                #endif
            } header: {
                Text(L("線路選擇"))
            } footer: {
                Text(preferenceHelp(s.preference))
            }

            Section {
                Toggle(isOn: bind(s.autoReport, "auto_report")) {
                    Text(L("自動偵測並回報封鎖"))
                    Text(L("端口或協議連續兩次偵測失敗時，通知伺服器立即更換端口"))
                }
                Toggle(isOn: bind(s.bypassCN, "bypass_cn")) {
                    Text(L("國內網站直連"))
                    Text(L("中國大陸網站和 IP 不經過代理"))
                }
            }

            if let p = model.state.active, p.canHop {
                Section {
                    NavigationLink {
                        HopView()
                    } label: {
                        HStack(spacing: 12) {
                            RowIcon(symbol: "point.3.connected.trianglepath.dotted", tint: .purple)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("多跳"))
                                Text(p.hopExit.map { L("出口：\($0.label)") } ?? L("經主機再連去其他國家"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text(L("高級"))
                }
            }

            Section(L("VPN-HUB 路由器")) {
                Toggle(isOn: bind(s.autoPauseOnRouter, "auto_pause_on_router")) {
                    Text(L("在 VPN-HUB 路由器的網絡自動暫停"))
                    Text(L("連上已翻牆的路由器（包括其下的子路由或旁路由）時暫停本機 VPN，離開後自動恢復。自己按連接則不會暫停"))
                }
            }

            #if os(macOS)
            // The app from TestFlight has the system's own VPN instead.
            if !Self.hasTunnel {
                Section(L("連接方式")) {
                    Picker(L("連接方式"), selection: bind(s.desktopMode, "desktop_mode")) {
                        VStack(alignment: .leading) {
                            Text(L("系統代理模式"))
                            Text(L("不需要管理員權限；瀏覽器和大部分應用可用")).font(.caption).foregroundStyle(.secondary)
                        }
                        .tag("proxy")
                        VStack(alignment: .leading) {
                            Text(L("TUN 全局模式"))
                            Text(L("接管所有流量；連接時會要求輸入管理員密碼")).font(.caption).foregroundStyle(.secondary)
                        }
                        .tag("tun")
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                }
            }
            #endif

            #if os(macOS)
            Section { ValueRow(L("本地代理（SOCKS5 / HTTP）"), "127.0.0.1:\(String(s.mixedPort))") }
            #endif
        }
        .formStyle(.grouped)
        .navigationTitle(L("設定"))
    }

    #if os(macOS)
    private static let hasTunnel = Bundle.main.builtInPlugInsURL
        .map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("PacketTunnel.appex").path) } ?? false
    #endif

    /// A binding to one setting that saves through the Dart side.
    private func bind<T>(_ value: T, _ key: String) -> Binding<T> {
        Binding(get: { value }, set: { model.set([key: $0]) })
    }

    private func preferenceHelp(_ p: String) -> String {
        switch p {
        case "speed": L("主要按延遲和穩定度挑選；適合網絡環境寬鬆的地方。")
        case "stealth": L("盡量避開特徵明顯的 WireGuard 和 OpenVPN；適合敏感時期。")
        default: L("優先使用難以識別的 VLESS-Reality 和 Hysteria2，只有明顯更快時才改用其他協議。")
        }
    }
}
