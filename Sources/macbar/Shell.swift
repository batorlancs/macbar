import Foundation

/// Runs external commands off the main thread.
enum Shell {
    private static let lock = NSLock()
    private static var running: [Process] = []

    /// Standard output of the command, or nil when it fails, cannot start or
    /// runs past `timeout` (nil = no limit).
    @discardableResult
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval? = 5) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                // Started from a Rex pane, macbar inherits that pane's
                // REX_BLOCK. Once the pane is gone, rex fails on it.
                var environment = ProcessInfo.processInfo.environment
                environment["REX_BLOCK"] = nil
                // Without a terminal around it, as under launchd, Tailscale's
                // program takes itself for the app and fails.
                environment["TAILSCALE_BE_CLI"] = "1"
                process.environment = environment
                let output = Pipe()
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch {
                    continuation.resume(returning: nil)
                    return
                }
                track(process, true)
                let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
                if let timeout {
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                }
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                killer.cancel()
                track(process, false)
                let ok = process.terminationReason == .exit && process.terminationStatus == 0
                continuation.resume(returning: ok ? String(data: data, encoding: .utf8) : nil)
            }
        }
    }

    /// Stops every child still running (the Rex event listener), on quit.
    static func terminateAll() {
        lock.lock()
        defer { lock.unlock() }
        running.forEach { $0.terminate() }
    }

    private static func track(_ process: Process, _ add: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if add { running.append(process) } else { running.removeAll { $0 === process } }
    }
}

/// Runs `body` now and then every `seconds`, on the main actor.
@MainActor
func every(_ seconds: Double, _ body: @escaping @MainActor () async -> Void) {
    Task { @MainActor in
        while true {
            await body()
            try? await Task.sleep(for: .seconds(seconds))
        }
    }
}
