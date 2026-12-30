import SwiftUI

/// Colours, fonts and sizes shared by every widget.
///
/// The palette defaults to the dotfiles' colors.toml. A file at
/// ~/.config/macbar/colors.toml with the same `token = "#rrggbb"` lines
/// overrides any of them at startup.
enum Theme {
    static let bg0 = color("bg0", "#0c0c0c")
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

    static let pillHeight: CGFloat = 26
    /// Set to a family name ("Iosevka Nerd Font") to leave the system font.
    static let fontFamily: String? = nil

    static func font(_ size: CGFloat = 13, _ weight: Font.Weight = .medium) -> Font {
        if let fontFamily {
            return .custom(fontFamily, fixedSize: size).weight(weight)
        }
        return .system(size: size, weight: weight)
    }

    /// The text of the Rex agents: the terminal's font.
    static func agentFont(_ size: CGFloat = 13, _ weight: Font.Weight = .medium) -> Font {
        .custom("OpenMono Nerd Condensed", fixedSize: size).weight(weight)
    }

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

extension View {
    /// The height and margins of a group of widgets. It has no background:
    /// text and symbols sit straight on the wallpaper.
    func pill() -> some View {
        // Clear of the system's microphone dot in the corner.
        padding(.horizontal, 6)
            .frame(height: Theme.pillHeight)
            // Keeps light text readable on a bright wallpaper.
            .shadow(color: .black.opacity(0.55), radius: 2, y: 0.5)
    }
}

/// The thin line between groups inside a pill.
struct PillDivider: View {
    var body: some View {
        Capsule().fill(.white.opacity(0.14)).frame(width: 1, height: 12)
    }
}
