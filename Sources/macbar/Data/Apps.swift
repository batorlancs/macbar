import AppKit
import ApplicationServices

/// The front app, its window count and the numbered app slots.
///
/// An app takes the lowest free slot the first time it comes to the front and
/// keeps it until it quits or closes its last window; the slots after it then
/// shift down. When all slots are full a new app is not shown until one frees
/// up. Apps in Config.hiddenApps never take a slot.
@MainActor
@Observable
final class Apps {
    static let shared = Apps()

    private(set) var front = ""
    private(set) var frontWindows = 0
    private(set) var slots: [String] = []
    /// The front app if it may hold a slot, else empty. Its pill is dimmed.
    private(set) var current = ""

    private init() {
        let saved = (try? String(contentsOfFile: Config.slotsFile, encoding: .utf8))
            ?? (try? String(contentsOfFile: Config.sketchybarSlotsFile, encoding: .utf8)) ?? ""
        slots = saved.split(separator: "\n").map(String.init)

        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
        ] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshSoon() }
            }
        }
        // Windows open and close without an app switch.
        every(5) { [weak self] in self?.refresh() }
    }

    /// Refresh now, then twice more: once when a new window has usually
    /// appeared, once for slow apps and apps that are quitting.
    func refreshSoon() {
        refresh()
        for delay in [0.25, 1.25] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.refresh() }
        }
    }

    func refresh() {
        let counts = WindowCounts.read()
        let name = NSWorkspace.shared.frontmostApplication?.localizedName ?? front
        let eligible = Config.ignoredApps.contains(name) || Config.hiddenApps.contains(name) ? "" : name

        var next: [String] = []
        for app in slots where !next.contains(app) {
            if Config.ignoredApps.contains(app) || Config.hiddenApps.contains(app) { continue }
            // The front app is kept even before its first window appears.
            if app == eligible || (counts[app]?.open ?? 0) > 0 { next.append(app) }
        }
        if !eligible.isEmpty, !next.contains(eligible), next.count < Config.maxSlots {
            next.append(eligible)
        }

        let windows = counts[name]?.visible ?? 0
        if front != name { front = name }
        if frontWindows != windows { frontWindows = windows }
        if current != eligible { current = eligible }
        if slots != next {
            slots = next
            let url = URL(fileURLWithPath: Config.slotsFile)
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? next.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func focus(slot: Int) {
        guard slots.indices.contains(slot - 1) else { return }
        let name = slots[slot - 1]
        let running = NSWorkspace.shared.runningApplications
            .first { $0.localizedName == name && $0.activationPolicy == .regular }
        if let url = running?.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            Task { await Shell.run("/usr/bin/open", ["-a", name]) }
        }
        refreshSoon()
    }
}

/// Windows per app, keyed by the app's localized name.
///   visible: windows the user can see or switch to right now
///   open:    visible plus minimised windows, windows on another Space and
///            windows of an app hidden with cmd+H
enum WindowCounts {
    typealias Count = (visible: Int, open: Int)

    static func read() -> [String: Count] {
        fromWindowRules() ?? (AXIsProcessTrusted() ? fromAccessibility() : fromWindowList())
    }

    /// Exact counts from the window-rules agent, while its file is fresh.
    private static func fromWindowRules() -> [String: Count]? {
        let path = Config.windowCountsFile
        guard let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date,
              Date().timeIntervalSince(modified) < 15,
              let file = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        var counts: [String: Count] = [:]
        for line in file.split(separator: "\n") {
            let fields = line.split(separator: "\t", maxSplits: 2).map(String.init)
            guard fields.count == 3, let visible = Int(fields[0]), let open = Int(fields[1]) else { continue }
            counts[fields[2]] = (visible, open)
        }
        return counts
    }

    private static func fromAccessibility() -> [String: Count] {
        var counts: [String: Count] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
                  let windows = value as? [AXUIElement], !windows.isEmpty,
                  let name = app.localizedName, !name.isEmpty else { continue }
            let previous = counts[name] ?? (0, 0)
            counts[name] = (previous.visible + windows.count, previous.open + windows.count)
        }
        return counts
    }

    /// No permission needed, but the CoreGraphics list also holds invisible
    /// helper windows (menu-bar-sized strips, placeholder frames anchored
    /// bottom-left, windows parked off screen), filtered out heuristically.
    private static func fromWindowList() -> [String: Count] {
        var displayCount: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &displayCount)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        CGGetActiveDisplayList(displayCount, &displays, &displayCount)
        let screens = displays.map { CGDisplayBounds($0) }

        guard let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [:] }
        var counts: [String: Count] = [:]
        for window in list {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t else { continue }
            let layer = window[kCGWindowLayer as String] as? Int ?? -1
            let alpha = window[kCGWindowAlpha as String] as? Double ?? 0
            let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
            let x = bounds["X"] ?? 0, y = bounds["Y"] ?? 0
            let width = bounds["Width"] ?? 0, height = bounds["Height"] ?? 0
            let onscreen = window[kCGWindowIsOnscreen as String] as? Bool ?? false

            guard layer == 0, alpha > 0, width >= 100, height >= 100 else { continue }
            if !onscreen {
                guard screens.contains(where: { $0.contains(CGPoint(x: x, y: y)) }) else { continue }
                if x == 0 && screens.contains(where: { abs($0.maxY - height - y) < 1 }) { continue }
            }
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName
                ?? window[kCGWindowOwnerName as String] as? String ?? ""
            if name.isEmpty { continue }
            let previous = counts[name] ?? (0, 0)
            counts[name] = (previous.visible + (onscreen ? 1 : 0), previous.open + 1)
        }
        return counts
    }
}
