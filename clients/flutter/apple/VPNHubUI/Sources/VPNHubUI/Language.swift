import Foundation

// The languages of the app. The texts in the code are the Traditional
// Chinese ones, in L("…"); the others are in i18n/strings.json (at the top
// of the repository), which i18n/i18n.py turns into Strings.swift.

enum Lang: String, CaseIterable, Identifiable {
    case zhHant = "zh-Hant", zhHans = "zh-Hans", yue, en
    var id: String { rawValue }

    var label: String {
        switch self {
        case .zhHant: return "\u{7E41}\u{9AD4}\u{4E2D}\u{6587}"
        case .zhHans: return "\u{7B80}\u{4F53}\u{4E2D}\u{6587}"
        case .yue: return "\u{5EE3}\u{6771}\u{8A71}"
        case .en: return "English"
        }
    }

    var locale: Locale {
        switch self {
        case .zhHant: return Locale(identifier: "zh-Hant-TW")
        case .zhHans: return Locale(identifier: "zh-Hans-CN")
        case .yue: return Locale(identifier: "zh-Hant-HK")
        case .en: return Locale(identifier: "en")
        }
    }

    /// The best for the system's languages (as lib/i18n.dart).
    static var system: Lang {
        for l in Locale.preferredLanguages {
            let s = l.lowercased()
            if s.hasPrefix("yue") { return s.contains("hans") ? .zhHans : .yue }
            if s.hasPrefix("zh") {
                if s.contains("hans") { return .zhHans }
                return s.contains("hant") || s.hasSuffix("-hk") || s.hasSuffix("-tw") || s.hasSuffix("-mo") ? .zhHant : .zhHans
            }
            if s.hasPrefix("en") { return .en }
        }
        return .en
    }

    /// In use. The app logic says which (AppModel), as it writes texts too.
    static var current = Lang.system
}

var appLocale: Locale { Lang.current.locale }

/// A text with values in it: "\(n) 部在線" is the key "{} 部在線" and [n].
public struct TextKey: ExpressibleByStringInterpolation {
    var key: String
    var args: [String] = []

    public init(stringLiteral value: String) { key = value }

    public init(stringInterpolation i: StringInterpolation) {
        key = i.key
        args = i.args
    }

    public struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var args: [String] = []

        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ s: String) { key += s }
        public mutating func appendInterpolation<T>(_ v: T) {
            key += "{}"
            args.append("\(v)")
        }
    }
}

/// [t] in the language in use.
public func L(_ t: TextKey) -> String {
    let text = Lang.current == .zhHant ? t.key : strings[t.key]?[Lang.current] ?? t.key
    return t.args.isEmpty ? text : fill(text, t.args)
}

/// A text the app logic or the router names in Traditional Chinese.
func L(any text: String) -> String { L(TextKey(stringLiteral: text)) }

private func fill(_ text: String, _ args: [String]) -> String {
    var out = "", next = 0
    var rest = Substring(text)
    while let a = rest.firstIndex(of: "{") {
        out += rest[..<a]
        guard let b = rest[a...].firstIndex(of: "}") else { return out + rest[a...] }
        let digits = rest[rest.index(after: a)..<b]
        if digits.isEmpty || Int(digits) != nil {
            let i = Int(digits) ?? next
            if digits.isEmpty { next += 1 }
            if i < args.count { out += args[i] }
        } else {
            out += rest[a...b]
        }
        rest = rest[rest.index(after: b)...]
    }
    return out + rest
}

private let strings: [String: [Lang: String]] = {
    var out: [String: [Lang: String]] = [:]
    for line in stringTable.split(separator: "\n") {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map { $0.replacingOccurrences(of: "\\n", with: "\n") }
        if f.count == 4 { out[f[0]] = [.zhHans: f[1], .yue: f[2], .en: f[3]] }
    }
    return out
}()
