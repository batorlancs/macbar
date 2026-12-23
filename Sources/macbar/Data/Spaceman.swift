import AppKit
import Foundation

/// Spaceman's workspaces: the ones that hold a window and the one in front.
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

    struct Workspace: Equatable, Identifiable {
        let number: Int
        /// In front on the display the bar is on.
        let active: Bool
        var id: Int { number }
    }

    /// The workspaces with a window, and the active one even when it has
    /// none. Empty while Spaceman is not running.
    private(set) var workspaces: [Workspace] = []

    private var watcher: DispatchSourceFileSystemObject?
    private var failures = 0

    private init() {
        every(10) { [weak self] in
            self?.watch()
            self?.load()
        }
    }

    func activate(_ workspace: Int) {
        Task { await Shell.run(Config.spaceman, ["ctl", "switch", String(workspace)]) }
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

    /// In the file, `slots` has the tiles of workspaces 1 to 10 in order,
    /// `active` pairs a role (Main, Secondary) with the workspace in front
    /// there, and `fronts` pairs a display with its role.
    private static func read() -> [Workspace]? {
        guard let data = FileManager.default.contents(atPath: Config.spacemanState),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let slots = json["slots"] as? [[Any]],
              let active = json["active"] as? [[Any]] else { return nil }
        let display = barDisplay()
        let fronts = json["fronts"] as? [[String]] ?? []
        let role = fronts.first { $0.count == 2 && $0[0] == display }?[1] ?? "Main"
        guard let current = active.first(where: { $0.first as? String == role })?.last as? Int else { return nil }
        return slots.prefix(10).enumerated().compactMap { index, tiles in
            let number = index + 1
            return tiles.isEmpty && number != current ? nil : Workspace(number: number, active: number == current)
        }
    }

    /// The UUID of the display the bar is on, as Spaceman names displays.
    private static func barDisplay() -> String? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = NSScreen.screens.first?.deviceDescription[key] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
