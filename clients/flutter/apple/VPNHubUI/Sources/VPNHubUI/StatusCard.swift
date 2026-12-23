import SwiftUI

/// The two buttons over the map: the state at the leading edge, which
/// grows in place into a card, and the line in use at the trailing one.
struct MapChips: View {
    @Binding var sheet: PanelSheet?
    var margins: EdgeInsets
    /// Closed, unless a screenshot run asks (`-statusCard YES`).
    @State private var open = UserDefaults.standard.bool(forKey: "statusCard")

    var body: some View {
        ZStack(alignment: .top) {
            if open {
                // A tap anywhere else closes it.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { toggle() }
                    .accessibilityHidden(true)
            }
            HStack(alignment: .top, spacing: 8) {
                StatusCard(open: open, toggle: toggle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !open {
                    // Its room first; the state shortens itself to fit.
                    LineChip { sheet = .lines }
                        .layoutPriority(1)
                        .transition(.opacity)
                }
            }
            .padding(margins)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func toggle() {
        tapFeedback()
        withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) { open.toggle() }
    }
}

/// An address and where it is.
struct AddressInfo: Equatable {
    var ip, country, place: String?

    init?(_ v: Any?) {
        guard let d = v as? [String: Any] else { return nil }
        ip = d["ip"] as? String
        country = d["country"] as? String
        place = d["place"] as? String
    }
}

/// What the open card shows; asked for every second while it is open.
struct ConnectionInfo: Equatable {
    var host, exit, own: AddressInfo?
    var lan: String?
    var up, down: Int?
    var loading = true

    init() {}

    init(_ v: Any?) {
        let d = v as? [String: Any] ?? [:]
        host = AddressInfo(d["host"])
        exit = AddressInfo(d["exit"])
        own = AddressInfo(d["own"])
        lan = d["lan"] as? String
        up = (d["up"] as? NSNumber)?.intValue
        down = (d["down"] as? NSNumber)?.intValue
        loading = d["loading"] as? Bool ?? false
    }
}

/// Where traffic is seen from: the device's country while off, the host's
/// once connected. Open, also the addresses and the speed.
struct StatusCard: View {
    @EnvironmentObject var model: AppModel
    let open: Bool
    let toggle: () -> Void
    @State private var info = ConnectionInfo()

    var body: some View {
        let s = model.state
        let phase = s.phase
        let place = phase == .on ? s.active?.place : s.mePlace
        let text = place.map { phase == .on ? L("經\($0)連線") : L("你在\($0)") } ?? phase.title
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 7) {
                    Image(systemName: phase.symbol).foregroundStyle(phase.tone)
                    if open {
                        Text(text).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 8)
                    } else {
                        // Beside the line button in a narrow space: just
                        // the place, or only the symbol.
                        ViewThatFits(in: .horizontal) {
                            Text(text).lineLimit(1)
                            Text(place ?? phase.title).lineLimit(1)
                            Color.clear.frame(width: 0, height: 0)
                        }
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, open ? 18 : 14)
                .padding(.top, open ? 16 : 9)
                .padding(.bottom, open ? 8 : 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text)
            .accessibilityHint(open ? L("收起") : L("顯示連接資料"))
            if open {
                details
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: open ? 300 : nil, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: open ? 28 : 20, style: .continuous))
        .glassBackground(RoundedRectangle(cornerRadius: open ? 28 : 20, style: .continuous))
        .task(id: open) {
            while open, !Task.isCancelled {
                info = await model.connectionInfo()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            line(L("主機 IP"), info.host)
            line(L("出口 IP"), info.exit, none: model.state.phase == .on ? nil : L("未連接"))
            line(L("本機網絡 IP"), info.own)
            if let lan = info.lan {
                row(L("內網 IP"), lan, nil) {
                    Image(systemName: "house").foregroundStyle(.secondary).frame(width: 28)
                }
            }
            Divider()
            HStack {
                speed("arrow.down", L("下載"), info.down)
                speed("arrow.up", L("上載"), info.up)
            }
        }
    }

    private func line(_ title: String, _ a: AddressInfo?, none: String? = nil) -> some View {
        row(title, a?.ip, a?.place ?? a?.country, none: none ?? (info.loading ? L("查詢中…") : L("查不到"))) {
            FlagView(code: a?.country)
        }
    }

    private func row(_ title: String, _ ip: String?, _ place: String?, none: String = "", @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 12) {
            icon()
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(title).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    if let place { Text(place).lineLimit(1) }
                }
                .font(.caption)
                if let ip {
                    Text(ip)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .textSelection(.enabled)
                } else {
                    Text(none).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func speed(_ symbol: String, _ title: String, _ n: Int?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.footnote.weight(.bold)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(n.map { bytesText($0) + "/s" } ?? "—").font(.subheadline.weight(.semibold).monospacedDigit())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
