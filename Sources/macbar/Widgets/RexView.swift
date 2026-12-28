import QuartzCore
import SwiftUI

/// Rex agents: one segment per repository, its worktrees after a branch mark.
/// A repository has its art before its name (`Art`), dim while none of its
/// agents has news.
///
/// A name tells the state of its agent: red = needs attention, grey with
/// three pulsing yellow dots after it = working, white with a blue dot after
/// it = done, grey = idle. A worktree that needs attention gets a chip tinted red, so
/// it stands out from the others.
///
/// The pill fills the space it is given (up to the notch) and picks the
/// richest form that fits: every name in full; then idle worktrees as dots;
/// then a repository's art alone, with the mark of its state and no name;
/// then shorter and shorter names for the worktrees (Config.rexNameLimits).
///
/// Click a repository or a worktree to jump to its agent, anywhere else in
/// the pill for the agent that most needs attention. Resting the pointer on
/// the pill opens RexDetailView, the full list.
struct RexView: View {
    private let rex = Rex.shared
    @State private var frame = CGRect.zero

    private struct Level: Hashable {
        let collapseIdle: Bool
        /// Whether a repository has its name after its art.
        let names: Bool
        let limit: Int
    }

    private static let levels =
        [Level(collapseIdle: false, names: true, limit: .max), Level(collapseIdle: true, names: true, limit: .max)]
        + Config.rexNameLimits.map { Level(collapseIdle: true, names: false, limit: $0) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Self.levels, id: \.self) { level in
                content(level)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .pill()
        .pointerTap { rex.focus() }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .pointerHover { RexDetail.shared.pill(hovered: $0, frame: frame) }
        .onDisappear { RexDetail.shared.pill(hovered: false, frame: frame) }
        .animation(Theme.spring, value: rex.status)
    }

    private func content(_ level: Level) -> some View {
        HStack(spacing: 9) {
            switch rex.status {
            case .offline:
                note("offline")
            case .empty:
                note("no agents")
            case .groups(let groups, let hidden):
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    if index > 0 { PillDivider() }
                    GroupView(group: group, collapseIdle: level.collapseIdle, names: level.names, limit: level.limit)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
                if hidden > 0 {
                    PillDivider()
                    note("+\(hidden)")
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.font()).foregroundStyle(Theme.muted)
    }
}

private struct GroupView: View {
    let group: Rex.Group
    let collapseIdle: Bool
    let names: Bool
    let limit: Int

    /// No agent of it has news: none needs attention, works or is done.
    private var quiet: Bool {
        (group.main ?? 3) >= 3 && group.worktrees.allSatisfy { $0.priority >= 3 }
    }

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 6) {
                ArtView(name: group.name).opacity(quiet ? 0.5 : 1)
                StatusText(text: names ? group.name : nil, priority: group.main, size: 13, weight: .semibold)
            }
            .frame(height: Theme.pillHeight)
            .contentShape(Rectangle())
            .pointerTap { Rex.shared.focus(group: group.name, checkout: group.main == nil ? nil : "main") }

            if !group.worktrees.isEmpty {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.muted)
                ForEach(group.worktrees) { worktree in
                    Group {
                        if collapseIdle && worktree.priority >= 3 {
                            Circle()
                                .fill(Theme.muted)
                                .frame(width: 5, height: 5)
                                .frame(width: 9, height: Theme.pillHeight)
                        } else {
                            chip(worktree)
                        }
                    }
                    .contentShape(Rectangle())
                    .pointerTap { Rex.shared.focus(group: group.name, checkout: worktree.name) }
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func chip(_ worktree: Rex.Checkout) -> some View {
        let color = Optional(worktree.priority).statusColor
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return StatusText(
            text: short(worktree.name), priority: worktree.priority, size: 11.5, weight: .medium
        )
        .padding(.horizontal, 7)
        .frame(height: 20)
        // Glass keeps the name readable on any wallpaper; a worktree that
        // needs attention adds a red wash under it.
        .background(shape.fill(color?.opacity(0.22) ?? .clear))
        .glassEffect(.clear, in: shape)
    }

    private func short(_ name: String) -> String {
        name.count > limit ? name.prefix(limit - 1) + "…" : name
    }
}

extension Optional where Wrapped == Rex.Priority {
    /// Red for an agent that needs attention, nil for every other state.
    var statusColor: Color? {
        switch self {
        case 0: Theme.red
        default: nil
        }
    }
}

/// A name in the colour of its agent's state: red needs attention, grey is
/// working or idle, white is done (something new to look at). After the name
/// of a working agent a StatusMark pulses; when the agent finishes, the mark
/// turns into the blue dot of done. With no name (art stands for it) the
/// marks are all there is, and one that needs attention has a red dot.
struct StatusText: View {
    let text: String?
    let priority: Rex.Priority?
    let size: CGFloat
    let weight: Font.Weight

    private var color: Color {
        switch priority {
        case 0: Theme.red
        case 2: Theme.text
        default: Theme.gray
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            if let text {
                Text(text)
                    .font(Theme.font(size, weight))
                    .foregroundStyle(color)
            }
            // One view for both states, so going from working to done
            // morphs the dots instead of swapping one view for another.
            if priority == 1 || priority == 2 {
                StatusMark(done: priority == 2, height: (size * 0.9).rounded())
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            } else if text == nil, priority == 0 {
                Circle().fill(Theme.red).frame(width: StatusMarkView.doneSize, height: StatusMarkView.doneSize)
            }
        }
    }
}

/// Working: three yellow dots stacked in a column, each in turn swelling a
/// little and settling back, top to bottom, then a short rest. Done: the
/// outer two slide into the middle one and fade, and it grows into a blue
/// dot. Core Animation drives both: the render server runs them, so they
/// cost the app nothing while they run.
struct StatusMark: NSViewRepresentable {
    var done: Bool
    var height: CGFloat = 12

    func makeNSView(context: Context) -> StatusMarkView { StatusMarkView() }

    func updateNSView(_ view: StatusMarkView, context: Context) {
        view.set(done: done)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: StatusMarkView, context: Context) -> CGSize? {
        CGSize(width: StatusMarkView.doneSize, height: height)
    }
}

final class StatusMarkView: NSView {
    static let doneSize: CGFloat = 5
    private static let period = 1.3
    /// How far behind the dot above it each dot swells.
    private static let lag = 0.17
    private static let swell: CGFloat = 1.45
    private static let rest: Float = 0.55

    private let dots = (0..<3).map { _ in CALayer() }
    private var done: Bool?
    private var placed = CGRect.zero

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        dots.forEach { layer?.addSublayer($0) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func set(done: Bool) {
        guard done != self.done else { return }
        let first = self.done == nil
        self.done = done
        stopPulse()
        CATransaction.begin()
        if first {
            CATransaction.setDisableActions(true)
        } else {
            CATransaction.setAnimationDuration(0.45)
            // A slight overshoot, like the bar's springs.
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.34, 1.4, 0.64, 1))
        }
        CATransaction.setCompletionBlock { [weak self] in self?.pulse() }
        place()
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        // Only a new size moves the dots: a layout pass in the middle of a
        // change of state must not cut it short.
        guard bounds != placed else { return pulse() }
        placed = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place()
        CATransaction.commit()
        pulse()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        pulse()
    }

    /// Where the dots sit, how big and in what colour, for the current state.
    private func place() {
        let done = done ?? false
        let dot = max((bounds.height / 4).rounded(.down), 2)
        let step = (bounds.height - dot) / 2
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        for (index, layer) in dots.enumerated() {
            let middle = index == 1
            let size = done && middle ? Self.doneSize : dot
            layer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            layer.cornerRadius = size / 2
            layer.transform = CATransform3DIdentity
            layer.position = done ? centre : CGPoint(x: centre.x, y: dot / 2 + CGFloat(index) * step)
            layer.backgroundColor = NSColor(done ? Theme.blue : Theme.yellow).cgColor
            layer.opacity = done ? (middle ? 1 : 0) : Self.rest
        }
    }

    private func pulse() {
        guard window != nil, done == false else { return }
        for (index, dot) in dots.enumerated() where dot.animation(forKey: "pulse") == nil {
            let ease = CAMediaTimingFunction(name: .easeInEaseOut)
            let grow = CAKeyframeAnimation(keyPath: "transform.scale")
            grow.values = [1, Self.swell, 1, 1]
            grow.keyTimes = [0, 0.14, 0.32, 1]
            grow.timingFunctions = [ease, ease, ease]
            let light = CAKeyframeAnimation(keyPath: "opacity")
            light.values = [Self.rest, 1, Self.rest, Self.rest]
            light.keyTimes = grow.keyTimes
            light.timingFunctions = grow.timingFunctions
            let pulse = CAAnimationGroup()
            pulse.animations = [grow, light]
            pulse.duration = Self.period
            pulse.repeatCount = .infinity
            pulse.isRemovedOnCompletion = false
            // Every dot runs the same pulse, each one a little after the one above.
            pulse.timeOffset = Self.period - Double(index) * Self.lag
            dot.add(pulse, forKey: "pulse")
        }
    }

    /// Ends the pulse where it is, so the change of state starts from what
    /// is on screen instead of jumping back to rest first.
    private func stopPulse() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for dot in dots {
            if let shown = dot.presentation() {
                dot.transform = shown.transform
                dot.opacity = shown.opacity
            }
            dot.removeAnimation(forKey: "pulse")
        }
        CATransaction.commit()
    }
}
