import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

extension Color {
    /// A colour for light and dark mode.
    static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        #if os(iOS)
        return Color(UIColor { t in
            let c = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #else
        return Color(NSColor(name: nil) { a in
            let c = a.bestMatch(from: [.darkAqua, .vibrantDark]) != nil ? dark : light
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #endif
    }

    /// The app's navy: buttons, selection, the servers on the map.
    static let brand = Color.dynamic(light: (0.106, 0.176, 0.357), dark: (0.290, 0.420, 0.840))
}

extension View {
    /// A Liquid Glass button on iOS 26 / macOS 26, a bordered one before.
    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
    }

    #if os(macOS)
    /// A menu that looks like a Liquid Glass button: macOS draws menus as
    /// pop-up buttons, which ignore button styles.
    @ViewBuilder
    func glassMenu() -> some View {
        if #available(macOS 26.0, *) {
            menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .contentShape(Capsule())
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            menuStyle(.button).buttonStyle(.bordered)
        }
    }
    #endif

    /// Capsule-shaped buttons (macOS 14+ and iOS).
    @ViewBuilder
    func capsuleButtons() -> some View {
        #if os(iOS)
        buttonBorderShape(.capsule)
        #else
        if #available(macOS 14.0, *) {
            buttonBorderShape(.capsule)
        } else {
            self
        }
        #endif
    }

    /// Liquid Glass behind this view on iOS 26 / macOS 26; a blurred
    /// material before.
    @ViewBuilder
    func glassBackground<S: Shape>(_ shape: S) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}

/// Date from the milliseconds the Dart side sends.
/// The app is in Traditional Chinese whatever the system language.
let appLocale = Locale(identifier: "zh-Hant-HK")

func date(ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

func hhmm(_ d: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f.string(from: d)
}

/// The haptic for a change of state (iPhone).
func feel(_ from: Phase, _ to: Phase) {
    #if os(iOS)
    if to == .on, from == .connecting {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    } else if to == .error {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    } else if to == .off, from == .stopping {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    #endif
}

func tapFeedback() {
    #if os(iOS)
    UISelectionFeedbackGenerator().selectionChanged()
    #endif
}

/// A toolbar button with both a title and a symbol, as Apple asks for
/// iPhone Duo: its vertical bar shows the symbol, the overflow menu the
/// title. [busy] disables it (the button stays put; the page shows the
/// progress), so it does not jump between the side and a top bar.
struct BarButton: View {
    let title: LocalizedStringKey
    let symbol: String
    var busy = false
    let action: () -> Void

    init(_ title: LocalizedStringKey, symbol: String, busy: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.busy = busy
        self.action = action
    }

    var body: some View {
        #if os(iOS)
        Button(title, systemImage: symbol, action: action).disabled(busy)
        #else
        Button(title, action: action).disabled(busy)
        #endif
    }
}

extension View {
    /// A spinner over the page while it waits for the server.
    func busyOverlay(_ busy: Bool) -> some View {
        overlay {
            if busy {
                ProgressView()
                    .controlSize(.large)
                    .padding(22)
                    .glassBackground(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }
}
