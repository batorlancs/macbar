import AppKit
import Foundation

/// Spaceman's workspaces: the ones that hold a window, with the app of each
/// window, and the one in front.
///
/// Spaceman has no event stream, but it saves its state to
/// workspace-state.json on every switch and every window that comes or goes.
/// The bar watches that file, so a switch shows at once; a slow poll covers
/// anything missed. The file is Spaceman's own, not a documented format:
/// when it cannot be read as expected, there are no workspaces to show.
@MainActor
@Observable
final class Spaceman {
    static let shared = Spaceman()

    struct Window: Equatable, Identifiable {
        /// The system's number for the window, which Spaceman uses too.
        let id: Int
        /// Path of the app's bundle.
        let app: String
    }

    struct Workspace: Equatable, Identifiable {
        let number: Int
        /// In front on the display the bar is on.
        let active: Bool
        /// The tiles from left to right and top to bottom, then the
        /// floating windows.
        let windows: [Window]
        var id: Int { number }
    }

    /// The workspaces with a window, and the active one even when it has
    /// none. Empty while Spaceman is not running.
    private(set) var workspaces: [Workspace] = []

    private var watcher: DispatchSourceFileSystemObject?
    private var failures = 0
    private var icons: [String: NSImage] = [:]

    private init() {
        every(10) { [weak self] in
            self?.watch()
            self?.load()
        }
    }

    /// Switch to a workspace, and to one of its windows when one is given.
    func activate(_ workspace: Int, window: Window? = nil) {
        var arguments = ["ctl", "switch", String(workspace)]
        if let window { arguments = ["ctl", "switch-target", String(workspace), "--window", String(window.id)] }
        Task { await Shell.run(Config.spaceman, arguments) }
    }

    func icon(of window: Window) -> NSImage {
        if let icon = icons[window.app] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: window.app)
        icons[window.app] = icon
        return icon
    }

    private func watch() {
        guard watcher == nil else { return }
        let file = open(Config.spacemanState, O_EVTONLY)
        guard file >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: file, eventMask: [.write, .extend, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let watcher = self.watcher else { return }
                // A save that puts a new file in place ends the watch on the
                // old one: start again on the new file.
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
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Config.spacemanBundleID).isEmpty else {
            return set([])
        }
        guard let next = Self.read() else {
            // A file read in the middle of a save is fine again on the next
            // event; one in a format the bar does not know stays unreadable.
            failures += 1
            if failures >= 3 { set([]) }
            return
        }
        failures = 0
        set(next)
    }

    private func set(_ next: [Workspace]) {
        if workspaces != next { workspaces = next }
    }

    /// In the file, `slots` has the tiles of workspaces 1 to 10 in order and
    /// `layouts` the tree each workspace arranges its tiles in, `floating`
    /// pairs a floating window with its workspace, `active` pairs a role
    /// (Main, Secondary) with the workspace in front there, and `fronts`
    /// pairs a display with its role.
    private static func read() -> [Workspace]? {
        guard let data = FileManager.default.contents(atPath: Config.spacemanState),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let slots = json["slots"] as? [[[String: Any]]],
              let active = json["active"] as? [[Any]] else { return nil }
        let display = barDisplay()
        let fronts = json["fronts"] as? [[String]] ?? []
        let role = fronts.first { $0.count == 2 && $0[0] == display }?[1] ?? "Main"
        guard let current = active.first(where: { $0.first as? String == role })?.last as? Int else { return nil }
        let layouts = json["layouts"] as? [[String: Any]] ?? []
        let floating = json["floating"] as? [[Any]] ?? []
        return slots.prefix(10).enumerated().compactMap { index, tiles in
            let number = index + 1
            let floats = floating.filter { $0.last as? Int == number }.compactMap { $0.first as? [String: Any] }
            guard !tiles.isEmpty || !floats.isEmpty || number == current else { return nil }
            let order = index < layouts.count ? leaves(layouts[index]["root"]) : []
            let placed = tiles.sorted {
                (order.firstIndex(of: $0["id"] as? Int ?? 0) ?? .max) < (order.firstIndex(of: $1["id"] as? Int ?? 0) ?? .max)
            }
            let windows = (placed.compactMap { $0["binding"] as? [String: Any] } + floats).compactMap(window)
            return Workspace(number: number, active: number == current, windows: windows)
        }
    }

    /// The tiles of a layout tree in reading order. A node is a tile,
    /// `{"Leaf": id}`, or `{"Split": {"children": [{"node": ...}]}}`.
    private static func leaves(_ node: Any?) -> [Int] {
        guard let node = node as? [String: Any] else { return [] }
        if let leaf = node["Leaf"] as? Int { return [leaf] }
        let children = (node["Split"] as? [String: Any])?["children"] as? [[String: Any]] ?? []
        return children.flatMap { leaves($0["node"]) }
    }

    /// A window from its entry in the file, nil when its app is gone.
    private static func window(_ entry: [String: Any]) -> Window? {
        guard let id = entry["window_id"] as? Int,
              let pid = (entry["app"] as? [String: Any])?["pid"] as? Int,
              let app = NSRunningApplication(processIdentifier: pid_t(pid))?.bundleURL else { return nil }
        return Window(id: id, app: app.path)
    }

    /// The UUID of the display the bar is on, as Spaceman names displays.
    private static func barDisplay() -> String? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = NSScreen.screens.first?.deviceDescription[key] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
