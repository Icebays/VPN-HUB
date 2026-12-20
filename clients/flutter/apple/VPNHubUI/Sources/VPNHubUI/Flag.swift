import ImageIO
import SwiftUI

/// Simplified country flags drawn for small sizes (Flagpack, MIT), all in
/// one image of 32×24 cells at 3×. The Dart side hands over the image
/// (assets/map/flags.png) and its index (assets/map/flags.txt).
final class FlagAtlas {
    private let image: CGImage
    private let cell: CGSize
    private let cols: Int
    private let index: [String: Int]
    private var cut: [String: CGImage] = [:]

    init?(png: Data, index text: String) {
        let lines = text.split(separator: "\n")
        guard lines.count >= 2,
              let src = CGImageSourceCreateWithData(png as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { return nil }
        let head = lines[0].split(separator: " ").compactMap { Int($0) }
        guard head.count == 3, head[2] > 0 else { return nil }
        image = img
        cell = CGSize(width: head[0], height: head[1])
        cols = head[2]
        var m: [String: Int] = [:]
        for (i, c) in lines[1].split(separator: ",").enumerated() { m[String(c)] = i }
        index = m
    }

    /// [code]'s flag (ISO 3166, e.g. JP), or nil.
    func flag(_ code: String?) -> CGImage? {
        guard var c = code?.uppercased() else { return nil }
        if c == "UK" { c = "GB" }
        if let done = cut[c] { return done }
        guard let i = index[c] else { return nil }
        let r = CGRect(x: CGFloat(i % cols) * cell.width, y: CGFloat(i / cols) * cell.height, width: cell.width, height: cell.height)
        guard let one = image.cropping(to: r) else { return nil }
        cut[c] = one
        return one
    }
}

/// Corner radius as a share of the width; the Flutter app uses the same.
let flagRadius: CGFloat = 0.18

/// A country's flag with the system's continuous corners and a hairline
/// edge; a globe when there is no flag for it.
struct FlagView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    var code: String?
    var width: CGFloat = 28

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: width * flagRadius, style: .continuous)
        Group {
            if let cg = model.flags?.flag(code) {
                Image(decorative: cg, scale: 3)
                    .resizable()
                    .interpolation(.high)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.18 : 0.14), lineWidth: 0.5))
            } else {
                shape.fill(Color.secondary.opacity(0.15))
                    .overlay(Image(systemName: "globe").font(.system(size: width * 0.42)).foregroundStyle(.secondary))
            }
        }
        .frame(width: width, height: width * 0.75)
        .accessibilityHidden(true)
        .onAppear { model.loadFlags() }
    }
}
