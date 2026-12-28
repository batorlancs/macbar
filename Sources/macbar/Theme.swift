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
    static let pink = color("pink", "#b59db6")
    static let brightRed = color("bright_red", "#e46876")

    static let pillHeight: CGFloat = 26
    static let pillRadius: CGFloat = 8
    /// Set to a family name ("Iosevka Nerd Font") to leave the system font.
    static let fontFamily: String? = nil

    static func font(_ size: CGFloat = 13, _ weight: Font.Weight = .medium) -> Font {
        if let fontFamily {
            return .custom(fontFamily, fixedSize: size).weight(weight)
        }
        return .system(size: size, weight: weight)
    }

    /// What the two groups of the bar sit in.
    enum Container {
        /// Nothing: text and symbols straight on the wallpaper.
        case none
        /// Liquid Glass pills: the wallpaper shows through them.
        case glass
        /// Solid grey pills.
        case solid
    }

    static let container = Container.none

    /// Symbols inside a pill.
    static let symbol = Font.system(size: 13, weight: .semibold)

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

/// What a group of widgets sits in, by Theme.container: nothing, Liquid
/// Glass or a solid fill. A container brightens under the pointer.
struct Pill: ViewModifier {
    var padding: CGFloat = 8
    @State private var hovering = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.pillRadius, style: .continuous)
        switch Theme.container {
        case .none:
            content
                // Clear of the system's microphone dot in the corner.
                .padding(.horizontal, 6)
                .frame(height: Theme.pillHeight)
                // Keeps light text readable on a bright wallpaper.
                .shadow(color: .black.opacity(0.55), radius: 2, y: 0.5)
        case .glass:
            framed(content).glassEffect(.clear, in: shape).modifier(hover)
        case .solid:
            framed(content)
                .background(shape.fill(Theme.bg4))
                .overlay(shape.strokeBorder(.white.opacity(hovering ? 0.25 : 0.08), lineWidth: 0.5))
                .modifier(hover)
        }
    }

    private func framed(_ content: Content) -> some View {
        content.padding(.horizontal, padding).frame(height: Theme.pillHeight)
    }

    private var hover: some ViewModifier { Hover(hovering: $hovering) }

    private struct Hover: ViewModifier {
        @Binding var hovering: Bool

        func body(content: Content) -> some View {
            content
                .brightness(hovering ? 0.05 : 0)
                .pointerHover { hovering = $0 }
                .animation(.easeOut(duration: 0.15), value: hovering)
        }
    }
}

extension View {
    func pill(padding: CGFloat = 8) -> some View {
        modifier(Pill(padding: padding))
    }
}

/// The thin line between groups inside a pill.
struct PillDivider: View {
    var body: some View {
        Capsule().fill(.white.opacity(0.14)).frame(width: 1, height: 12)
    }
}
