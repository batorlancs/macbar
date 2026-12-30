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

    /// What an agent has to say, the most urgent first.
    enum State: Int, Comparable {
        case needsYou, done, working, quiet
        static func < (a: State, b: State) -> Bool { a.rawValue < b.rawValue }
    }

    struct Agent: Equatable, Identifiable {
        let block: String
        let state: State
        var id: String { block }
    }

    /// The agents of one session, in the order of its panes.
    struct Checkout: Equatable, Identifiable {
        let name: String
        let agents: [Agent]
        var id: String { name }
        var state: State { agents.map(\.state).min() ?? .quiet }
    }

    struct Group: Equatable, Identifiable {
        let name: String
        /// The main checkout, nil when it has no agents to show.
        let main: Checkout?
        let worktrees: [Checkout]
        var id: String { name }
        var state: State { ((main.map { [$0] } ?? []) + worktrees).map(\.state).min() ?? .quiet }
    }

    /// An agent that just finished or stopped for the user: a banner takes
    /// the place of the agents for a moment.
    struct News: Equatable {
        let block: String
        /// Its session: the repository, and the worktree when it is in one.
        let group: String
        let checkout: String
        let state: State
        let title: String
        let since = Date()

        var seconds: Double { state == .needsYou ? Config.rexNeedsYouSeconds : Config.rexDoneSeconds }
    }

    /// An agent as Rex gave it, with what the bar knows about it.
    private struct Found {
        let block: String
        let group: String
        let checkout: String
        let state: State
        let title: String
        /// It is in front of the user now.
        var looked = false
    }

    enum Status: Equatable {
        case offline
        case empty
        case groups([Group], hidden: Int)
    }

    private(set) var status: Status = .offline
    /// The news on show, one at a time.
    private(set) var news: News?
    /// The news on show and the ones waiting for their turn after it.
    private var announced: [News] = [] {
        didSet {
            guard news != announced.first else { return }
            news = announced.first
            guard let item = news else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(item.seconds))
                self?.announced.removeAll { $0 == item }
            }
        }
    }
    /// The state every agent had at the last load, to tell what is new.
    private var known: [String: State] = [:]
    private var demoing = false

    private var refreshing = false
    private var dirty = false
    private var failures = 0
    /// Blocks of done agents the user has looked at since they finished.
    private var seen: Set<String> = []
    private var revisions: [String: Int] = [:]
    /// The session focus last moved in: the one the user is most likely in.
    private var current: String?
    /// Session labels of the done agents, and of the ones with news, that hold
    /// their session's focus and have not been looked at yet.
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
    /// With `block`, to that very agent. While news shows, every click is
    /// for its agent: the row it pushed up may still be under the pointer.
    func focus(group: String? = nil, checkout: String? = nil, block: String? = nil) {
        let block = news?.block ?? block
        var arguments = base + ["do", RexScripts.agentsPath, "focus=true"]
        if let group { arguments.append("group=\(group)") }
        if let checkout { arguments.append("checkout=\(checkout)") }
        if let block {
            arguments.append("block=\(block)")
            announced.removeAll { $0.block == block }
        }
        Task {
            await Shell.run("/usr/bin/open", ["-b", Config.rexBundleID])
            await Shell.run(Config.rex, arguments, timeout: 10)
        }
    }

    private func load() async {
        guard !demoing else { return }
        let output = await Shell.run(Config.rex, base + ["do", RexScripts.agentsPath], timeout: 10)
        guard !demoing else { return }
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
        let looked = look(at: agents, revisions: json["revisions"] as? [String: Int] ?? [:])
        RexStates.write(agents, seen: seen)

        show(agents.compactMap { agent in
            guard let block = agent["block_id"] as? String, let group = agent["group"] as? String,
                  let checkout = agent["checkout"] as? String else { return nil }
            let state: State = switch agent["state"] as? String {
            case "blocked", "error": .needsYou
            case "working": .working
            case "done": seen.contains(block) ? .quiet : .done
            default: .quiet
            }
            return Found(
                block: block, group: group, checkout: checkout, state: state,
                title: agent["title"] as? String ?? "", looked: looked.contains(block))
        })
    }

    private func show(_ agents: [Found]) {
        announce(agents)
        // An idle agent, or a done one that was looked at, is not shown.
        let agents = agents.filter { $0.state != .quiet }
        guard !agents.isEmpty else { return set(.empty) }
        // The agents come in the order of Rex's sidebar, and the groups keep it.
        var groups = Self.grouped(agents, by: \.group).map { name, agents in
            let checkouts = Self.grouped(agents, by: \.checkout).map { name, agents in
                Checkout(name: name, agents: agents.map { Agent(block: $0.block, state: $0.state) })
            }
            return Group(
                name: name,
                main: checkouts.first { $0.name == "main" },
                worktrees: checkouts.filter { $0.name != "main" })
        }
        let hidden = max(0, groups.count - Config.rexMaxGroups)
        if hidden > 0 {
            // The ones left out are the ones with the least to say.
            let kept = groups.enumerated()
                .sorted { ($0.element.state.rawValue, $0.offset) < ($1.element.state.rawValue, $1.offset) }
                .prefix(Config.rexMaxGroups).map(\.offset)
            groups = kept.sorted().map { groups[$0] }
        }
        set(.groups(groups, hidden: hidden))
    }

    /// The agents by a name they share, the names in the order they first come.
    private static func grouped(_ agents: [Found], by name: KeyPath<Found, String>) -> [(String, [Found])] {
        let groups = Dictionary(grouping: agents, by: { $0[keyPath: name] })
        var placed: Set<String> = []
        return agents.map { $0[keyPath: name] }.filter { placed.insert($0).inserted }.map { ($0, groups[$0] ?? []) }
    }

    /// Makes news of the agents that finished or stopped for the user since
    /// the last load, and drops what is no longer news.
    private func announce(_ agents: [Found]) {
        let now = Dictionary(agents.map { ($0.block, $0) }, uniquingKeysWith: { first, _ in first })
        var next = announced.filter { news in
            guard let agent = now[news.block] else { return false }
            return agent.state == news.state && !agent.looked
        }
        for agent in agents where agent.state == .needsYou || agent.state == .done {
            // One that was not there before is no change: the bar just started.
            guard let before = known[agent.block], before != agent.state, !agent.looked else { continue }
            let item = News(
                block: agent.block, group: agent.group, checkout: agent.checkout, state: agent.state,
                title: Self.clean(agent.title))
            // One that needs the user goes before the finished ones that
            // wait, but does not cut off the one on show.
            let place = agent.state == .needsYou ? next.dropFirst().firstIndex { $0.state == .done } : nil
            next.insert(item, at: place ?? next.count)
        }
        known = now.mapValues(\.state)
        if next != announced { announced = next }
    }

    /// A terminal's title without the spinner or star an agent puts before it.
    private static func clean(_ title: String) -> String {
        String(title.drop { !$0.isLetter && !$0.isNumber }).trimmingCharacters(in: .whitespaces)
    }

    /// Plays made-up agents through every state, then shows the real ones.
    func demo() {
        guard !demoing else { return }
        demoing = true
        let before = known
        announced = []
        func play(_ one: State, _ two: State, _ three: State, _ four: State = .quiet) {
            show([
                Found(block: "demo1", group: "web", checkout: "main", state: one, title: "Fix the login redirect"),
                Found(block: "demo2", group: "web", checkout: "main", state: two, title: "Write the API tests"),
                Found(block: "demo3", group: "web", checkout: "search", state: three, title: "Allow the migration?"),
                Found(block: "demo4", group: "notes", checkout: "main", state: four, title: "Sort the reading list"),
            ])
        }
        Task {
            play(.working, .working, .working)
            try? await Task.sleep(for: .seconds(3))
            play(.done, .working, .working)
            try? await Task.sleep(for: .seconds(8))
            play(.done, .working, .needsYou)
            try? await Task.sleep(for: .seconds(10))
            // Two at once: one after the other.
            play(.done, .done, .working, .done)
            try? await Task.sleep(for: .seconds(13))
            announced = []
            known = before
            demoing = false
            refresh()
        }
    }

    /// Updates `seen` and returns the blocks in front of the user. An agent has been looked at when its block has the
    /// focus of its session and one of these holds:
    /// - focus just moved in that session;
    /// - Rex is in front and its window shows that session. Rex has no API
    ///   for the session a window shows, but the window's title ends with
    ///   the session's label;
    /// - the title cannot be read (no permission), Rex is in front and that
    ///   session is the one focus last moved in.
    private func look(at agents: [[String: Any]], revisions next: [String: Int]) -> Set<String> {
        let moved = Set(next.filter { revisions[$0.key] != nil && revisions[$0.key] != $0.value }.keys)
        if let session = moved.first { current = session }
        revisions = next
        let inFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Config.rexBundleID
        let title = inFront ? Self.windowTitle() : nil

        var done: Set<String> = []
        unseen = []
        var looked: Set<String> = []
        for agent in agents {
            guard let block = agent["block_id"] as? String, let session = agent["session_id"] as? String else { continue }
            let finished = agent["state"] as? String == "done"
            if finished { done.insert(block) }
            guard agent["focused"] as? Bool == true else { continue }
            let label = agent["session"] as? String ?? ""
            let shown = title.map { Self.title($0, shows: label) } ?? (inFront && session == current)
            if moved.contains(session) || shown {
                looked.insert(block)
                if finished { seen.insert(block) }
            } else if finished ? !seen.contains(block) : announced.contains(where: { $0.block == block }) {
                unseen.append(label)
            }
        }
        // Working again, or gone: the next "done" is news once more.
        seen.formIntersection(done)
        return looked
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
