import SwiftUI

// How the home network looks: devices, router and internet in the order the
// traffic goes, and the devices around the router.

/// The parts of the home network. Pressing one chooses what is below.
enum MapSpot: Int {
    case devices, router, internet
}

func kindSymbol(_ kind: String) -> String {
    [
        "phone": "iphone",
        "tablet": "ipad",
        "computer": "laptopcomputer",
        "nas": "externaldrive.connected.to.line.below",
        "tv": "tv",
        "console": "gamecontroller",
        "iot": "lightbulb",
        "printer": "printer",
        "net": "wifi.router",
    ][kind] ?? "questionmark"
}

private extension View {
    /// A round pane of Liquid Glass, tinted when picked.
    @ViewBuilder
    func glassCircle(tint: Color? = nil) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(), in: Circle())
        } else if let tint {
            background(tint, in: Circle())
        } else {
            background(.regularMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.secondary.opacity(0.25)))
        }
    }
}

struct RouterMap: View {
    @Binding var picked: MapSpot
    /// What stands under each name.
    let devices: String
    let router: String
    let internet: String
    let online: Bool
    /// The router's VPN is not working.
    var trouble = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            node(.devices, "laptopcomputer.and.iphone", L("裝置"), devices)
            node(.router, "wifi.router", L("路由器"), router, size: 88, bad: trouble)
            node(.internet, "globe", L("互聯網"), internet, bad: !online)
        }
        .background(alignment: .top) { FlowLine(online: online).frame(height: 92) }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func node(_ s: MapSpot, _ symbol: String, _ title: String, _ detail: String, size: CGFloat = 66, bad: Bool = false) -> some View {
        let on = picked == s
        return Button {
            tapFeedback()
            withAnimation(.easeInOut(duration: 0.25)) { picked = s }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.38))
                    .foregroundStyle(on ? Color.white : Color.accentColor)
                    .frame(width: size, height: size)
                    .glassCircle(tint: on ? .brand : nil)
                    .frame(height: 92)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(bad ? Color.red : Color.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// The line between the three, with lights running along it a few times
/// when it appears; then it rests.
private struct FlowLine: View {
    let online: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var began = Date()
    @State private var resting = false
    private static let round = 2.6, total = 2.6 * 4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still || resting)) { tl in
            Canvas { ctx, size in
                draw(ctx, size, still || resting ? nil : tl.date.timeIntervalSince(began))
            }
        }
        .accessibilityHidden(true)
        .task {
            began = Date()
            try? await Task.sleep(nanoseconds: UInt64(Self.total * 1_000_000_000))
            resting = true
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double?) {
        let y = size.height / 2, side = size.width / 6, mid = size.width / 2
        // From the edge of one circle to the edge of the next.
        let legs = [(side + 35, mid - 46, true), (mid + 46, size.width - side - 35, online)]
        for (from, to, on) in legs where to > from {
            var line = Path()
            line.move(to: CGPoint(x: from, y: y))
            line.addLine(to: CGPoint(x: to, y: y))
            ctx.stroke(
                line, with: .color(on ? Color.accentColor.opacity(0.45) : .red),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: on ? [] : [5, 6])
            )
            guard on, let t, t < Self.total else { continue }
            let end = min(1, (Self.total - t) / 0.5)
            for i in 0..<3 {
                let at = (t / Self.round + (Double(i) + 0.5) / 3).truncatingRemainder(dividingBy: 1)
                let fade = min(1, min(at, 1 - at) * 8) * end
                let x = from + (to - from) * at
                ctx.fill(Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6)), with: .color(Color.accentColor.opacity(fade)))
            }
        }
    }
}

/// The devices around the router: a full line is a cable, a dashed one
/// Wi-Fi. Up to eight; the caller lists the others.
struct DeviceOrbit: View {
    let devices: [LanDevice]
    let onTap: (LanDevice) -> Void

    private static let most = 8

    /// Those around the router and the others: online ones first, by what
    /// they used today.
    static func split(_ all: [LanDevice]) -> ([LanDevice], [LanDevice]) {
        let l = all.sorted {
            if $0.online != $1.online { return $0.online }
            return $0.today[1] != $1.today[1] ? $0.today[1] > $1.today[1] : $0.mac < $1.mac
        }
        let on = l.filter(\.online).count
        let n = min(l.count, on > most ? most : max(on, min(6, l.count)))
        // A place that does not change with the traffic.
        return (l.prefix(n).sorted { $0.mac < $1.mac }, Array(l.dropFirst(n)))
    }

    var body: some View {
        let shown = Self.split(devices).0
        GeometryReader { box in
            let size = box.size
            let centre = CGPoint(x: size.width / 2, y: size.height * 0.47)
            ZStack {
                Canvas { ctx, _ in
                    for (i, d) in shown.enumerated() {
                        spoke(ctx, centre, place(i, shown.count, size, centre), wifi: d.onWifi, online: d.online)
                    }
                }
                .accessibilityHidden(true)
                Image(systemName: "wifi.router")
                    .font(.system(size: 30))
                    .foregroundStyle(.white)
                    .frame(width: 78, height: 78)
                    .glassCircle(tint: .brand)
                    .position(centre)
                    .accessibilityHidden(true)
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, d in
                    let p = place(i, shown.count, size, centre)
                    Button { onTap(d) } label: { face(d) }
                        .buttonStyle(.plain)
                        // The circle, not the name under it, on the spoke's end.
                        .position(x: p.x, y: p.y + 10)
                }
            }
        }
        .frame(height: 340)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity)
    }

    private func place(_ i: Int, _ n: Int, _ size: CGSize, _ c: CGPoint) -> CGPoint {
        let a = -Double.pi / 2 + 0.35 + Double(i) * 2 * Double.pi / Double(n)
        return CGPoint(x: c.x + min(size.width * 0.37, 190) * cos(a), y: c.y + size.height * 0.365 * sin(a))
    }

    private func face(_ d: LanDevice) -> some View {
        VStack(spacing: 3) {
            Image(systemName: kindSymbol(d.kind))
                .font(.system(size: 21))
                .foregroundStyle(d.blocked ? Color.red : (d.online ? Color.accentColor : Color.secondary))
                .frame(width: 52, height: 52)
                .glassCircle()
            Text(d.label)
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(d.online ? Color.primary : Color.secondary)
                .frame(maxWidth: 96)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

private func spoke(_ ctx: GraphicsContext, _ from: CGPoint, _ to: CGPoint, wifi: Bool, online: Bool) {
    var p = Path()
    p.move(to: from)
    p.addLine(to: to)
    ctx.stroke(
        p, with: .color(Color.accentColor.opacity(online ? 0.5 : 0.2)),
        style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: wifi ? [5, 6] : [])
    )
}

/// What the lines of [DeviceOrbit] mean.
struct OrbitLegend: View {
    var body: some View {
        HStack(spacing: 24) {
            item(L("有線"), wifi: false)
            item("Wi-Fi", wifi: true)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
    }

    private func item(_ text: String, wifi: Bool) -> some View {
        HStack(spacing: 8) {
            Canvas { ctx, size in
                spoke(ctx, CGPoint(x: 1, y: size.height / 2), CGPoint(x: size.width - 1, y: size.height / 2), wifi: wifi, online: true)
            }
            .frame(width: 30, height: 10)
            Text(text)
        }
    }
}
