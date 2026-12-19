import CoreGraphics
import Foundation

/// Web Mercator on a unit-wide map (x 0…1 west to east, y 0 at 80°N),
/// cut at the latitudes the outline covers. Same as lib/geo.dart.
enum Mercator {
    static let north = 80.0, south = -60.0
    private static func raw(_ lat: Double) -> Double {
        let r = min(max(lat, -85), 85) * .pi / 180
        return log(tan(.pi / 4 + r / 2))
    }
    private static let top = raw(north), bottom = raw(south)

    /// Height of the unit-wide map.
    static let aspect = (top - bottom) / (2 * .pi)

    /// A place in map units.
    static func point(lon: Double, lat: Double) -> CGPoint {
        CGPoint(x: (lon + 180) / 360, y: (top - raw(lat)) / (top - bottom) * aspect)
    }

    static func point(_ c: Coord) -> CGPoint { point(lon: c.lon, lat: c.lat) }
}

/// Country outlines from assets/map/world.bin (Natural Earth, built by
/// tool/build_map.py), as paths in map units.
final class WorldOutline {
    struct Country {
        let code: String
        let path: CGPath
        let bounds: CGRect
    }

    let countries: [Country]

    init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count >= 6, b[0] == 0x56, b[1] == 0x48, b[2] == 0x4D, b[3] == 0x31 else { return nil } // "VHM1"
        var o = 4
        func u16() -> Int {
            defer { o += 2 }
            return o + 1 < b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : 0
        }
        func i16() -> Double { Double(Int16(bitPattern: UInt16(u16()))) / 100 }
        var out: [Country] = []
        let n = u16()
        for _ in 0 ..< n {
            guard o + 2 <= b.count else { break }
            let code = String(bytes: b[o ..< o + 2], encoding: .ascii) ?? "??"
            o += 2
            let path = CGMutablePath()
            for _ in 0 ..< u16() {
                let pts = u16()
                for k in 0 ..< pts {
                    let lon = i16(), lat = i16()
                    let p = Mercator.point(lon: lon, lat: lat)
                    k == 0 ? path.move(to: p) : path.addLine(to: p)
                }
                path.closeSubpath()
            }
            out.append(Country(code: code, path: path, bounds: path.boundingBoxOfPath))
        }
        countries = out
    }

    /// The country a point (map units) is in.
    func country(at p: CGPoint) -> String? {
        countries.first { $0.bounds.contains(p) && $0.path.contains(p, using: .evenOdd) }?.code
    }
}
