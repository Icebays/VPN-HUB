import SwiftUI
#if os(macOS)
import AppKit
#endif

/// The logo, drawn from BrandData.swift: striped letters and one blue dash
/// that runs into the H.
enum Brand {
    static let ink = Color.dynamic(light: (0.059, 0.141, 0.400), dark: (1, 1, 1))
    static let dash = Color.dynamic(light: (0.184, 0.384, 0.941), dark: (0.369, 0.553, 1))
    static let ground = Color.dynamic(light: (1, 1, 1), dark: (0, 0, 0))

    static let word = rows(BrandData.wordRows)
    static let wordDash = rows(BrandData.wordDash)[0]
    static let rest = rows(BrandData.wordRestRows)
    static let mark = rows(BrandData.markRows)

    /// Reads the rows of BrandData.swift; one path for each row.
    static func rows(_ data: String) -> [Path] {
        data.split(separator: "/").map { row in
            var path = Path()
            for piece in row.split(separator: ";") {
                let n = piece.split(separator: " ").compactMap { Double($0) }
                path.addLines(stride(from: 0, to: n.count - 1, by: 2).map { CGPoint(x: n[$0], y: n[$0 + 1]) })
                path.closeSubpath()
            }
            return path
        }
    }

    /// A stripe leaning like the letters, from x0 to x1 at its lower edge.
    static func slab(_ x0: CGFloat, _ x1: CGFloat, top: CGFloat, bottom: CGFloat) -> Path {
        let lean = (bottom - top) * 0.23
        var p = Path()
        p.addLines([CGPoint(x: x0 + lean, y: top), CGPoint(x: x1 + lean, y: top), CGPoint(x: x1, y: bottom), CGPoint(x: x0, y: bottom)])
        p.closeSubpath()
        return p
    }
}

/// The name as the logo writes it.
struct Wordmark: View {
    let height: CGFloat

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.height / BrandData.wordSize.height, y: size.height / BrandData.wordSize.height)
            for r in Brand.word { ctx.fill(r, with: .color(Brand.ink)) }
            ctx.fill(Brand.wordDash, with: .color(Brand.dash))
        }
        .frame(width: height * BrandData.wordSize.width / BrandData.wordSize.height, height: height)
        .accessibilityElement()
        .accessibilityLabel("VPN-HUB")
        .accessibilityAddTraits(.isImage)
    }
}

#if os(iOS)
/// The opening animation, the same as on Android (lib/ui/brand.dart).
///
/// It starts as the launch screen ends: the V stands alone. The dash leaves
/// it and writes the name, the V moving up to its place in it. Then the
/// dash shoots out of the screen and the screen goes with it: it comes
/// apart in stripes, the middle one first, and the app is behind. With
/// reduced motion the name stands still, then fades.
struct LaunchAnimation: View {
    /// A still picture of this second (screenshots).
    var still: Double?
    let done: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clock = Clock()
    @State private var faded = false

    /// The whole animation, in seconds, and when the screen starts to break.
    static let length = 1.8, breaks = 1.2

    var body: some View {
        if let still {
            canvas(still)
        } else if reduceMotion {
            ZStack {
                Brand.ground
                Wordmark(height: 52)
            }
            .ignoresSafeArea()
            .opacity(faded ? 0 : 1)
            .task {
                try? await Task.sleep(nanoseconds: 700_000_000)
                withAnimation(.easeOut(duration: 0.3)) { faded = true }
                try? await Task.sleep(nanoseconds: 300_000_000)
                done()
            }
        } else {
            TimelineView(.animation) { line in
                let t = clock.at(line.date)
                canvas(t)
                    .allowsHitTesting(t < Self.breaks)
                    .onChange(of: line.date) { _ in
                        if clock.t >= Self.length { done() }
                    }
            }
        }
    }

    /// Time that waits: the app starts up at the same time, and a slow
    /// frame must not skip a part of the animation.
    private final class Clock {
        private(set) var t = 0.0
        private var last: Date?

        func at(_ now: Date) -> Double {
            if let last { t += min(max(now.timeIntervalSince(last), 0), 1 / 30) }
            last = now
            return t
        }
    }

    private func canvas(_ t: Double) -> some View {
        Canvas { ctx, size in Self.draw(ctx, size, t) }
            .ignoresSafeArea()
            .accessibilityElement()
            .accessibilityLabel("VPN-HUB")
    }

    /// 0 … 1 between two moments.
    private static func at(_ t: Double, _ from: Double, _ to: Double) -> CGFloat {
        CGFloat(min(max((t - from) / (to - from), 0), 1))
    }

    private static func easeIn(_ v: CGFloat) -> CGFloat { v * v * v }
    private static func easeOut(_ v: CGFloat) -> CGFloat { 1 - easeIn(1 - v) }
    private static func easeInOut(_ v: CGFloat) -> CGFloat { v < 0.5 ? 4 * easeIn(v) : 1 - 4 * easeIn(1 - v) }

    private static func draw(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
        if t < breaks {
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Brand.ground))
            name(ctx, size, t)
            return
        }
        // An odd number of bands, the dash in the middle one.
        let n = 11
        let h = size.height / CGFloat(n), lean = h * 0.23
        for i in 0..<n {
            let wait = Double(abs(i - n / 2)) * 0.028
            let go = easeIn(at(t, breaks + wait, breaks + wait + 0.44))
            if go >= 1 { continue }
            let top = (CGFloat(i) * h).rounded(), bottom = (CGFloat(i + 1) * h).rounded()
            var band = ctx
            band.translateBy(x: go * (size.width + 140), y: 0)
            if go > 0 {
                band.fill(Brand.slab(-lean - 58, -lean - 12, top: top + h * 0.13, bottom: bottom - h * 0.13), with: .color(Brand.dash))
            }
            let thin = h * 0.13 * min(1, go * 6)
            band.clip(to: Brand.slab(-lean, size.width + 200, top: top + thin, bottom: bottom - thin))
            band.fill(Path(CGRect(x: -lean, y: top, width: size.width + 200 + lean * 2, height: bottom - top)), with: .color(Brand.ground))
            name(band, size, t)
        }
    }

    private static func name(_ context: GraphicsContext, _ size: CGSize, _ t: Double) {
        var ctx = context
        let word = BrandData.wordSize, from = BrandData.markDash
        // From the V in the middle, 88 points high (the launch screen), to
        // the whole name. The V is 80 wide where it is 100 high.
        let move = easeInOut(at(t, 0.12, 0.62))
        let k0 = 88 / word.height, k1 = min(size.width * 0.72, 440) / word.width
        let k = k0 + (k1 - k0) * move
        let x0 = (size.width - 80 * k0) / 2
        let x = x0 + ((size.width - word.width * k1) / 2 - x0) * move
        ctx.translateBy(x: x, y: (size.height - word.height * k) / 2)
        ctx.scaleBy(x: k, y: k)
        for r in Brand.mark { ctx.fill(r, with: .color(Brand.ink)) }
        // Every row follows the dash from the left, the middle one first.
        for (i, r) in Brand.rest.enumerated() {
            let wait = Double(abs(i - Brand.rest.count / 2)) * 0.035
            let front = from.x + (word.width - from.x + 30) * easeOut(at(t, 0.26 + wait, 0.74 + wait))
            if front <= from.x { continue }
            var row = ctx
            row.clip(to: Path(CGRect(x: -20, y: -10, width: front + 20, height: word.height + 20)))
            row.fill(r, with: .color(Brand.ink))
        }
        // The dash: out of the V, to its place, then out of the screen.
        let b = Brand.wordDash.boundingRect
        let lean = from.height * 0.23
        let right = (size.width - x) / k + 40
        let grown = (b.maxX - from.x) * easeOut(at(t, 0.16, 0.52))
        let end = from.x + grown + (right - b.maxX) * easeIn(at(t, breaks - 0.16, breaks + 0.02)) - lean
        let start = from.x + (b.minX - from.x) * easeInOut(at(t, 0.4, 0.8))
        if end > start + 4 {
            ctx.fill(Brand.slab(start, end, top: from.y, bottom: from.y + from.height), with: .color(Brand.dash))
        }
    }
}
#endif

#if os(macOS)
extension AppModel {
    /// The menu bar icon: the V alone when off, with its dash when on, half
    /// a dash while it connects, two bars when paused.
    public var statusImage: NSImage {
        let phase = state.phase
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.translateBy(x: 0.6, y: 2.5)
            cg.scaleBy(x: 0.13, y: 0.13)
            for r in Brand.rows(BrandData.markSmallRows) { cg.addPath(r.cgPath) }
            // Taller than in the logo: one stripe of the small V.
            switch phase {
            case .on, .routerPaused: cg.addPath(Brand.slab(63, 128, top: 42.6, bottom: 57.4).cgPath)
            case .connecting, .stopping: cg.addPath(Brand.slab(63, 92, top: 42.6, bottom: 57.4).cgPath)
            case .paused: for x in [84.0, 108.0] { cg.addPath(CGPath(rect: CGRect(x: x, y: 44, width: 14, height: 56), transform: nil)) }
            default: break
            }
            cg.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = statusText
        return image
    }
}
#endif
