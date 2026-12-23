import AppKit
import Foundation

/// Agent status from Rex, by session label: `<repo>/<worktree>` is a worktree
/// in the group `<repo>`, any other label is a group of its own.
///
/// RexScripts.agents collects the agents. A long-running `rex do` listener
/// pushes changes (`macbar trigger rex`); a slow poll covers anything missed.
/// Nothing here starts a Rex server.
///
/// A program stays "done" until it is given something new to do, so the bar
/// keeps its own record of the done agents the user has looked at, and shows
/// those as idle. Looking at one means having its block in front; see `look`.
@MainActor
@Observable
final class Rex {
    static let shared = Rex()

    /// 0 needs attention (blocked, error), 1 working, 2 done, 3 idle, 4 unknown.
    typealias Priority = Int

    struct Checkout: Equatable, Identifiable {
        let name: String
        let priority: Priority
        var id: String { name }
    }

    struct Group: Equatable, Identifiable {
        let name: String
        /// State of the agents in the main checkout, nil when there are none.
        let main: Priority?
        let worktrees: [Checkout]
        var id: String { name }
    }

    enum Status: Equatable {
        case offline
        case empty
        case groups([Group], hidden: Int)
    }

    private(set) var status: Status = .offline

    private var refreshing = false
    private var dirty = false
    private var failures = 0
    /// Blocks of done agents the user has looked at since they finished.
    private var seen: Set<String> = []
    private var revisions: [String: Int] = [:]
    /// The session focus last moved in: the one the user is most likely in.
    private var current: String?
    /// Session labels of the done agents that hold their session's focus
    /// and have not been looked at yet.
    private var unseen: [String] = []
    private let base = ["--autostart=false"]

    private init() {
        every(10) { [weak self] in self?.refresh() }
        every(1) { [weak self] in self?.watchTitle() }
        // Coming back to Rex can put a done agent in front of the user.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Config.rexBundleID else { return }
            Task { @MainActor in self?.refresh() }
        }
        listen()
    }

    func refresh() {
        if refreshing {
            dirty = true
            return
        }
        refreshing = true
        Task {
            repeat {
                dirty = false
                await load()
            } while dirty
            refreshing = false
        }
    }

    /// Bring Rex forward and jump to the agent that most needs attention:
    /// among all of them, or within one repository or one of its checkouts.
    func focus(group: String? = nil, checkout: String? = nil) {
        var arguments = base + ["do", RexScripts.agentsPath, "focus=true"]
        if let group { arguments.append("group=\(group)") }
        if let checkout { arguments.append("checkout=\(checkout)") }
        Task {
            await Shell.run("/usr/bin/open", ["-b", Config.rexBundleID])
            await Shell.run(Config.rex, arguments, timeout: 10)
        }
    }

    private func load() async {
        let output = await Shell.run(Config.rex, base + ["do", RexScripts.agentsPath], timeout: 10)
        guard let data = output?.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = json["agents"] else {
            // Keep the last good layout while the Rex server restarts.
            failures += 1
            if failures >= 3 || status == .empty { set(.offline) }
            return
        }
        failures = 0
        // An empty Lua table comes back as {}, not [].
        let agents = value as? [[String: Any]] ?? []
        look(at: agents, revisions: json["revisions"] as? [String: Int] ?? [:])

        var checkouts: [String: [String: Priority]] = [:]
        for agent in agents {
            guard let group = agent["group"] as? String, let checkout = agent["checkout"] as? String else { continue }
            var priority: Priority = switch agent["state"] as? String {
            case "blocked", "error": 0
            case "working": 1
            case "done": 2
            case "idle": 3
            default: 4
            }
            if priority == 2, let block = agent["block_id"] as? String, seen.contains(block) { priority = 3 }
            checkouts[group, default: [:]][checkout] = min(checkouts[group]?[checkout] ?? 4, priority)
        }
        guard !checkouts.isEmpty else { return set(.empty) }

        let groups = checkouts.keys.sorted().map { name in
            let worktrees = checkouts[name]!.filter { $0.key != "main" }.sorted { $0.key < $1.key }
                .map { Checkout(name: $0.key, priority: $0.value) }
            return Group(
                name: name,
                main: checkouts[name]!["main"],
                worktrees: worktrees)
        }
        set(.groups(Array(groups.prefix(Config.rexMaxGroups)), hidden: max(0, groups.count - Config.rexMaxGroups)))
    }

    /// Updates `seen`. A done agent has been looked at when its block has the
    /// focus of its session and one of these holds:
    /// - focus just moved in that session;
    /// - Rex is in front and its window shows that session. Rex has no API
    ///   for the session a window shows, but the window's title ends with
    ///   the session's label;
    /// - the title cannot be read (no permission), Rex is in front and that
    ///   session is the one focus last moved in.
    private func look(at agents: [[String: Any]], revisions next: [String: Int]) {
        let moved = Set(next.filter { revisions[$0.key] != nil && revisions[$0.key] != $0.value }.keys)
        if let session = moved.first { current = session }
        revisions = next
        let inFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Config.rexBundleID
        let title = inFront ? Self.windowTitle() : nil

        var done: Set<String> = []
        unseen = []
        for agent in agents where agent["state"] as? String == "done" {
            guard let block = agent["block_id"] as? String, let session = agent["session_id"] as? String else { continue }
            done.insert(block)
            guard agent["focused"] as? Bool == true, !seen.contains(block) else { continue }
            let label = agent["session"] as? String ?? ""
            let shown = title.map { Self.title($0, shows: label) } ?? (inFront && session == current)
            if moved.contains(session) || shown {
                seen.insert(block)
            } else {
                unseen.append(label)
            }
        }
        // Working again, or gone: the next "done" is news once more.
        seen.formIntersection(done)
    }

    /// Switching sessions in Rex fires no event, so while a done agent waits
    /// to be looked at, watch the window's title for its session.
    private func watchTitle() {
        guard !unseen.isEmpty,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Config.rexBundleID,
              let title = Self.windowTitle(),
              unseen.contains(where: { Self.title(title, shows: $0) }) else { return }
        refresh()
    }

    /// Rex titles its window "<focused block's title> - <session's label>".
    private static func title(_ title: String, shows label: String) -> Bool {
        !label.isEmpty && (title == label || title.hasSuffix(" - " + label))
    }

    /// The title of Rex's front window, nil when it cannot be read.
    private static func windowTitle() -> String? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Config.rexBundleID).first
        else { return nil }
        if AXIsProcessTrusted() {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            var window: CFTypeRef?
            var title: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
                  let window, CFGetTypeID(window) == AXUIElementGetTypeID(),
                  AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success
            else { return nil }
            return title as? String
        }
        // Front to back; the name is missing without Screen Recording.
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        for window in list as? [[String: Any]] ?? [] {
            guard window[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier,
                  window[kCGWindowLayer as String] as? Int == 0 else { continue }
            return window[kCGWindowName as String] as? String
        }
        return nil
    }

    private func set(_ next: Status) {
        if status != next { status = next }
    }

    /// Keeps the event listener running across Rex server restarts.
    private func listen() {
        Task {
            while true {
                await Shell.run(Config.rex, base + ["do", RexScripts.eventsPath, "--all"], timeout: nil)
                // The server went away: show that, then wait for it.
                refresh()
                repeat {
                    try? await Task.sleep(for: .seconds(2))
                } while await Shell.run(Config.rex, base + ["api", "call", "server.version"]) == nil
            }
        }
    }
}
