import AppKit

/// Whether option alone is held down, anywhere on the system.
///
/// A global monitor reports the change at once where the system delivers
/// modifier events to it; a light poll of the current flags covers the rest
/// (no permission needed for either).
@MainActor
@Observable
final class Modifiers {
    static let shared = Modifiers()
    private(set) var optionHeld = false

    private init() {
        NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
    }

    private func update() {
        let held = NSEvent.modifierFlags.intersection([.option, .command, .control, .shift]) == .option
        if optionHeld != held { optionHeld = held }
    }
}
