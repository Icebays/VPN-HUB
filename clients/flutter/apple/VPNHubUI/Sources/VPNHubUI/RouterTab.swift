import SwiftUI

/// The router tab: the paired VPN-HUB router's page, or how to pair one.
struct RouterTab: View {
    @EnvironmentObject var model: AppModel
    @State private var chosen: String?
    @State private var pairing = false
    @State private var scanning = false

    var body: some View {
        let routers = model.state.routers
        Group {
            if let r = routers.first(where: { $0.id == chosen }) ?? routers.first {
                VStack(spacing: 0) {
                    if routers.count > 1 {
                        Picker("路由器", selection: Binding(get: { r.id }, set: { chosen = $0 })) {
                            ForEach(routers) { Text($0.name).tag($0.id) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    RouterView(routerID: r.id, asSheet: false)
                        .id(r.id)
                }
            } else {
                unpaired
            }
        }
        #if os(iOS)
        .navigationTitle("路由器")
        #endif
        .sheet(isPresented: $pairing) {
            PairRouterView(host: model.state.lanRouter?.host ?? "", name: model.state.lanRouter?.name ?? "OpenWrt")
                .environmentObject(model)
        }
        #if os(iOS)
        .sheet(isPresented: $scanning) {
            ScannerView(title: "掃描路由器配對二維碼") { code in
                scanning = false
                Task {
                    if let r = await model.run("pairRouterLink", ["link": code], failure: "配對失敗").value as? [String: Any] {
                        model.say("已和路由器「\(r["name"] as? String ?? "")」配對")
                    }
                }
            }
        }
        #endif
    }

    /// No router paired yet: say so, and offer the router found on this
    /// network (as the connect page does) or the QR code.
    private var unpaired: some View {
        let lan = model.state.lanRouter.flatMap { $0.paired ? nil : $0 }
        return ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "wifi.router")
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(.secondary)
                    .padding(.top, 40)
                VStack(spacing: 8) {
                    Text("未有配對路由器").font(.title2.weight(.bold))
                    Text("VPN-HUB 路由器要先和這部裝置配對，才可以在 App 查看線路、切換節點和設定每部裝置的上網方式。只需配對一次。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                if let lan {
                    VStack(spacing: 8) {
                        VpnButton(title: "配對「\(lan.name)」", symbol: "link", tint: .brand) { pairing = true }
                        Text("已在這個網絡找到 VPN-HUB 路由器（\(lan.host)），用路由器管理密碼配對。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 6)
                } else {
                    Label("連上 VPN-HUB 路由器的 Wi-Fi 後，這裡和連接頁會出現配對按鈕。", systemImage: "wifi")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(14)
                        .frame(maxWidth: .infinity)
                        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                #if os(iOS)
                VStack(spacing: 6) {
                    Button { scanning = true } label: {
                        Label("掃描配對二維碼", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .controlSize(.large)
                    .capsuleButtons()
                    Text("二維碼在路由器 LuCI「服務 → VPN-HUB 客戶端 → 顯示配對二維碼」。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                #endif
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
        }
    }
}
