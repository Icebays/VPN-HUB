import SwiftUI

/// A server on the map.
struct MapPin: Identifiable, Equatable {
    let id: String
    let at: Coord
    let label: String
}

/// What the map shows: the servers to pick from, the line being drawn to
/// one, or the area of the one in use.
enum MapPhase: Equatable {
    case idle, connecting, on
}

/// Centre in map units and points per map unit.
struct MapCamera: Equatable {
    var c: CGPoint
    var s: CGFloat
}

/// A flat, offline world map in the style of Apple Maps (plain land,
/// thin borders, light and dark). Before connecting it shows the servers
/// and where this device roughly is; tap a server to pick it. On connect
/// a line flies from the device to the server and the map closes in on
/// the server's area. It can be dragged and pinched a little; double-tap
/// to go back.
struct FlatMapView: View {
    let world: WorldOutline?
    var pins: [MapPin]
    var selected: String?
    var me: Coord?
    var phase: MapPhase
    /// Multi Hop: where traffic goes on to from the server. While
    /// connected a second line runs from the server to it.
    var exit: MapPin? = nil
    /// Edges covered by the header and the sheet: the map frames what
    /// matters in the rest and keeps labels out from under them.
    var insets = EdgeInsets()
    var onPinTap: (String) -> Void = { _ in }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Move {
        let from: MapCamera
        let to: MapCamera
        let start: Date
    }

    @State private var cam: MapCamera?
    @State private var move: Move?
    /// When the line started to fly; distantPast: drawn in full.
    @State private var arcStart: Date?
    @State private var lastPhase: MapPhase?
    /// The user moved the map: keep it until the state changes.
    @State private var held = false
    @State private var dragStart: CGPoint?
    @State private var zoomStart: CGFloat?
    @State private var size: CGSize = .zero
    @State private var tick = 0

    /// The inputs of the latest render. An onChange action can run with
    /// the view as it was before the change, so aiming reads these.
    private final class Latest {
        var pins: [MapPin] = []
        var selected: String?
        var me: Coord?
        var phase: MapPhase = .idle
        var exit: MapPin?
        var insets = EdgeInsets()
    }

    @State private var latest = Latest()

    private func keep() {
        latest.pins = pins
        latest.selected = selected
        latest.me = me
        latest.phase = phase
        latest.exit = exit
        latest.insets = insets
    }

    private static let moveTime = 1.1, flowTime = 2.8
    /// The line flies longer when it goes on to an exit.
    private var arcTime: Double { exit == nil ? 1.3 : 2.0 }
    /// Small dots drift along the lines while connected.
    private var flowing: Bool { phase == .on && !reduceMotion }

    var body: some View {
        let _ = keep()
        GeometryReader { geo in
            let now = Date()
            let running = animating(now)
            // Only the dots moving: 30 frames a second is plenty.
            TimelineView(.animation(minimumInterval: running ? nil : 1.0 / 30, paused: !(running || flowing))) { tl in
                // Paused, the timeline keeps the date of its last frame,
                // which can be from before the last move (e.g. when the
                // window was in the background): draw now instead.
                Canvas { ctx, sz in draw(ctx, sz, at: running || flowing ? max(tl.date, now) : now) }
            }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture(count: 2).onEnded { _ in
                    held = false
                    aim()
                }
                .exclusively(before: SpatialTapGesture().onEnded { v in tap(v.location) })
            )
            .simultaneousGesture(drag)
            .simultaneousGesture(zoom)
            .onAppear {
                size = geo.size
                lastPhase = phase
                arcStart = phase == .idle ? nil : .distantPast
                aim(now: true)
            }
            .onChange(of: geo.size) { s in
                size = s
                aim(now: cam == nil)
            }
        }
        .onChange(of: phase) { p in
            held = false
            if p == .idle {
                arcStart = nil
            } else if lastPhase == .idle || lastPhase == nil {
                arcStart = Date()
                later(arcTime)
            }
            lastPhase = p
            aim()
        }
        .onChange(of: selected) { _ in aim() }
        .onChange(of: me) { _ in aim() }
        .onChange(of: exit) { _ in aim() }
        .onChange(of: pins) { _ in aim() }
        .onChange(of: insets) { _ in aim() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("世界地圖"))
    }

    // MARK: Camera

    private func animating(_ now: Date) -> Bool {
        _ = tick
        if let m = move, now.timeIntervalSince(m.start) < Self.moveTime { return true }
        if let a = arcStart, now.timeIntervalSince(a) < arcTime { return true }
        return false
    }

    /// Re-renders after [seconds] so the timeline can stop.
    private func later(_ seconds: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.05) { tick += 1 }
    }

    private func camera(at date: Date) -> MapCamera? {
        guard let m = move else { return cam }
        let t = min(1, date.timeIntervalSince(m.start) / Self.moveTime)
        if t >= 1 { return m.to }
        let k = ease(t)
        // Zoom on a log scale so it reads as one smooth move.
        let s = exp(log(m.from.s) + (log(m.to.s) - log(m.from.s)) * k)
        return MapCamera(c: CGPoint(x: m.from.c.x + (m.to.c.x - m.from.c.x) * k, y: m.from.c.y + (m.to.c.y - m.from.c.y) * k), s: s)
    }

    private func ease(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }

    private var target: MapPin? { pins.first { $0.id == selected } }

    /// The copy of [p] (the map repeats east and west) nearest to [ref].
    private func near(_ p: CGPoint, _ ref: CGFloat) -> CGPoint { CGPoint(x: p.x + (ref - p.x).rounded(), y: p.y) }

    private func visible(_ size: CGSize) -> CGRect {
        let r = CGRect(x: insets.leading, y: insets.top, width: size.width - insets.leading - insets.trailing, height: size.height - insets.top - insets.bottom)
        return r.width < 40 || r.height < 40 ? CGRect(origin: .zero, size: size) : r
    }

    /// From a whole map's height down to about 25 degrees across: no
    /// closer, the outline is too coarse for that.
    private func clampScale(_ size: CGSize, _ s: CGFloat) -> CGFloat {
        let lo = max(size.width * 0.8, size.height / Mercator.aspect)
        let hi = max(lo, size.width / (25.0 / 360))
        return min(max(s, lo), hi)
    }

    private func bounds(_ pts: [CGPoint]) -> CGRect {
        var r = CGRect(origin: pts[0], size: .zero)
        for p in pts { r = r.union(CGRect(origin: p, size: .zero)) }
        return r
    }

    /// How wide (map units) a view must be to show [pts].
    private func span(_ size: CGSize, _ pts: [CGPoint]) -> CGFloat {
        guard !pts.isEmpty else { return 1 }
        let v = visible(size), r = bounds(pts)
        return max(r.width, r.height / (v.height / v.width))
    }

    private func fit(_ size: CGSize, _ pts: [CGPoint], minSpan: CGFloat = 40.0 / 360) -> MapCamera {
        let v = visible(size)
        var centre = CGPoint(x: 0.8, y: Mercator.aspect * 0.4)
        var s = clampScale(size, 0)
        if !pts.isEmpty {
            s = clampScale(size, v.width * 0.72 / max(minSpan, span(size, pts)))
            let r = bounds(pts)
            centre = CGPoint(x: r.midX, y: r.midY)
        }
        // Put that centre in the middle of the uncovered part.
        return MapCamera(c: CGPoint(x: centre.x - (v.midX - size.width / 2) / s, y: centre.y - (v.midY - size.height / 2) / s), s: s)
    }

    private func goal(_ size: CGSize) -> MapCamera {
        let t = target
        let refCoord = (phase == .idle ? me ?? t?.at : t?.at ?? me) ?? pins.first?.at ?? Coord(lon: 110, lat: 25)
        let ref = Mercator.point(refCoord).x
        func at(_ c: Coord) -> CGPoint { near(Mercator.point(c), ref) }
        var pair: [CGPoint] = []
        if let t { pair.append(at(t.at)) }
        if let me { pair.append(at(me)) }
        switch phase {
        case .on where t != nil && exit != nil:
            // Server and exit, with the device when it is near.
            var pts = [at(t!.at), at(exit!.at)]
            if let me, span(size, pts + [at(me)]) < 1.15 * span(size, pts) + 20.0 / 360 { pts.append(at(me)) }
            return fit(size, pts, minSpan: 30.0 / 360)
        case .connecting where t != nil && exit != nil:
            return fit(size, pair + [at(exit!.at)])
        case .on where t != nil:
            // The server's area; with the device too when it is near.
            if let me, let t, hypot(at(me).x - at(t.at).x, at(me).y - at(t.at).y) < 50.0 / 360 {
                return fit(size, pair, minSpan: 30.0 / 360)
            }
            return fit(size, [at(t!.at)], minSpan: 30.0 / 360)
        case .connecting where t != nil:
            return fit(size, pair)
        default:
            // The device first; then the server it would use and the
            // others, nearest first, as long as they fit.
            let widest = visible(size).width * 0.72 / clampScale(size, 0)
            let base = me.map(at) ?? t.map { at($0.at) }
            var pts = base.map { [$0] } ?? []
            let centre = base ?? CGPoint(x: ref, y: Mercator.aspect * 0.4)
            var rest = pins.filter { $0.id != selected }.map { at($0.at) }
                .sorted { hypot($0.x - centre.x, $0.y - centre.y) < hypot($1.x - centre.x, $1.y - centre.y) }
            if me != nil, let t { rest.insert(at(t.at), at: 0) }
            for o in rest where span(size, pts + [o]) <= widest {
                pts.append(o)
            }
            return fit(size, pts, minSpan: 50.0 / 360)
        }
    }

    /// Keeps the uncovered part of the view between the top and bottom of
    /// the map (east and west it repeats). Only that part: under the card
    /// the map may end, so places in the far south or north can still sit
    /// above it.
    private func keepInside(_ c: MapCamera, _ size: CGSize) -> MapCamera {
        let v = visible(size)
        let lo = (size.height / 2 - v.minY) / c.s, hi = Mercator.aspect - (v.maxY - size.height / 2) / c.s
        let y = lo > hi ? Mercator.aspect / 2 - (v.midY - size.height / 2) / c.s : min(max(c.c.y, lo), hi)
        return MapCamera(c: CGPoint(x: c.c.x, y: y), s: c.s)
    }

    private func aim(now: Bool = false) {
        var v = self
        v.pins = latest.pins
        v.selected = latest.selected
        v.me = latest.me
        v.phase = latest.phase
        v.exit = latest.exit
        v.insets = latest.insets
        v.aimNow(now)
    }

    private func aimNow(_ now: Bool) {
        guard size.width > 0, !held else { return }
        var g = keepInside(goal(size), size)
        let current = camera(at: Date())
        guard let current, !now else {
            cam = g
            move = nil
            return
        }
        // The short way round.
        g.c = near(g.c, current.c.x)
        move = Move(from: current, to: g, start: Date())
        cam = g
        later(Self.moveTime)
    }

    private func screen(_ p: CGPoint, _ cam: MapCamera, _ size: CGSize) -> CGPoint {
        let q = near(p, cam.c.x)
        return CGPoint(x: (q.x - cam.c.x) * cam.s + size.width / 2, y: (q.y - cam.c.y) * cam.s + size.height / 2)
    }

    // MARK: Gestures

    private var drag: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { v in
                guard let c = camera(at: Date()) else { return }
                if dragStart == nil {
                    move = nil
                    dragStart = c.c
                }
                held = true
                let start = dragStart!
                cam = keepInside(MapCamera(c: CGPoint(x: start.x - v.translation.width / c.s, y: start.y - v.translation.height / c.s), s: c.s), size)
            }
            .onEnded { _ in dragStart = nil }
    }

    private var zoom: some Gesture {
        MagnificationGesture()
            .onChanged { m in
                guard let c = camera(at: Date()) else { return }
                if zoomStart == nil {
                    move = nil
                    zoomStart = c.s
                }
                held = true
                cam = keepInside(MapCamera(c: c.c, s: clampScale(size, zoomStart! * m)), size)
            }
            .onEnded { _ in zoomStart = nil }
    }

    private func tap(_ at: CGPoint) {
        guard let c = camera(at: Date()) else { return }
        var best: (String, CGFloat)?
        for p in pins {
            let o = screen(Mercator.point(p.at), c, size)
            let d = hypot(o.x - at.x, o.y - at.y)
            if d < 28, d < (best?.1 ?? .infinity) { best = (p.id, d) }
        }
        if let best { onPinTap(best.0) }
    }

    // MARK: Drawing

    private struct Palette {
        let water, land, border, tint, accent, me, label, labelText: Color
    }

    private var palette: Palette {
        scheme == .dark
            ? Palette(
                water: Color(red: 0.086, green: 0.129, blue: 0.180),
                land: Color(red: 0.165, green: 0.176, blue: 0.196),
                border: Color(red: 0.263, green: 0.282, blue: 0.314),
                tint: Color(red: 0.13, green: 0.32, blue: 0.24),
                accent: Color(red: 0.64, green: 0.72, blue: 0.94),
                me: Color(red: 1, green: 0.42, blue: 0.42),
                label: Color(white: 0.11, opacity: 0.92),
                labelText: Color(white: 0.95)
            )
            : Palette(
                water: Color(red: 0.690, green: 0.827, blue: 0.929),
                land: Color(red: 0.961, green: 0.953, blue: 0.937),
                border: Color(red: 0.820, green: 0.800, blue: 0.760),
                tint: Color(red: 0.80, green: 0.92, blue: 0.84),
                accent: Color(red: 0.106, green: 0.176, blue: 0.357),
                me: Color(red: 0.84, green: 0.25, blue: 0.28),
                label: Color(white: 1, opacity: 0.94),
                labelText: Color(white: 0.08)
            )
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, at date: Date) {
        let col = palette
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(col.water))
        guard let world else { return }
        // No camera yet (e.g. the size was unknown when the view appeared,
        // as in a menu bar window built before it opens): aim from here.
        let cam = camera(at: date) ?? keepInside(goal(size), size)
        let on = phase == .on
        // Tint the server's country, unless it is also yours (or the map
        // has it inside a bigger one, e.g. Hong Kong in China).
        let mine = me.flatMap { world.country(at: Mercator.point($0)) }
        let targetCountry = on ? target.flatMap { world.country(at: Mercator.point($0.at)) }.flatMap { $0 == mine ? nil : $0 } : nil

        // Land: one colour, hairline borders the same width at any zoom.
        var land = ctx
        land.translateBy(x: size.width / 2, y: size.height / 2)
        land.scaleBy(x: cam.s, y: cam.s)
        land.translateBy(x: -cam.c.x, y: -cam.c.y)
        let view = CGRect(x: cam.c.x - size.width / 2 / cam.s, y: cam.c.y - size.height / 2 / cam.s, width: size.width / cam.s, height: size.height / cam.s)
        let line = 0.8 / cam.s
        for k in Int(floor(view.minX)) ... Int(floor(view.maxX)) {
            var g = land
            g.translateBy(x: CGFloat(k), y: 0)
            let local = view.offsetBy(dx: -CGFloat(k), dy: 0)
            for country in world.countries where country.bounds.intersects(local) {
                let p = Path(country.path)
                g.fill(p, with: .color(country.code == targetCountry ? col.tint : col.land))
                g.stroke(p, with: .color(col.border), lineWidth: line)
            }
        }

        let pinPoints = pins.map { ($0, screen(Mercator.point($0.at), cam, size)) }
        let tgt = pinPoints.first { $0.0.id == selected }
        var mePoint = me.map { screen(Mercator.point($0), cam, size) }
        // In the same city as the server there would be no line to see: the
        // device moves a little aside as it connects.
        var aside = false
        if let m = mePoint, let b = tgt?.1, phase != .idle, let start = arcStart {
            let dx = m.x - b.x, dy = m.y - b.y, far = hypot(dx, dy), apart: CGFloat = 72
            if far < apart {
                let way = far < 2 ? CGPoint(x: -0.9, y: 0.436) : CGPoint(x: dx / far, y: dy / far)
                let part = min(1, max(0, date.timeIntervalSince(start) / arcTime * 2))
                let r = far + (apart - far) * CGFloat(1 - pow(1 - part, 3))
                mePoint = CGPoint(x: b.x + way.x * r, y: b.y + way.y * r)
                aside = true
            }
        }

        // The exit, on the copy of the map nearest to the server so the
        // line between them is the short one.
        var exitPoint: CGPoint?
        if let ex = exit, let tg = target, phase != .idle {
            let tw = near(Mercator.point(tg.at), cam.c.x)
            let ew = near(Mercator.point(ex.at), tw.x)
            exitPoint = CGPoint(x: (ew.x - cam.c.x) * cam.s + size.width / 2, y: (ew.y - cam.c.y) * cam.s + size.height / 2)
        }
        let exitColour = Color(red: 0.49, green: 0.42, blue: 0.95)

        // The lines from the device to the server and on to the exit,
        // drawn as they fly; once connected, small dots drift along them.
        var lines: [(CGPoint, CGPoint, Color)] = []
        if let a = mePoint, let b = tgt?.1 { lines.append((a, b, on ? Color.green : col.accent)) }
        if let b = tgt?.1, let e = exitPoint { lines.append((b, e, on ? exitColour : col.accent)) }
        if phase != .idle, let start = arcStart {
            let t = min(1, max(0, date.timeIntervalSince(start) / arcTime))
            let flow = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.flowTime) / Self.flowTime
            for (i, (a, b, colour)) in lines.enumerated() {
                // With an exit, the first line takes the first half.
                let part = lines.count == 1 ? t : min(1, max(0, t * Double(lines.count) - Double(i)))
                guard part > 0 else { continue }
                let k = ease(part)
                let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                let d = CGPoint(x: b.x - a.x, y: b.y - a.y)
                let len = max(hypot(d.x, d.y), 1)
                var n = CGPoint(x: -d.y / len * len * 0.28, y: d.x / len * len * 0.28)
                if n.y > 0 { n = CGPoint(x: -n.x, y: -n.y) }
                let ctl = CGPoint(x: mid.x + n.x, y: mid.y + n.y)
                func bez(_ u: CGFloat) -> CGPoint {
                    let v = 1 - u
                    return CGPoint(x: v * v * a.x + 2 * v * u * ctl.x + u * u * b.x, y: v * v * a.y + 2 * v * u * ctl.y + u * u * b.y)
                }
                var path = Path()
                path.move(to: a)
                let steps = 48
                for s in 1 ... steps { path.addLine(to: bez(CGFloat(k) * CGFloat(s) / CGFloat(steps))) }
                ctx.stroke(path, with: .color(colour), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                if part < 1 {
                    let tip = bez(CGFloat(k))
                    ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 7, y: tip.y - 7, width: 14, height: 14)), with: .color(colour.opacity(0.25)))
                    ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7)), with: .color(colour))
                } else if on, len > 24 {
                    // Three dots, fading in and out at the ends. Evenly
                    // spaced in the curve's parameter: close enough to
                    // even along a gentle bend.
                    for j in 0 ..< 3 {
                        let u = (flow + Double(i) * 0.17 + Double(j) / 3).truncatingRemainder(dividingBy: 1)
                        let p = bez(CGFloat(u))
                        let fade = sin(Double.pi * u)
                        let still = reduceMotion ? 1.0 : fade
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4.6, y: p.y - 4.6, width: 9.2, height: 9.2)), with: .color(colour.opacity(0.22 * still)))
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.3, y: p.y - 2.3, width: 4.6, height: 4.6)), with: .color(Color.white.opacity(0.55 * still)))
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.6, y: p.y - 1.6, width: 3.2, height: 3.2)), with: .color(colour.opacity(still)))
                    }
                }
            }
        }

        // The exit: a rounded square, so it reads as a different kind of place.
        let exitShown = exitPoint != nil && (lines.count == 1 || arcStart.map { date.timeIntervalSince($0) >= arcTime / 2 } ?? false)
        if let e = exitPoint, exitShown {
            let c = on ? exitColour : col.accent
            let h: CGFloat = on ? 16 : 12
            ctx.fill(Path(ellipseIn: CGRect(x: e.x - h, y: e.y - h, width: h * 2, height: h * 2)), with: .color(c.opacity(0.18)))
            ctx.fill(Path(roundedRect: CGRect(x: e.x - 8.5, y: e.y - 8.5, width: 17, height: 17), cornerRadius: 5), with: .color(scheme == .dark ? .black : .white))
            ctx.fill(Path(roundedRect: CGRect(x: e.x - 6.5, y: e.y - 6.5, width: 13, height: 13), cornerRadius: 3.5), with: .color(c))
        }

        // The device: a ring, red while unprotected.
        if let m = mePoint {
            let c = on ? Color.secondary : col.me
            ctx.fill(Path(ellipseIn: CGRect(x: m.x - 10, y: m.y - 10, width: 20, height: 20)), with: .color(c.opacity(0.18)))
            ctx.stroke(Path(ellipseIn: CGRect(x: m.x - 6, y: m.y - 6, width: 12, height: 12)), with: .color(c), lineWidth: 2.5)
        }

        // Servers: dots; the one in use larger, green once connected.
        for (p, o) in pinPoints {
            let isTarget = p.id == selected
            let c = isTarget && on ? Color.green : col.accent
            if isTarget {
                let h: CGFloat = on ? 18 : 13
                ctx.fill(Path(ellipseIn: CGRect(x: o.x - h, y: o.y - h, width: h * 2, height: h * 2)), with: .color(c.opacity(on ? 0.22 : 0.16)))
            }
            let r: CGFloat = isTarget ? 7.5 : 5.5, r2: CGFloat = isTarget ? 5.5 : 4
            ctx.fill(Path(ellipseIn: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2)), with: .color(scheme == .dark ? .black : .white))
            ctx.fill(Path(ellipseIn: CGRect(x: o.x - r2, y: o.y - r2, width: r2 * 2, height: r2 * 2)), with: .color(c))
        }

        // Labels last; the server in use first, then the device, then the
        // others where there is room.
        var taken = pinPoints.map { CGRect(x: $0.1.x - 7, y: $0.1.y - 7, width: 14, height: 14) }
        if let m = mePoint { taken.append(CGRect(x: m.x - 9, y: m.y - 9, width: 18, height: 18)) }
        if let e = exitPoint, exitShown { taken.append(CGRect(x: e.x - 9, y: e.y - 9, width: 18, height: 18)) }
        let area = visible(size).insetBy(dx: 4, dy: 4)
        if let tgt { label(ctx, area, &taken, tgt.1, tgt.0.label, strong: true, force: true, col) }
        if let e = exitPoint, let ex = exit, exitShown { label(ctx, area, &taken, e, ex.label, strong: true, force: true, col) }
        if let m = mePoint, !on || aside { label(ctx, area, &taken, m, L("你的位置"), strong: false, force: tgt == nil, col) }
        if pinPoints.count <= 8 {
            for (p, o) in pinPoints where p.id != selected { label(ctx, area, &taken, o, p.label, strong: false, force: false, col) }
        }
    }

    private func label(_ ctx: GraphicsContext, _ area: CGRect, _ taken: inout [CGRect], _ at: CGPoint, _ text: String, strong: Bool, force: Bool, _ col: Palette) {
        let t = ctx.resolve(
            Text(text)
                .font(.caption.weight(strong ? .semibold : .medium))
                .foregroundColor(strong ? col.labelText : col.labelText.opacity(0.7))
        )
        let ts = t.measure(in: CGSize(width: 180, height: 40))
        let w = ts.width + 16, h = ts.height + 6
        let sides = [
            CGRect(x: at.x - w / 2, y: at.y + 12, width: w, height: h),
            CGRect(x: at.x - w / 2, y: at.y - 12 - h, width: w, height: h),
            CGRect(x: at.x + 14, y: at.y - h / 2, width: w, height: h),
            CGRect(x: at.x - 14 - w, y: at.y - h / 2, width: w, height: h),
        ]
        var box = sides.first { area.contains($0) && !taken.contains(where: $0.intersects) }
        if box == nil {
            // Forced labels move inside the view, but only for points on it.
            guard force, area.insetBy(dx: -4, dy: -4).contains(at) else { return }
            var r = sides[0]
            if r.minX < area.minX { r.origin.x = area.minX }
            if r.maxX > area.maxX { r.origin.x = area.maxX - w }
            if r.maxY > area.maxY { r.origin.y = at.y - 12 - h }
            box = r
        }
        guard let box else { return }
        taken.append(box)
        ctx.fill(Path(roundedRect: box, cornerRadius: 8), with: .color(col.label))
        ctx.draw(t, in: box.insetBy(dx: 8, dy: 3))
    }
}
