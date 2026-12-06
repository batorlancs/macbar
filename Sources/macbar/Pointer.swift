import AppKit
import SwiftUI

// Hover and clicks for the bar.
//
// The system keeps an invisible window over the top of the screen for the
// hidden menu bar, and it takes every pointer event there, so SwiftUI's
// onHover and onTapGesture never fire in the bar. Instead the bar watches
// pointer events system-wide (no permission needed for mouse events) and
// works out itself which view the pointer is over.
//
// In a view, use `.pointerHover { inside in }` and `.pointerTap { }`.

/// The pointer over one bar window, in that window's SwiftUI global space.
@MainActor
@Observable
final class Pointer {
    /// nil while the pointer is elsewhere.
    fileprivate(set) var location: CGPoint?
    @ObservationIgnored fileprivate var tapFrames: [UUID: CGRect] = [:]
    @ObservationIgnored fileprivate var tapActions: [UUID: () -> Void] = [:]

    /// Runs the innermost tap region under `point`.
    fileprivate func tap(at point: CGPoint) {
        let hit = tapFrames.filter { $0.value.contains(point) }
            .min { $0.value.width * $0.value.height < $1.value.width * $1.value.height }
        if let hit, let action = tapActions[hit.key] { action() }
    }
}

/// Feeds every bar window's Pointer from system-wide pointer events.
@MainActor
final class PointerRouter {
    static let shared = PointerRouter()

    private struct Target {
        weak var view: NSView?
        let pointer: Pointer
        let underMenuBar: Bool
    }

    private var targets: [Target] = []
    /// The system menu bar slides in over the bar once the pointer touches
    /// the top edge of the screen, and stays until the pointer leaves it.
    /// The bar is covered then and must not react.
    private var menuBarShown = false

    private init() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in
            MainActor.assumeIsolated { self?.moved() }
        }
        NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] event in
            MainActor.assumeIsolated { self?.moved() }
            return event
        }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            MainActor.assumeIsolated { self?.pressed() }
        }
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated { self?.pressed() }
            return event
        }
    }

    func add(_ view: NSView, _ pointer: Pointer, underMenuBar: Bool) {
        targets.append(Target(view: view, pointer: pointer, underMenuBar: underMenuBar))
    }

    private func moved() {
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first {
            let fromTop = screen.frame.maxY - mouse.y
            if fromTop <= 1 { menuBarShown = true } else if fromTop > 44 { menuBarShown = false }
        }
        for target in targets {
            let next = location(mouse, in: target)
            if target.pointer.location != next { target.pointer.location = next }
        }
    }

    private func pressed() {
        let mouse = NSEvent.mouseLocation
        for target in targets {
            if let point = location(mouse, in: target) { target.pointer.tap(at: point) }
        }
    }

    /// The pointer in the target's window, from its top left; nil outside it.
    private func location(_ mouse: CGPoint, in target: Target) -> CGPoint? {
        guard let window = target.view?.window, window.isVisible, window.frame.contains(mouse),
              !(target.underMenuBar && menuBarShown) else { return nil }
        return CGPoint(x: mouse.x - window.frame.minX, y: window.frame.maxY - mouse.y)
    }
}

private struct PointerHover: ViewModifier {
    @Environment(Pointer.self) private var pointer
    @State private var frame = CGRect.zero
    let action: (Bool) -> Void

    func body(content: Content) -> some View {
        let inside = pointer.location.map(frame.contains) ?? false
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .onChange(of: inside) { _, inside in action(inside) }
    }
}

private struct PointerTap: ViewModifier {
    @Environment(Pointer.self) private var pointer
    @State private var id = UUID()
    let action: () -> Void

    func body(content: Content) -> some View {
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
    /// Calls `action` when the pointer enters or leaves the view.
    func pointerHover(_ action: @escaping (Bool) -> Void) -> some View {
        modifier(PointerHover(action: action))
    }

    /// Calls `action` on a click in the view. Where views nest, the innermost wins.
    func pointerTap(_ action: @escaping () -> Void) -> some View {
        modifier(PointerTap(action: action))
    }
}
