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

    static let pillHeight: CGFloat = 26
    static let pillRadius: CGFloat = 8
    /// Set to a family name ("Iosevka Nerd Font") to leave the system font.
    static let fontFamily: String? = nil

    static func font(_ size: CGFloat = 12, _ weight: Font.Weight = .medium) -> Font {
        if let fontFamily {
            return .custom(fontFamily, fixedSize: size).weight(weight)
        }
        return .system(size: size, weight: weight)
    }

    /// Liquid Glass pills: the wallpaper shows through them. false brings
    /// back the solid grey ones.
    static let glass = true

    /// How much white the bright glass (front app, clock) carries.
    static let brightGlass = 0.22

    /// Symbols inside a pill.
    static let symbol = Font.system(size: 12, weight: .semibold)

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
/// `bright` is the lighter glass of the front app and the clock.
struct Pill: ViewModifier {
    var bright = false
    var padding: CGFloat = 8
    @State private var hovering = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.pillRadius, style: .continuous)
        content
            .padding(.horizontal, padding)
            .frame(height: Theme.pillHeight)
            .modifier(PillBackground(bright: bright, hovering: hovering))
            .brightness(hovering ? 0.05 : 0)
            .contentShape(shape)
            .pointerHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Liquid Glass or a solid fill, by Theme.glass. Bright glass is the same
/// clear glass over a thin white wash, so the wallpaper still shows through.
private struct PillBackground: ViewModifier {
    var bright: Bool
    var hovering: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.pillRadius, style: .continuous)
        if !Theme.glass {
            content
                .background(shape.fill(bright ? Theme.gray : Theme.bg4))
                .overlay(shape.strokeBorder(.white.opacity(hovering ? 0.25 : 0.08), lineWidth: 0.5))
        } else if bright {
            content.background(shape.fill(.white.opacity(Theme.brightGlass))).glassEffect(.clear, in: shape)
        } else {
            content.glassEffect(.clear, in: shape)
        }
    }
}

extension View {
    func pill(bright: Bool = false, padding: CGFloat = 8) -> some View {
        modifier(Pill(bright: bright, padding: padding))
    }
}
