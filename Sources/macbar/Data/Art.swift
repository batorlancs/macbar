import AppKit
import Observation
import SwiftUI

/// Session art: a picture of sixteen by sixteen pixels for a Rex session, by
/// its name, drawn before the name in the bar.
///
/// A file `<name>.art` in ~/.config/rex/art holds one: sixteen lines of
/// sixteen characters. A letter is a colour of the palette (`colours`), the
/// same letter as a capital is a darker shade of it, and anything else leaves
/// the pixel clear. A name that has no file gets its two letters in a colour
/// that the name picks, the same one every time.
///
/// pick shows the same files (its `Kit/Art.swift`): what a file may hold and
/// how the letters and the colour of a name are found is the same there.
@MainActor
@Observable
final class Art {
    static let shared = Art()
    static let folder = NSHomeDirectory() + "/.config/rex/art"
    static let side = 16

    /// What a letter of a file is.
    static let colours: [Character: Color] = [
        "k": Theme.bg0, "m": Theme.muted, "s": Theme.subtext, "w": Theme.text, "r": Theme.red, "o": Theme.orange,
        "y": Theme.yellow, "g": Theme.green, "a": Theme.aqua, "b": Theme.blue, "v": Theme.violet, "p": Theme.pink,
    ]
    /// The colours a name without art picks from, in pick's order: the same
    /// name has the same colour in both.
    private static let hues: [Character] = ["r", "o", "y", "g", "a", "b", "v", "p"]

    /// The art there is, by name in small letters: rows of characters.
    private var grids: [String: [[Character]]] = [:]
    @ObservationIgnored private var images: [String: NSImage] = [:]
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?

    private init() {
        // The watch sees a file that is put in the folder; the slow reading
        // one that is written in place, and a folder that was not there.
        every(10) { [weak self] in
            self?.watch()
            self?.load()
        }
    }

    private func watch() {
        guard watcher == nil else { return }
        let file = open(Self.folder, O_EVTONLY)
        guard file >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: file, eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let watcher = self.watcher else { return }
                if !watcher.data.isDisjoint(with: [.delete, .rename]) {
                    watcher.cancel()
                    self.watcher = nil
                    self.watch()
                }
                self.load()
            }
        }
        source.setCancelHandler { close(file) }
        source.resume()
        watcher = source
    }

    private func load() {
        var found: [String: [[Character]]] = [:]
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Self.folder)) ?? []
        for file in files where file.hasSuffix(".art") {
            guard let text = try? String(contentsOfFile: Self.folder + "/" + file, encoding: .utf8) else { continue }
            found[file.dropLast(4).lowercased()] = Self.grid(text)
        }
        guard found != grids else { return }
        images = [:]
        grids = found
    }

    /// The rows of a file: its first sixteen lines that are not empty, each
    /// cut or filled up to sixteen characters.
    private static func grid(_ text: String) -> [[Character]] {
        var rows = text.split(separator: "\n").map { Array($0) }.filter { !$0.allSatisfy(\.isWhitespace) }.prefix(side)
            .map { Array(($0 + Array(repeating: ".", count: side)).prefix(side)) }
        while rows.count < side { rows.append(Array(repeating: ".", count: side)) }
        return rows
    }

    /// Where a name's art is kept: `acq/feat-1-login` has the art of `acq`.
    private static func key(_ name: String) -> String {
        String(name.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").lowercased()
    }

    /// Whether a name has art of its own; one that has none gets letters.
    func has(_ name: String) -> Bool { grids[Self.key(name)] != nil }

    /// Two letters for a name: of its first two words, or its first two.
    private static func letters(_ name: String) -> String {
        let words = key(name).split { !($0.isLetter || $0.isNumber) }
        let two = words.count >= 2 ? String(words[0].prefix(1) + words[1].prefix(1)) : String(words.first?.prefix(2) ?? "")
        return two.uppercased()
    }

    private static func hueCode(_ name: String) -> Character {
        var hash: UInt32 = 2_166_136_261
        for byte in key(name).utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return hues[Int(hash % UInt32(hues.count))]
    }

    /// The colour of a name without art.
    static func hue(_ name: String) -> Color { colours[hueCode(name)] ?? Theme.text }

    private func rows(_ name: String) -> [[Character]] {
        if let grid = grids[Self.key(name)] { return grid }
        var rows = Array(repeating: Array(repeating: Character("."), count: Self.side), count: Self.side)
        let letters = Array(Self.letters(name))
        // Two letters of five columns with two between them, in the middle;
        // one letter alone in the middle.
        let left = letters.count > 1 ? 2 : 5
        for (index, letter) in letters.prefix(2).enumerated() {
            guard let face = Self.face[letter] else { continue }
            for (y, line) in face.enumerated() {
                for (x, bit) in line.enumerated() where bit == "#" { rows[4 + y][left + index * 7 + x] = Self.hueCode(name) }
            }
        }
        return rows
    }

    /// How dark a capital letter's shade of a colour is.
    private static let shade: CGFloat = 0.66

    /// The picture of a name: one point a pixel, to be drawn larger without
    /// smoothing.
    func image(_ name: String) -> NSImage {
        let key = has(name) ? Self.key(name) : "letters:" + Self.letters(name) + String(Self.hueCode(name))
        if let cached = images[key] { return cached }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(Self.side * Self.side * 4)
        for code in rows(name).joined() {
            guard let colour = code.lowercased().first.flatMap({ Self.colours[$0] }),
                let rgb = NSColor(colour).usingColorSpace(.sRGB)
            else {
                bytes += [0, 0, 0, 0]
                continue
            }
            let shade = code.isUppercase ? Self.shade : 1
            for part in [rgb.redComponent, rgb.greenComponent, rgb.blueComponent] {
                bytes.append(UInt8((part * shade * 255).rounded()))
            }
            bytes.append(255)
        }
        var image = NSImage(size: NSSize(width: Self.side, height: Self.side))
        if let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
            let picture = CGImage(
                width: Self.side, height: Self.side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Self.side * 4,
                space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        {
            image = NSImage(cgImage: picture, size: NSSize(width: Self.side, height: Self.side))
        }
        images[key] = image
        return image
    }

    /// The letters and digits of a name without art, five columns by seven rows.
    private static let face: [Character: [String]] = [
        "A": [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
        "B": ["####.", "#...#", "#...#", "####.", "#...#", "#...#", "####."],
        "C": [".###.", "#...#", "#....", "#....", "#....", "#...#", ".###."],
        "D": ["####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."],
        "E": ["#####", "#....", "#....", "####.", "#....", "#....", "#####"],
        "F": ["#####", "#....", "#....", "####.", "#....", "#....", "#...."],
        "G": [".###.", "#...#", "#....", "#.###", "#...#", "#...#", ".###."],
        "H": ["#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
        "I": [".###.", "..#..", "..#..", "..#..", "..#..", "..#..", ".###."],
        "J": ["..###", "...#.", "...#.", "...#.", "...#.", "#..#.", ".##.."],
        "K": ["#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"],
        "L": ["#....", "#....", "#....", "#....", "#....", "#....", "#####"],
        "M": ["#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#"],
        "N": ["#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#", "#...#"],
        "O": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
        "P": ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."],
        "Q": [".###.", "#...#", "#...#", "#...#", "#.#.#", "#..#.", ".##.#"],
        "R": ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"],
        "S": [".####", "#....", "#....", ".###.", "....#", "....#", "####."],
        "T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
        "U": ["#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
        "V": ["#...#", "#...#", "#...#", "#...#", "#...#", ".#.#.", "..#.."],
        "W": ["#...#", "#...#", "#...#", "#.#.#", "#.#.#", "##.##", "#...#"],
        "X": ["#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#"],
        "Y": ["#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.."],
        "Z": ["#####", "....#", "...#.", "..#..", ".#...", "#....", "#####"],
        "0": [".###.", "#..##", "#.#.#", "#.#.#", "#.#.#", "##..#", ".###."],
        "1": ["..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."],
        "2": [".###.", "#...#", "....#", "..##.", ".#...", "#....", "#####"],
        "3": ["####.", "....#", "....#", ".###.", "....#", "....#", "####."],
        "4": ["#..#.", "#..#.", "#..#.", "#####", "...#.", "...#.", "...#."],
        "5": ["#####", "#....", "####.", "....#", "....#", "#...#", ".###."],
        "6": [".###.", "#....", "####.", "#...#", "#...#", "#...#", ".###."],
        "7": ["#####", "....#", "...#.", "..#..", "..#..", "..#..", "..#.."],
        "8": [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."],
        "9": [".###.", "#...#", "#...#", ".####", "....#", "....#", ".###."],
    ]
}

/// The art of a session, each of its pixels a whole number of the screen's.
/// A name without art has its two letters on a dark tile, which keeps them
/// readable on any wallpaper.
struct ArtView: View {
    let name: String
    var size: CGFloat = 16

    var body: some View {
        let art = Art.shared
        let tile = RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
        Image(nsImage: art.image(name))
            .resizable()
            .interpolation(.none)
            .frame(width: size, height: size)
            .background {
                if !art.has(name) {
                    tile.fill(Theme.bg0.opacity(0.5)).overlay(tile.fill(Art.hue(name).opacity(0.22)))
                }
            }
    }
}
