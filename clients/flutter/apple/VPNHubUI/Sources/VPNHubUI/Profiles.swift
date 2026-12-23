import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Subscriptions: one per hub, from the admin's QR code or link.
struct ProfilesView: View {
    @EnvironmentObject var model: AppModel
    @State private var pasting = false
    @State private var link = ""
    @State private var scanning = false
    @State private var removing: ProfileItem?
    #if os(iOS) && canImport(CoreNFC)
    @State private var nfc = NFCSession()
    #endif

    var body: some View {
        List {
            Section {
                if model.state.profiles.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(L("未有訂閱"), systemImage: "server.rack").font(.headline)
                        Text(L("管理員在面板的「用戶 → 鏈接與二維碼」可以找到你的 VPN-HUB 二維碼。"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
                ForEach(model.state.profiles) { p in
                    row(p)
                }
            } footer: {
                Text(L("從管理員取得二維碼或 vpnhub:// 鏈接。端口輪換後，訂閱會在連接期間自動更新。"))
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .navigationTitle(L("訂閱"))
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { scanning = true } label: {
                    Label(L("掃描二維碼"), systemImage: "qrcode.viewfinder")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: paste) {
                    Label(L("貼上鏈接"), systemImage: "doc.on.clipboard")
                }
            }
            #if canImport(CoreNFC)
            if NFCSession.available {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: readNFC) {
                        Label(L("NFC 獲取"), systemImage: "wave.3.right")
                    }
                }
            }
            #endif
        }
        #else
        .safeAreaInset(edge: .bottom) {
            // The menu bar window has no toolbar.
            Button(action: paste) {
                Label(L("貼上 vpnhub:// 鏈接"), systemImage: "doc.on.clipboard").frame(maxWidth: .infinity)
            }
            .glassButton(prominent: true)
            .controlSize(.large)
            .capsuleButtons()
            .padding(14)
        }
        #endif
        .alert(L("導入訂閱"), isPresented: $pasting) {
            TextField(L("vpnhub://import?… 或 https://…/s/…"), text: $link)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            Button(L("取消"), role: .cancel) {}
            Button(L("導入")) {
                let l = link.trimmingCharacters(in: .whitespacesAndNewlines)
                if !l.isEmpty { Task { await model.importLink(l) } }
            }
        } message: {
            Text(L("貼上管理員給你的鏈接。"))
        }
        .confirmationDialog(
            L("刪除「\(removing?.name ?? "")」？"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible
        ) {
            Button(L("刪除"), role: .destructive) {
                if let p = removing { model.fire("removeProfile", ["id": p.id]) }
            }
        } message: {
            Text(L("需要重新掃描二維碼或貼上鏈接才能再用。"))
        }
        #if os(iOS)
        .sheet(isPresented: $scanning) {
            ScannerView(title: L("掃描訂閱二維碼")) { code in
                scanning = false
                Task { await model.importLink(code) }
            }
        }
        #endif
    }

    private func row(_ p: ProfileItem) -> some View {
        let selected = model.state.activeId == p.id
        return Button {
            model.select(profile: p.id)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.brand : Color.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(.body.weight(selected ? .semibold : .regular)).foregroundStyle(.primary)
                    Text(detail(p)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { removing = p } label: { Label(L("刪除"), systemImage: "trash") }
            Button { update(p) } label: { Label(L("更新"), systemImage: "arrow.clockwise") }
                .tint(Color.brand)
        }
        .contextMenu {
            Button { update(p) } label: { Label(L("更新"), systemImage: "arrow.clockwise") }
            Button(role: .destructive) { removing = p } label: { Label(L("刪除"), systemImage: "trash") }
        }
    }

    private func detail(_ p: ProfileItem) -> String {
        let place = [p.place, p.host.isEmpty ? nil : p.host].compactMap { $0 }.joined(separator: "　")
        let updated = p.updatedAt.map {
            date(ms: $0).formatted(Date.RelativeFormatStyle(presentation: .named, locale: appLocale))
        } ?? L("從未")
        var lines = [place, L("\(p.nodes.count) 條線路 · 更新於\(updated)")].filter { !$0.isEmpty }
        if p.pinned { lines.append(L("伺服器證書已鎖定")) }
        return lines.joined(separator: "\n")
    }

    private func update(_ p: ProfileItem) {
        model.fire("updateProfile", ["id": p.id], done: L("已更新"), failure: L("更新失敗"))
    }

    #if os(iOS) && canImport(CoreNFC)
    /// From an admin's Android phone (NFC 傳送) or a VPN-HUB sticker.
    private func readNFC() {
        Task {
            do {
                let link = try await nfc.read()
                await model.importLink(link)
            } catch let e as BackendError where e.code == "cancelled" {
            } catch {
                model.say(L("NFC 讀取失敗：\(error.localizedDescription)"), error: true)
            }
        }
    }
    #endif

    private func paste() {
        #if os(iOS)
        let text = UIPasteboard.general.string ?? ""
        #else
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        #endif
        link = text.trimmingCharacters(in: .whitespacesAndNewlines)
        pasting = true
    }
}
