import AppKit
import SwiftUI

// Clicks for the bar.
//
// The system keeps an invisible window over the top of the screen for the
// hidden menu bar, and it takes every pointer event there, so SwiftUI's
// onTapGesture never fires in the bar. Instead the bar watches clicks
// system-wide (no permission needed for mouse events) and works out itself
// which view was clicked.
//
// In a view, use `.pointerTap { }`.

@MainActor
final class Pointer {
    static let shared = Pointer()

    /// The tap regions, in the bar window's SwiftUI global space.
    fileprivate var tapFrames: [UUID: CGRect] = [:]
    fileprivate var tapActions: [UUID: () -> Void] = [:]

    private weak var window: NSWindow?
    /// The system menu bar slides in over the bar once the pointer touches
    /// the top edge of the screen, and stays until the pointer leaves it.
    /// The bar is covered then and must not react.
    private var menuBarShown = false

    func watch(_ window: NSWindow) {
        self.window = window
        monitor([.mouseMoved, .leftMouseDragged]) { $0.moved() }
        monitor(.leftMouseDown) { $0.pressed() }
    }

    private func monitor(_ events: NSEvent.EventTypeMask, _ action: @escaping @MainActor (Pointer) -> Void) {
        NSEvent.addGlobalMonitorForEvents(matching: events) { _ in
            MainActor.assumeIsolated { action(.shared) }
        }
        NSEvent.addLocalMonitorForEvents(matching: events) { event in
            MainActor.assumeIsolated { action(.shared) }
            return event
        }
    }

    private func moved() {
        guard let screen = NSScreen.screens.first else { return }
        let fromTop = screen.frame.maxY - NSEvent.mouseLocation.y
        if fromTop <= 1 { menuBarShown = true } else if fromTop > 44 { menuBarShown = false }
    }

    /// Runs the innermost tap region under the pointer.
    private func pressed() {
        let mouse = NSEvent.mouseLocation
        guard !menuBarShown, let window, window.isVisible, window.frame.contains(mouse) else { return }
        let point = CGPoint(x: mouse.x - window.frame.minX, y: window.frame.maxY - mouse.y)
        let hit = tapFrames.filter { $0.value.contains(point) }
            .min { $0.value.width * $0.value.height < $1.value.width * $1.value.height }
        if let hit, let action = tapActions[hit.key] { action() }
    }
}

private struct PointerTap: ViewModifier {
    @State private var id = UUID()
    let action: () -> Void

    func body(content: Content) -> some View {
        let pointer = Pointer.shared
        // Kept current on every update: the action may capture view state.
        let _ = pointer.tapActions[id] = action
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pointer.tapFrames[id] = $0 }
            .onDisappear {
                pointer.tapFrames[id] = nil
                pointer.tapActions[id] = nil
            }
    }
}

extension View {
    /// Calls `action` on a click in the view. Where views nest, the innermost wins.
    func pointerTap(_ action: @escaping () -> Void) -> some View {
        modifier(PointerTap(action: action))
    }
}
