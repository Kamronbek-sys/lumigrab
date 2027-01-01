import AppKit
import SwiftUI

/// The app's own look: a white, quiet window in which only the pictures, the needlework and one deep madder red speak.
enum Theme {
    static let background = dynamic(light: 0xFFFFFF, dark: 0x17161A)
    static let side = dynamic(light: 0xF3F3F5, dark: 0x1F1E23)
    static let panel = dynamic(light: 0xF8F8FA, dark: 0x1D1C21)
    /// What lies on top: rows with a frame, fields, small windows.
    static let card = dynamic(light: 0xFFFFFF, dark: 0x2A2930)
    /// Quiet buttons and tracks.
    static let raised = dynamic(light: 0xEBEBEE, dark: 0x34323A)
    static let line = dynamic(light: 0xE0DFE4, dark: 0x3A3840)
    static let ink = dynamic(light: 0x1B1820, dark: 0xF4F2F6)
    static let dim = dynamic(light: 0x5F5A66, dark: 0xAEA8B6)
    /// Words and signs in the main colour…
    static let accent = dynamic(light: 0xB80F4C, dark: 0xFF7BA3)
    /// …and surfaces with white text on them.
    static let brand = dynamic(light: 0xB80F4C, dark: 0xD31A59)
    static let indigo = dynamic(light: 0x24308F, dark: 0x5B69DE)
    static let teal = dynamic(light: 0x0A756E, dark: 0x14857C)
    static let gold = Color(hex: 0xF7B51D)
    static let good = dynamic(light: 0x0A6F4B, dark: 0x4FD3A0)
    static let bad = dynamic(light: 0xB3261E, dark: 0xFF8A80)
    static let warn = dynamic(light: 0x8A4B00, dark: 0xFFC45C)
    static let warnBack = dynamic(light: 0xFFF1D6, dark: 0x3A2F1C)

    static func dynamic(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(Color(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light))
        })
    }
}

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    /// A soft panel on the window's background.
    func card(padding: CGFloat = 16, radius: CGFloat = 18) -> some View {
        self.padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.5))
    }
}

/// The one button a screen is about.
struct PrimaryButtonStyle: ButtonStyle {
    var wide = false
    var height: CGFloat = 40
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.8))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 16)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: height)
            .background(isEnabled ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.gray.opacity(0.6)), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .brightness(configuration.isPressed ? -0.08 : 0)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// Everything else that can be pressed: quiet, or a circle when it holds only an icon.
struct SoftButtonStyle: ButtonStyle {
    var circle = false
    /// The one to press next, among other quiet ones.
    var lit = false
    var wide = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: circle ? 14 : 8, style: .continuous)
        configuration.label
            .font(.callout.weight(.medium))
            .foregroundStyle(lit ? AnyShapeStyle(.white) : isEnabled ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(.tertiary))
            .lineLimit(1)
            .padding(.horizontal, circle ? 0 : 11)
            .frame(width: circle ? 28 : nil, height: 28)
            .frame(maxWidth: wide ? .infinity : nil)
            .background(lit ? Theme.brand : Theme.raised, in: shape)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(shape)
    }
}

/// A word that can be pressed.
struct LinkButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(isEnabled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary))
            .lineLimit(1)
            .padding(.vertical, 4)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Two or three choices of which one is always on, all equally wide.
struct Segments<Value: Hashable>: View {
    @Binding var selection: Value
    let choices: [(value: Value, name: String)]
    let label: String
    var wide = true

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.value) { c in
                let on = c.value == selection
                Button { selection = c.value } label: {
                    Text(c.name).font(.callout.weight(on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: wide ? .infinity : nil, minHeight: 26)
                        .background { if on { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.card).shadow(color: .black.opacity(0.14), radius: 1.5, y: 0.5) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// A setting in a panel: its name on the left, the control on the right.
struct SettingRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control

    init(_ title: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            control.labelsHidden()
        }
    }
}

/// A short message with an icon: a hint, or something to look at before downloading.
struct Note: View {
    let icon: String
    let color: Color
    let text: String

    init(_ icon: String, _ color: Color, _ text: String) {
        self.icon = icon
        self.color = color
        self.text = text
    }

    static func warning(_ text: String) -> Note { Note("exclamationmark.triangle.fill", Theme.warn, text) }

    var body: some View {
        Label {
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: icon).foregroundStyle(color)
        }
        .font(.callout)
    }
}
