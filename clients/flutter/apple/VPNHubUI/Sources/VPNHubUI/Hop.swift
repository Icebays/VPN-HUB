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
                        FlagView(code: exit?.country, width: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exit?.label ?? L("未選擇出口")).font(.body.weight(.semibold)).foregroundStyle(.primary)
                            Text(exit.map(status) ?? L("揀一個國家，流量會先到主機，再由主機轉去那裏"))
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
                Text(L("出口"))
            } footer: {
                Text(L("出口由管理員的 NordVPN、Surfshark 或 WireGuard 帳戶提供，你不用自己設定。同一個用戶的所有裝置共用一個出口。"))
            }

            if exit != nil {
                Section {
                    Picker(L("經出口的流量"), selection: Binding(get: { mode }, set: { model.setHopMode($0, domains: domains) })) {
                        Text(L("全部經出口")).tag("all")
                        Text(L("只限以下網域")).tag("only")
                        Text(L("以下網域以外")).tag("except")
                        Text(L("不使用多跳")).tag("off")
                    }
                    #if os(iOS)
                    .pickerStyle(.inline)
                    .labelsHidden()
                    #else
                    .pickerStyle(.radioGroup)
                    #endif
                } header: {
                    Text(L("這部裝置"))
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
                                .accessibilityLabel(L("移除 \(d)"))
                            }
                        }
                        HStack {
                            TextField(L("例如 netflix.com"), text: $newDomain)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                .keyboardType(.URL)
                                #endif
                                .autocorrectionDisabled()
                                .onSubmit(add)
                            Button(L("加入"), action: add).disabled(Self.clean(newDomain).isEmpty)
                        }
                    } header: {
                        Text(mode == "only" ? L("經出口的網域") : L("不經出口的網域"))
                    } footer: {
                        Text(L("包括子網域：加入 netflix.com 也會包括 www.netflix.com。"))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("多跳"))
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
        if let err = e.error { return L("未能連接出口：\(err)") }
        var t = e.providerLabel
        if !e.ready { t += L(" · 準備中") } else if let srv = e.server { t += " · \(srv)" }
        if let load = e.load { t += L(" · 負載 \(load)%") }
        return t
    }

    private func modeHelp(_ m: String) -> String {
        switch m {
        case "only": L("只有以下網域經主機再去出口國家，其他流量照常只經主機。")
        case "except": L("以下網域照常只經主機，其他流量都經出口國家。")
        case "off": L("這部裝置不經出口，其他裝置不受影響。")
        default: L("這部裝置的所有流量都先到主機，再去出口國家。")
        }
    }
}

/// The continents as the app logic names them, in the order of the list.
let hopRegions = ["亞洲", "北美洲", "歐洲", "大洋洲", "中南美洲", "非洲", "其他"]

/// Countries people near China pick most, shown first.
let hopRecommended = ["JP", "TW", "SG", "HK", "US", "KR", "GB"]

/// Every exit the admin's accounts offer (about 100 countries, several
/// hundred cities): recommended countries first, then by continent. A
/// country picks its least busy server, or opens to show its cities;
/// searching lists matching cities.
struct HopExitPicker: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var current: String?
    /// The places of a router's own VPN: one is always picked.
    var places = false
    /// What letting the router pick is called, when it may.
    var automatic: String? = nil
    /// Where the exits come from and how the pick is saved: by default this
    /// user's own; a router's, or an admin's for a user, otherwise.
    var loader: (() async throws -> [HopExitItem])? = nil
    var saver: ((String) async -> Bool)? = nil
    @State private var exits: [HopExitItem] = []
    @State private var loading = true
    @State private var failed: String?
    @State private var query = ""
    @State private var saving = false
    @State private var open: Set<String> = []

    private var byCountry: [String: [HopExitItem]] {
        Dictionary(grouping: exits) { $0.country ?? "" }.mapValues { list in
            list.sorted { ($0.city ?? $0.label) < ($1.city ?? $1.label) }
        }
    }

    var body: some View {
        let groups = byCountry
        NavigationStack {
            List {
                if let failed {
                    Text(failed).foregroundStyle(.orange)
                } else if !loading && exits.isEmpty {
                    Text(places ? L("讀取失敗") : L("管理員未有加入出口。請管理員在管理面板的「多跳」連接 NordVPN、Surfshark 或上載 WireGuard 檔案。"))
                        .foregroundStyle(.secondary)
                }
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    if let automatic {
                        Button {
                            pick("")
                        } label: {
                            HStack {
                                Text(automatic).foregroundStyle(.primary)
                                Spacer(minLength: 0)
                                if current == nil { Image(systemName: "checkmark").foregroundStyle(Color.brand).fontWeight(.semibold) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if current != nil, !places {
                        Button(role: .destructive) {
                            pick("")
                        } label: {
                            Label(L("取消多跳"), systemImage: "xmark.circle")
                        }
                    }
                    let rec = hopRecommended.filter { groups[$0] != nil }
                    if !rec.isEmpty {
                        Section(L("推薦")) {
                            ForEach(rec, id: \.self) { code in countryRow(code, groups[code]!, expandable: false) }
                        }
                    }
                    ForEach(hopRegions, id: \.self) { region in
                        let codes = groups.keys.filter { (groups[$0]?.first?.region ?? "其他") == region }.sorted()
                        if !codes.isEmpty {
                            Section("\(L(any: region))（\(codes.count)）") {
                                ForEach(codes, id: \.self) { code in
                                    countryRow(code, groups[code]!, expandable: true)
                                    if open.contains(code) {
                                        ForEach(groups[code]!) { e in exitRow(e, nested: true) }
                                    }
                                }
                            }
                        }
                    }
                } else {
                    ForEach(matches) { e in exitRow(e, nested: false) }
                }
            }
            .overlay { if loading { ProgressView() } }
            .searchable(text: $query, prompt: L("搜尋國家或城市"))
            .navigationTitle(title(groups.count))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(width: 380, height: 560)
        #endif
        .task { await load() }
    }

    private func title(_ n: Int) -> String {
        if places { return exits.isEmpty ? L("選擇地點") : L("選擇地點（\(n)）") }
        return exits.isEmpty ? L("選擇出口國家") : L("選擇出口國家（\(n)）")
    }

    private func countryRow(_ code: String, _ list: [HopExitItem], expandable: Bool) -> some View {
        let best = list.min { $0.score < $1.score }!
        let here = list.contains { $0.id == current }
        let many = list.count > 1
        let name = code.isEmpty ? L("自訂出口") : (best.countryName ?? code)
        return HStack(spacing: 12) {
            Button {
                pick(best.id)
            } label: {
                HStack(spacing: 12) {
                    FlagView(code: code.isEmpty ? nil : code, width: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).foregroundStyle(.primary)
                        Text(many
                            ? L("\(list.count) 個地點") + (best.load.map { L(" · 最低負載 \($0)%") } ?? "")
                            : best.providerLabel + (best.load.map { L(" · 負載 \($0)%") } ?? ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if here {
                        Image(systemName: "checkmark").foregroundStyle(Color.brand).fontWeight(.semibold)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(saving)
            if many && expandable {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if open.contains(code) { open.remove(code) } else { open.insert(code) }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .rotationEffect(.degrees(open.contains(code) ? 180 : 0))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel(open.contains(code) ? L("收起\(name)的城市") : L("顯示\(name)的城市"))
            }
        }
    }

    private func exitRow(_ e: HopExitItem, nested: Bool) -> some View {
        Button {
            pick(e.id)
        } label: {
            HStack(spacing: 12) {
                if nested {
                    Color.clear.frame(width: 32, height: 1)
                } else {
                    FlagView(code: e.country, width: 32)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(nested ? (e.city ?? e.label) : e.label).foregroundStyle(.primary)
                    Text(e.providerLabel + (e.load.map { L(" · 負載 \($0)%") } ?? "") + (e.ready ? "" : L(" · 準備中")))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if e.id == current {
                    Image(systemName: "checkmark").foregroundStyle(Color.brand).fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(saving)
    }

    private var matches: [HopExitItem] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return exits.filter {
            "\($0.label) \($0.countryName ?? "") \($0.city ?? "") \($0.country ?? "") \($0.providerLabel)".lowercased().contains(q)
        }
        .sorted { $0.label < $1.label }
    }

    private func load() async {
        do {
            if let loader {
                exits = try await loader()
            } else {
                exits = try await model.hopExits()
            }
        } catch {
            failed = L("未能取得出口：\(error.localizedDescription)")
        }
        loading = false
    }

    private func pick(_ id: String) {
        saving = true
        Task {
            var ok = false
            if let saver {
                ok = await saver(id)
            } else {
                ok = await model.setHopExit(id)
            }
            if ok { dismiss() }
            saving = false
        }
    }
}
