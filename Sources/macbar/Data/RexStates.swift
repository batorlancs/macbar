import Foundation

/// The state of every Rex agent as the bar shows it, for other programs (vein
/// reads it): Rex's own words, but a done agent the user has looked at is
/// idle. Written at every load, every ten seconds or sooner, but not while
/// the demo plays: a file older than a minute is of a bar that no longer runs.
///
///     {"agents": {"block:…": "blocked" | "error" | "working" | "done" | "idle"}}
enum RexStates {
    static var file: URL { RexScripts.directory.appendingPathComponent("agents.json") }

    static func write(_ agents: [[String: Any]], seen: Set<String>) {
        var states: [String: String] = [:]
        for agent in agents {
            guard let block = agent["block_id"] as? String, let state = agent["state"] as? String else { continue }
            states[block] = state == "done" && seen.contains(block) ? "idle" : state
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["agents": states], options: .sortedKeys)
        else { return }
        try? data.write(to: file, options: .atomic)
    }
}
