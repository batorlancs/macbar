import AppKit
import SwiftUI

// macbar            run the bar
// macbar focus N    focus the app in slot N (Karabiner: option+N)
// macbar trigger X  refresh a data source now: rex | windows
// macbar quit       stop the running bar

enum IPC {
    static let name = Notification.Name("com.gergelybator.macbar.command")
}

let arguments = Array(CommandLine.arguments.dropFirst())
if !arguments.isEmpty {
    let valid: Bool
    switch arguments[0] {
    case "focus": valid = arguments.count == 2 && Int(arguments[1]) != nil
    case "trigger": valid = arguments.count == 2 && ["rex", "windows"].contains(arguments[1])
    case "quit": valid = arguments.count == 1
    default: valid = false
    }
    guard valid else {
        FileHandle.standardError.write(Data("usage: macbar [focus N | trigger rex|windows | quit]\n".utf8))
        exit(64)
    }
    DistributedNotificationCenter.default().postNotificationName(
        IPC.name, object: arguments.joined(separator: " "), userInfo: nil, deliverImmediately: true)
    exit(0)
}

// One bar at a time: hold a lock for as long as the process lives.
RexScripts.install()
let lockFile = open(RexScripts.directory.appendingPathComponent("lock").path, O_CREAT | O_RDWR, 0o644)
if lockFile < 0 || flock(lockFile, LOCK_EX | LOCK_NB) != 0 {
    FileHandle.standardError.write(Data("macbar is already running\n".utf8))
    exit(1)
}

final class BarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Hosts the SwiftUI views of a bar window and gives them a Pointer, which
/// stands in for SwiftUI's hover and tap handling (see Pointer for why).
final class BarHostingView: NSHostingView<AnyView> {
    static func make(_ view: some View, underMenuBar: Bool = false) -> BarHostingView {
        let pointer = Pointer()
        let hosting = BarHostingView(rootView: AnyView(view.environment(pointer)))
        PointerRouter.shared.add(hosting, pointer, underMenuBar: underMenuBar)
        return hosting
    }
}

@MainActor
@Observable
final class BarGeometry {
    /// Width kept free in the middle: the notch, or a small gap without one.
    var notchWidth: CGFloat = Config.notchWidth
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: BarPanel!
    private let geometry = BarGeometry()
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = BarPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        // Above the desktop, below every normal window: a full screen app covers the bar.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.contentView = BarHostingView.make(BarView(geometry: geometry), underMenuBar: true)
        place()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: IPC.name, object: nil, queue: .main
        ) { [weak self] note in
            let command = (note.object as? String ?? "").split(separator: " ").map(String.init)
            MainActor.assumeIsolated { self?.handle(command) }
        }
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signals.append(source)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Shell.terminateAll()
    }

    /// The bar lives on the display that has the menu bar.
    private func place() {
        guard let screen = NSScreen.screens.first else { return }
        let frame = screen.frame
        let notch = screen.safeAreaInsets.top
        let height = (notch > 0 ? notch : Config.barHeight) + Config.bottomMargin
        panel.setFrame(
            NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height),
            display: true)
        geometry.notchWidth = notch > 0 ? Config.notchWidth : Config.pillSpacing
    }

    private func handle(_ command: [String]) {
        switch command.first {
        case "focus": if let slot = command.dropFirst().first.flatMap(Int.init) { Apps.shared.focus(slot: slot) }
        case "trigger" where command.last == "rex": Rex.shared.refresh()
        case "trigger": Apps.shared.refreshSoon()
        case "quit": NSApp.terminate(nil)
        default: break
        }
    }
}

let delegate = MainActor.assumeIsolated { AppDelegate() }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
