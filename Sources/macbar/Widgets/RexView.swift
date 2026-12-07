import QuartzCore
import SwiftUI

/// Rex agents: one segment per repository, its worktrees after a branch mark.
///
/// A name takes the colour of its most urgent agent; the glyph after it is
/// red = needs attention, dot grid = working, green check = done. Idle shows
/// no glyph. A worktree with something going on gets a chip tinted in that
/// colour, so it stands out from the idle ones.
///
/// The pill fills the space it is given (up to the notch) and picks the
/// richest form that fits: every name in full; then idle worktrees as dots;
/// then shorter and shorter names (Config.rexNameLimits).
///
/// Click a repository or a worktree to jump to its agent, anywhere else in
/// the pill for the agent that most needs attention. Resting the pointer on
/// the pill opens RexDetailView, the full list.
struct RexView: View {
    private let rex = Rex.shared
    @State private var frame = CGRect.zero

    private struct Level: Hashable {
        let collapseIdle: Bool
        let limit: Int
    }

    private static let levels =
        [Level(collapseIdle: false, limit: .max)] + Config.rexNameLimits.map { Level(collapseIdle: true, limit: $0) }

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
                    GroupView(group: group, collapseIdle: level.collapseIdle, limit: level.limit)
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
    let limit: Int

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 5) {
                Text(short(group.name))
                    .font(Theme.font(13, .bold))
                    .foregroundStyle(group.main.statusColor ?? Theme.text)
                if let main = group.main { StatusGlyph(priority: main) }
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
        return HStack(spacing: 4) {
            Text(short(worktree.name))
                .font(Theme.font(11.5, .semibold))
                .foregroundStyle(color ?? Theme.subtext)
            StatusGlyph(priority: worktree.priority)
        }
        .padding(.horizontal, 7)
        .frame(height: 20)
        // Glass keeps the name readable on any wallpaper; an active worktree
        // adds a wash of its status colour under it.
        .background(shape.fill(color?.opacity(0.22) ?? .clear))
        .glassEffect(.clear, in: shape)
    }

    private func short(_ name: String) -> String {
        name.count > limit ? name.prefix(limit - 1) + "…" : name
    }
}

extension Optional where Wrapped == Rex.Priority {
    /// The colour of a state worth noticing; nil for idle, unknown and absent.
    var statusColor: Color? {
        switch self {
        case 0: Theme.red
        case 1: Theme.yellow
        case 2: Theme.green
        default: nil
        }
    }
}

struct StatusGlyph: View {
    let priority: Rex.Priority

    var body: some View {
        Group {
            switch priority {
            case 0:
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(Theme.red)
                    .symbolEffect(.pulse, options: .repeat(.continuous))
            case 1:
                Spinner(color: Theme.yellow)
            case 2:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.green)
                    .symbolEffect(.bounce, options: .nonRepeating)
            default:
                EmptyView()
            }
        }
        .font(.system(size: 12, weight: .bold))
        .transition(.scale(scale: 0.4).combined(with: .opacity))
    }
}

/// A 3×3 grid of dots with a bright head running around its rim, a fading
/// tail behind it, and a centre dot that breathes. Core Animation drives it:
/// the render server animates the opacities, so it costs the app nothing
/// while it runs.
struct Spinner: NSViewRepresentable {
    var color: Color
    var size: CGFloat = 12

    func makeNSView(context: Context) -> SpinnerView { SpinnerView() }

    func updateNSView(_ view: SpinnerView, context: Context) {
        view.color = NSColor(color).cgColor
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SpinnerView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

final class SpinnerView: NSView {
    /// Grid cells (column, row) of the rim, clockwise from the top left.
    private static let rim = [(0, 0), (1, 0), (2, 0), (2, 1), (2, 2), (1, 2), (0, 2), (0, 1)]
    private static let lap = 1.0
    private static let rest: Float = 0.16

    private let rimDots = SpinnerView.rim.map { _ in CALayer() }
    private let centre = CALayer()

    var color: CGColor? {
        didSet { (rimDots + [centre]).forEach { $0.backgroundColor = color } }
    }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for dot in rimDots + [centre] {
            dot.opacity = Self.rest
            layer?.addSublayer(dot)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        // Dots are twice as wide as the gaps between them.
        let dot = bounds.width / 4
        let step = dot * 1.5
        for (layer, cell) in zip(rimDots + [centre], Self.rim + [(1, 1)]) {
            layer.frame = CGRect(x: CGFloat(cell.0) * step, y: CGFloat(cell.1) * step, width: dot, height: dot)
            layer.cornerRadius = dot / 2
        }
        run()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        run()
    }

    private func run() {
        guard window != nil, centre.animation(forKey: "run") == nil else { return }
        // One shared start time keeps the dots in step with each other.
        let start = centre.convertTime(CACurrentMediaTime(), from: nil)

        for (index, dot) in rimDots.enumerated() {
            // Lit as the head arrives, then a slow fade: that fade is the tail.
            let chase = CAKeyframeAnimation(keyPath: "opacity")
            chase.values = [1, Self.rest, Self.rest, 1]
            chase.keyTimes = [0, 0.6, 0.9, 1]
            chase.duration = Self.lap
            chase.beginTime = start
            chase.timeOffset = Self.lap * (1 - Double(index) / Double(rimDots.count))
            chase.repeatCount = .infinity
            chase.isRemovedOnCompletion = false
            dot.add(chase, forKey: "run")
        }

        let breathe = CABasicAnimation(keyPath: "opacity")
        breathe.fromValue = Self.rest
        breathe.toValue = 0.7
        breathe.duration = Self.lap
        breathe.beginTime = start
        breathe.autoreverses = true
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breathe.repeatCount = .infinity
        breathe.isRemovedOnCompletion = false
        centre.add(breathe, forKey: "run")
    }
}
