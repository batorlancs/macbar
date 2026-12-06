import AppKit
import SwiftUI

/// The full list of agents, in a glass panel under the Rex pill: every
/// repository with its checkouts, unshortened, each with its state in words.
/// Click a row to jump to that agent.
struct RexDetailView: View {
    private let rex = Rex.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if case .groups(let groups, _) = rex.status {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(group.name)
                            .font(Theme.font(11, .bold))
                            .foregroundStyle(Theme.subtext)
                            .padding(.horizontal, 8)
                            .padding(.bottom, 2)
                        if let main = group.main {
                            Row(group: group.name, checkout: "main", symbol: "house.fill", priority: main)
                        }
                        ForEach(group.worktrees) { worktree in
                            Row(
                                group: group.name, checkout: worktree.name,
                                symbol: "arrow.triangle.branch", priority: worktree.priority)
                        }
                    }
                }
            }
        }
        .padding(8)
        .frame(minWidth: 250)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .pointerHover { RexDetail.shared.panel(hovered: $0) }
        .animation(Theme.spring, value: rex.status)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { RexDetail.shared.resize($0) }
        .padding(RexDetail.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
    }

    private struct Row: View {
        let group: String
        let checkout: String
        let symbol: String
        let priority: Rex.Priority
        @State private var hovering = false

        var body: some View {
            let color = Optional(priority).statusColor
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 14)
                Text(checkout)
                    .font(Theme.font(12.5, .medium))
                    .foregroundStyle(color ?? Theme.text)
                Spacer(minLength: 18)
                Text(word)
                    .font(Theme.font(11, .medium))
                    .foregroundStyle(color ?? Theme.muted)
                StatusGlyph(priority: priority)
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(hovering ? 0.12 : 0)))
            .contentShape(Rectangle())
            .pointerHover { hovering = $0 }
            .pointerTap {
                Rex.shared.focus(group: group, checkout: checkout)
                RexDetail.shared.dismiss()
            }
            .animation(.easeOut(duration: 0.12), value: hovering)
        }

        private var word: String {
            switch priority {
            case 0: "needs attention"
            case 1: "working"
            case 2: "done"
            case 3: "idle"
            default: "new"
            }
        }
    }
}

/// Shows RexDetailView while the pointer rests on the Rex pill or on the
/// panel itself, and puts it away shortly after it has left both.
@MainActor
final class RexDetail {
    static let shared = RexDetail()
    /// Clear space around the glass card inside its window.
    static let inset: CGFloat = 6

    private var panel: BarPanel?
    private var overPill = false
    private var overPanel = false
    private var pending: Task<Void, Never>?
    /// Top left corner of the panel on screen.
    private var anchor = CGPoint.zero
    private var pill = CGRect.zero
    private var card = CGSize(width: 260, height: 120)

    /// `frame` is the pill in its window, measured from the window's top left.
    func pill(hovered: Bool, frame: CGRect) {
        overPill = hovered
        pill = frame
        update()
    }

    func panel(hovered: Bool) {
        overPanel = hovered
        update()
    }

    /// The card reports its size; the window follows, since it takes every
    /// click inside its frame.
    func resize(_ size: CGSize) {
        card = size
        if visible { place() }
    }

    func dismiss() {
        pending?.cancel()
        overPanel = false
        hide()
    }

    private var visible: Bool { panel?.isVisible ?? false }

    private func update() {
        pending?.cancel()
        let wanted = overPill || overPanel
        guard wanted != visible else { return }
        pending = Task {
            try? await Task.sleep(for: .seconds(wanted ? 0.45 : 0.25))
            guard !Task.isCancelled else { return }
            if wanted { show() } else { hide() }
        }
    }

    private func show() {
        guard case .groups = Rex.shared.status,
              let bar = NSApp.windows.first(where: { $0 is BarPanel && $0 !== panel }) else { return }
        let panel = self.panel ?? make()
        self.panel = panel
        anchor = CGPoint(x: bar.frame.minX + pill.minX - Self.inset, y: bar.frame.maxY - pill.maxY - 3 + Self.inset)
        place()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            panel.animator().alphaValue = 1
        }
    }

    /// The card hangs just under the pill, left edges in line.
    private func place() {
        let size = NSSize(width: card.width + Self.inset * 2, height: card.height + Self.inset * 2)
        panel?.setFrame(NSRect(x: anchor.x, y: anchor.y - size.height, width: size.width, height: size.height), display: true)
    }

    private func hide() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                if !self.overPill && !self.overPanel { panel.orderOut(nil) } else { panel.alphaValue = 1 }
            }
        })
    }

    private func make() -> BarPanel {
        let panel = BarPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.contentView = BarHostingView.make(RexDetailView())
        return panel
    }
}
