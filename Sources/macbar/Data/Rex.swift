import Foundation

/// Agent status from Rex, grouped by repository and worktree checkout.
///
/// RexScripts.agents collects the agents. A long-running `rex do` listener
/// pushes changes (`macbar trigger rex`); a slow poll covers anything missed.
/// Nothing here starts a Rex server.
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
    private let base = ["--autostart=false"]

    private init() {
        every(10) { [weak self] in self?.refresh() }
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

        var checkouts: [String: [String: Priority]] = [:]
        for agent in agents {
            guard let group = agent["group"] as? String, let checkout = agent["checkout"] as? String else { continue }
            let priority: Priority = switch agent["state"] as? String {
            case "blocked", "error": 0
            case "working": 1
            case "done": 2
            case "idle": 3
            default: 4
            }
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
