import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The two buttons over the map: the state at the leading edge, which
/// grows in place into a card, and the line in use at the trailing one.
struct MapChips: View {
    @Binding var sheet: PanelSheet?
    var margins: EdgeInsets
    @Binding var open: Bool
    /// The size of the row and of the line button.
    @State private var row = CGSize.zero
    @State private var line = CGSize.zero

    /// Closed at first, unless a screenshot run asks (`-statusCard YES`).
    static var openAtStart: Bool { UserDefaults.standard.bool(forKey: "statusCard") }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            StatusCard(open: open, room: row.width == 0 ? .infinity : row.width - line.width - 8, height: max(line.height, 44)) { toggleStatus($open) }
                // From 0, so that the button never makes the row wider.
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            if !open {
                // Its room first; the state shortens itself to fit.
                LineChip { sheet = .lines }
                    .fixedSize()
                    .readSize($line)
                    .transition(.opacity)
            }
        }
        .readSize($row)
        .padding(margins)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private func toggleStatus(_ open: Binding<Bool>) {
    tapFeedback()
    withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) { open.wrappedValue.toggle() }
}

private extension View {
    func readSize(_ size: Binding<CGSize>) -> some View {
        background(GeometryReader { g in
            Color.clear
                .onAppear { size.wrappedValue = g.size }
                .onChange(of: g.size) { size.wrappedValue = $0 }
        })
    }
}

/// How wide [text] is in the state button.
private func chipTextWidth(_ text: String) -> CGFloat {
    #if os(macOS)
    let size = NSFont.preferredFont(forTextStyle: .subheadline).pointSize
    let font = NSFont.systemFont(ofSize: size, weight: .semibold)
    #else
    let size = UIFont.preferredFont(forTextStyle: .subheadline).pointSize
    let font = UIFont.systemFont(ofSize: size, weight: .semibold)
    #endif
    return ceil((text as NSString).size(withAttributes: [.font: font]).width)
}

extension View {
    /// While the state card is open, a tap on this (the map) closes it.
    func closesStatusCard(_ open: Binding<Bool>) -> some View {
        overlay {
            if open.wrappedValue {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { toggleStatus(open) }
                    .accessibilityHidden(true)
            }
        }
    }
}

/// One stop on the way of this device's traffic, as the Dart side has it.
struct PathStop: Equatable, Identifiable {
    /// How traffic goes on to the next stop: inside the VPN's encryption,
    /// on through Multi Hop, or as it is.
    enum Leg: String { case sealed, hop, plain }

    /// `device`, `network`, `host`, `exit` or `web`.
    var kind: String
    var title: String
    var ip, country, place, note: String?
    var leg: Leg?
    var id: String { kind }

    init?(_ v: Any?) {
        guard let d = v as? [String: Any], let kind = d["kind"] as? String else { return nil }
        self.kind = kind
        title = d["title"] as? String ?? ""
        ip = d["ip"] as? String
        country = d["country"] as? String
        place = d["place"] as? String
        note = d["note"] as? String
        leg = (d["leg"] as? String).flatMap(Leg.init(rawValue:))
    }
}

/// What the open card shows; asked for every second while it is open.
struct ConnectionInfo: Equatable {
    var path: [PathStop] = []
    var up, down: Int?
    var loading = true

    init() {}

    init(_ v: Any?) {
        let d = v as? [String: Any] ?? [:]
        path = (d["path"] as? [Any] ?? []).compactMap { PathStop($0) }
        up = (d["up"] as? NSNumber)?.intValue
        down = (d["down"] as? NSNumber)?.intValue
        loading = d["loading"] as? Bool ?? false
    }
}

/// Where traffic is seen from: the device's country while off, the host's
/// once connected. Open, also a line through every stop of the traffic, as
/// Tor Browser shows its circuit, and the speed.
struct StatusCard: View {
    @EnvironmentObject var model: AppModel
    let open: Bool
    /// The width the closed button may take, and its height: the line
    /// button's, so that the two match.
    let room: CGFloat
    let height: CGFloat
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
                    } else if let short = [text, place ?? phase.title].first(where: { chipTextWidth($0) + 74 <= room }) {
                        // Beside the line button in a narrow space: just
                        // the place, or only the symbol.
                        Text(short).lineLimit(1).fixedSize()
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, open ? 18 : 14)
                .padding(.top, open ? 16 : 0)
                .padding(.bottom, open ? 8 : 0)
                .frame(minHeight: open ? 0 : height)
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
        .clipShape(RoundedRectangle(cornerRadius: open ? 28 : height / 2, style: .continuous))
        .glassBackground(RoundedRectangle(cornerRadius: open ? 28 : height / 2, style: .continuous))
        .task(id: open) {
            while open, !Task.isCancelled {
                let new = await model.connectionInfo()
                // Stops come and go as the VPN does.
                withAnimation(info.path.isEmpty ? nil : .easeOut(duration: 0.25)) { info = new }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(info.path) { stop in
                StopRow(stop: stop, toFlag: flag(after: stop), loading: info.loading).transition(.opacity)
            }
            Divider().padding(.vertical, 10)
            HStack {
                speed("arrow.down", L("下載"), info.down)
                speed("arrow.up", L("上載"), info.up)
            }
        }
    }

    /// Whether the line from [stop] ends at a flag, which sits a little lower
    /// in its row than the plain symbols do.
    private func flag(after stop: PathStop) -> Bool {
        guard let i = info.path.firstIndex(where: { $0.id == stop.id }), i + 1 < info.path.count else { return false }
        return info.path[i + 1].kind != "web"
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

/// One stop, with the line down to the next one.
private struct StopRow: View {
    let stop: PathStop
    let toFlag: Bool
    let loading: Bool

    private static let rail: CGFloat = 28
    private var small: Bool { stop.kind == "device" || stop.kind == "web" }
    /// A host that nothing goes through now stands apart from the path.
    private var aside: Bool { stop.kind == "host" && stop.leg == nil }
    private var colour: Color {
        switch stop.leg {
        case .sealed: return .green
        case .hop: return Color(red: 0.49, green: 0.42, blue: 0.95)
        default: return .secondary
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 2) {
                icon
                    .frame(width: Self.rail, height: 21)
                    .padding(.top, small ? 0 : 7)
                    .opacity(aside ? 0.55 : 1)
                if let leg = stop.leg {
                    LegLine(colour: colour, dashed: leg == .plain)
                        .frame(width: Self.rail)
                        .frame(maxHeight: .infinity)
                        // Down to the next stop's symbol: one line all the way.
                        .padding(.bottom, toFlag ? -5 : 2)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                if small {
                    HStack {
                        Text(stop.title).font(.subheadline)
                        Spacer(minLength: 8)
                        if let ip = stop.ip {
                            Text(ip).font(.footnote.monospacedDigit()).lineLimit(1).textSelection(.enabled)
                        }
                    }
                    .frame(minHeight: 21)
                } else {
                    HStack {
                        Text(stop.title).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        if let place = stop.place { Text(place).lineLimit(1).foregroundStyle(aside ? .secondary : .primary) }
                    }
                    .font(.caption)
                    if let ip = stop.ip {
                        Text(ip)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                            .foregroundStyle(aside ? .secondary : .primary)
                            .textSelection(.enabled)
                    } else {
                        Text(loading ? L("查詢中…") : L("查不到")).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if let note = stop.note, stop.leg != nil {
                    Text(note)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(colour)
                        .padding(.vertical, 6)
                } else if stop.leg != nil {
                    Color.clear.frame(height: 18)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, aside ? 14 : 0)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var icon: some View {
        switch stop.kind {
        case "device":
            #if os(macOS)
            Image(systemName: "laptopcomputer")
            #else
            Image(systemName: UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone")
            #endif
        case "web": Image(systemName: "globe")
        default: FlagView(code: stop.country)
        }
    }
}

/// The line from one stop to the next, with a light running down it: whole
/// inside the VPN, dashed where traffic goes as it is.
private struct LegLine: View {
    let colour: Color
    let dashed: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { tl in
            Canvas { ctx, size in
                let x = size.width / 2
                var line = Path()
                line.move(to: CGPoint(x: x, y: 1.5))
                line.addLine(to: CGPoint(x: x, y: max(1.5, size.height - 1.5)))
                ctx.stroke(
                    line, with: .color(colour.opacity(dashed ? 0.6 : 1)),
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: dashed ? [0.5, 5] : [])
                )
                if still { return }
                // The same pace on every leg, so that it reads as one stream.
                let v = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5
                let y = size.height * v, fade = sin(Double.pi * v)
                ctx.fill(Path(ellipseIn: CGRect(x: x - 5, y: y - 5, width: 10, height: 10)), with: .color(colour.opacity(0.28 * fade)))
                let dot = Path(ellipseIn: CGRect(x: x - 2.6, y: y - 2.6, width: 5.2, height: 5.2))
                ctx.fill(dot, with: .color(colour.opacity(fade)))
                ctx.fill(dot, with: .color(.white.opacity(0.5 * fade)))
            }
        }
        .accessibilityHidden(true)
    }
}
