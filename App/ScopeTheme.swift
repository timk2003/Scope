import AppKit
import SwiftUI

enum ScopeTheme {
    static let height: CGFloat = 40
    static let radius: CGFloat = 8
    static let cardRadius: CGFloat = 12

    static let canvas = adaptive(light: 0xffffff, dark: 0x0b0b0c)
    static let rail = adaptive(light: 0xf8f8f9, dark: 0x111113)
    static let surface = adaptive(light: 0xffffff, dark: 0x111113)
    static let muted = adaptive(light: 0xf0f0f2, dark: 0x1d1d20)
    static let stroke = adaptive(light: 0xe7e7e9, dark: 0x2d2d30)
    static let ink = adaptive(light: 0x18181a, dark: 0xf1f1f2)
    static let accent = adaptive(light: 0x2454a6, dark: 0x9ab8f5)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

struct ScopeControlStyle: ButtonStyle {
    var primary = false
    var height = ScopeTheme.height

    func makeBody(configuration: Configuration) -> some View {
        Control(label: configuration.label, pressed: configuration.isPressed, primary: primary, height: height)
    }

    private struct Control<Label: View>: View {
        let label: Label
        let pressed: Bool
        let primary: Bool
        let height: CGFloat
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: ScopeTheme.radius)
            label
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(primary ? ScopeTheme.surface : ScopeTheme.ink)
                .padding(.horizontal, 15)
                .frame(height: height)
                .background(primary ? ScopeTheme.ink.opacity(pressed ? 0.79 : (hovered ? 0.9 : 1))
                            : (pressed || hovered ? ScopeTheme.muted : ScopeTheme.surface), in: shape)
                .overlay { shape.strokeBorder(primary ? .clear : ScopeTheme.stroke).allowsHitTesting(false) }
                .contentShape(shape)
                .opacity(enabled ? 1 : 0.45)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
                .onHover { hovered = $0 && enabled }
        }
    }
}

struct ScopeHoverStyle: ButtonStyle {
    var card = false

    func makeBody(configuration: Configuration) -> some View {
        Hover(label: configuration.label, pressed: configuration.isPressed, card: card)
    }

    private struct Hover<Label: View>: View {
        let label: Label
        let pressed: Bool
        let card: Bool
        @State private var hovered = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: ScopeTheme.cardRadius)
            label
                .background(pressed || hovered ? ScopeTheme.muted : (card ? ScopeTheme.surface : .clear), in: shape)
                .overlay { if card { shape.strokeBorder(ScopeTheme.stroke).allowsHitTesting(false) } }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}

extension View {
    func scopeCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: ScopeTheme.cardRadius)
        return background(ScopeTheme.surface, in: shape)
            .overlay { shape.strokeBorder(ScopeTheme.stroke).allowsHitTesting(false) }
    }

    func scopeField(focused: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: ScopeTheme.radius)
        return frame(height: ScopeTheme.height)
            .background(ScopeTheme.surface, in: shape)
            .overlay { shape.strokeBorder(focused ? ScopeTheme.accent : ScopeTheme.stroke).allowsHitTesting(false) }
    }
}
