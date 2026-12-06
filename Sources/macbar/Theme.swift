import SwiftUI

/// Colours, fonts and the pill shape shared by every widget.
///
/// The palette defaults to the dotfiles' colors.toml. A file at
/// ~/.config/macbar/colors.toml with the same `token = "#rrggbb"` lines
/// overrides any of them at startup.
enum Theme {
    static let bg0 = color("bg0", "#0c0c0c")
    static let bg4 = color("bg4", "#444444")
    static let faint = color("faint", "#625e5a")
    static let muted = color("muted", "#7a7a7a")
    static let gray = color("gray", "#818181")
    static let subtext = color("subtext", "#a6a69c")
    static let text = color("text", "#d5d8d5")
    static let red = color("red", "#e97069")
    static let orange = color("orange", "#d29d79")
    static let yellow = color("yellow", "#dec387")
    static let green = color("green", "#96ae7e")
    static let aqua = color("aqua", "#96b7b3")
    static let blue = color("blue", "#90b5c6")
    static let violet = color("violet", "#929fbf")
    static let brightRed = color("bright_red", "#e46876")

    static let pillHeight: CGFloat = 22
    static let pillRadius: CGFloat = 7
    /// Set to a family name ("Iosevka Nerd Font") to leave the system font.
    static let fontFamily: String? = nil

    static func font(_ size: CGFloat = 11.5, _ weight: Font.Weight = .medium) -> Font {
        if let fontFamily {
            return .custom(fontFamily, fixedSize: size).weight(weight)
        }
        return .system(size: size, weight: weight)
    }

    /// Liquid Glass pills: the wallpaper shows through them. false brings
    /// back the solid grey ones.
    static let glass = true

    /// Symbols inside a pill.
    static let symbol = Font.system(size: 11, weight: .semibold)

    static let spring = Animation.spring(duration: 0.35, bounce: 0.2)

    private static let overrides: [String: String] = {
        let path = NSHomeDirectory() + "/.config/macbar/colors.toml"
        guard let file = try? String(contentsOfFile: path, encoding: .utf8) else { return [:] }
        var tokens: [String: String] = [:]
        for line in file.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let value = parts[1].split(separator: "\"")
            guard let hex = value.first(where: { $0.hasPrefix("#") }) else { continue }
            tokens[parts[0].trimmingCharacters(in: .whitespaces)] = String(hex)
        }
        return tokens
    }()

    private static func color(_ token: String, _ fallback: String) -> Color {
        Color(hex: overrides[token] ?? fallback)
    }
}

extension Color {
    init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }
}

/// The rounded background every widget sits in. Brightens under the pointer.
struct Pill: ViewModifier {
    var fill: Color = Theme.bg4
    var padding: CGFloat = 7
    @State private var hovering = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.pillRadius, style: .continuous)
        content
            .padding(.horizontal, padding)
            .frame(height: Theme.pillHeight)
            .modifier(PillBackground(fill: fill, hovering: hovering))
        .brightness(hovering ? 0.05 : 0)
        .contentShape(shape)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Liquid Glass or a solid fill, by Theme.glass. Coloured pills (front app,
/// time) keep their own colour under the glass: a glass tint would darken it.
private struct PillBackground: ViewModifier {
    var fill: Color
    var hovering: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.pillRadius, style: .continuous)
        if !Theme.glass {
            content
                .background(shape.fill(fill))
                .overlay(shape.strokeBorder(.white.opacity(hovering ? 0.25 : 0.08), lineWidth: 0.5))
        } else if fill == Theme.bg4 {
            content.glassEffect(.clear, in: shape)
        } else {
            content.background(shape.fill(fill)).glassEffect(.clear, in: shape)
        }
    }
}

extension View {
    func pill(fill: Color = Theme.bg4, padding: CGFloat = 7) -> some View {
        modifier(Pill(fill: fill, padding: padding))
    }
}
