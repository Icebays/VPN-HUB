import SwiftUI

/// Multi Hop: traffic goes to the host first, then on to a NordVPN,
/// Surfshark or WireGuard server in another country. The admin turns it
/// on per user; here the user picks the exit and which traffic takes it.
struct HopView: View {
    @EnvironmentObject var model: AppModel
    @State private var picking = false
    @State private var newDomain = ""

    var body: some View {
        let s = model.state
        let exit = s.active?.hopExit
        let mode = s.settings.hopMode
        let domains = s.settings.hopDomains
        Form {
            Section {
                Button {
                    picking = true
                } label: {
                    HStack(spacing: 12) {
                        Text(exit?.flag ?? "🌐").font(.title2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exit?.label ?? "未選擇出口").font(.body.weight(.semibold)).foregroundStyle(.primary)
                            Text(exit.map(status) ?? "揀一個國家，流量會先到主機，再由主機轉去那裏")
                                .font(.caption)
                                .foregroundStyle(exit?.error != nil ? Color.orange : Color.secondary)
                                .lineLimit(2)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            } header: {
                Text("出口")
            } footer: {
                Text("出口由管理員的 NordVPN、Surfshark 或 WireGuard 帳戶提供，你不用自己設定。同一個用戶的所有裝置共用一個出口。")
            }

            if exit != nil {
                Section {
                    Picker("經出口的流量", selection: Binding(get: { mode }, set: { model.setHopMode($0, domains: domains) })) {
                        Text("全部經出口").tag("all")
                        Text("只限以下網域").tag("only")
                        Text("以下網域以外").tag("except")
                        Text("不使用多跳").tag("off")
                    }
                    #if os(iOS)
                    .pickerStyle(.inline)
                    .labelsHidden()
                    #else
                    .pickerStyle(.radioGroup)
                    #endif
                } header: {
                    Text("這部裝置")
                } footer: {
                    Text(modeHelp(mode))
                }

                if mode == "only" || mode == "except" {
                    Section {
                        ForEach(domains, id: \.self) { d in
                            HStack {
                                Text(d)
                                Spacer()
                                Button(role: .destructive) {
                                    model.setHopMode(mode, domains: domains.filter { $0 != d })
                                } label: {
                                    Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("移除 \(d)")
                            }
                        }
                        HStack {
                            TextField("例如 netflix.com", text: $newDomain)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                .keyboardType(.URL)
                                #endif
                                .autocorrectionDisabled()
                                .onSubmit(add)
                            Button("加入", action: add).disabled(Self.clean(newDomain).isEmpty)
                        }
                    } header: {
                        Text(mode == "only" ? "經出口的網域" : "不經出口的網域")
                    } footer: {
                        Text("包括子網域：加入 netflix.com 也會包括 www.netflix.com。")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("多跳")
        .sheet(isPresented: $picking) {
            HopExitPicker(current: exit?.id)
                .environmentObject(model)
        }
    }

    private func add() {
        let d = Self.clean(newDomain)
        guard !d.isEmpty else { return }
        let s = model.state.settings
        if !s.hopDomains.contains(d) { model.setHopMode(s.hopMode, domains: s.hopDomains + [d]) }
        newDomain = ""
    }

    /// The bare domain from what was typed or pasted (a URL works too).
    static func clean(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = t.range(of: "://") { t = String(t[r.upperBound...]) }
        if let i = t.firstIndex(where: { "/?#:".contains($0) }) { t = String(t[..<i]) }
        while t.hasPrefix("*.") || t.hasPrefix(".") { t.removeFirst(t.hasPrefix("*.") ? 2 : 1) }
        if t.hasPrefix("www.") { t.removeFirst(4) }
        return t.contains(".") && t.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) ? t : ""
    }

    private func status(_ e: HopExitItem) -> String {
        if let err = e.error { return "未能連接出口：\(err)" }
        var t = e.providerLabel
        if !e.ready { t += " · 準備中" } else if let srv = e.server { t += " · \(srv)" }
        if let load = e.load { t += " · 負載 \(load)%" }
        return t
    }

    private func modeHelp(_ m: String) -> String {
        switch m {
        case "only": "只有以下網域經主機再去出口國家，其他流量照常只經主機。"
        case "except": "以下網域照常只經主機，其他流量都經出口國家。"
        case "off": "這部裝置不經出口，其他裝置不受影響。"
        default: "這部裝置的所有流量都先到主機，再去出口國家。"
        }
    }
}

/// Every exit the admin's accounts offer, searchable.
struct HopExitPicker: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var current: String?
    @State private var exits: [HopExitItem] = []
    @State private var loading = true
    @State private var failed: String?
    @State private var query = ""
    @State private var saving = false

    var body: some View {
        NavigationStack {
            List {
                if let failed {
                    Text(failed).foregroundStyle(.orange)
                } else if !loading && exits.isEmpty {
                    Text("管理員未有加入出口。請管理員在管理面板的「多跳」連接 NordVPN、Surfshark 或上載 WireGuard 檔案。")
                        .foregroundStyle(.secondary)
                }
                if current != nil && query.isEmpty {
                    Button(role: .destructive) {
                        pick("")
                    } label: {
                        Label("取消多跳", systemImage: "xmark.circle")
                    }
                }
                ForEach(shown) { e in
                    Button {
                        pick(e.id)
                    } label: {
                        HStack(spacing: 12) {
                            Text(e.flag).font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.label).foregroundStyle(.primary)
                                Text(e.load.map { "\(e.providerLabel) · 負載 \($0)%" } ?? e.providerLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if e.id == current {
                                Image(systemName: "checkmark").foregroundStyle(Color.brand)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                }
            }
            .overlay { if loading { ProgressView() } }
            .searchable(text: $query, prompt: "搜尋國家或城市")
            .navigationTitle("多跳出口")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(width: 360, height: 520)
        #endif
        .task { await load() }
    }

    private var shown: [HopExitItem] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return exits }
        return exits.filter {
            $0.label.lowercased().contains(q) || $0.providerLabel.lowercased().contains(q) || ($0.country?.lowercased() == q)
        }
    }

    private func load() async {
        do {
            exits = try await model.hopExits()
        } catch {
            failed = "未能取得出口：\(error.localizedDescription)"
        }
        loading = false
    }

    private func pick(_ id: String) {
        saving = true
        Task {
            if await model.setHopExit(id) { dismiss() }
            saving = false
        }
    }
}
