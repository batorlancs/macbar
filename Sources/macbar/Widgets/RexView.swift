import QuartzCore
import SwiftUI

/// Rex agents: one segment per repository, worktrees as chips after it.
/// A name takes the colour of its most urgent agent; the glyph after it is
/// red = needs attention, spinner = working, green check = done. Idle shows
/// no glyph. A click jumps to the agent that most needs attention.
///
/// The pill fills the space it is given (up to the notch). Names are shown in
/// full while they fit in it, and get shorter step by step (Config.rexNameLimits) when it does not. Hover for
/// the full names.
struct RexView: View {
    private let rex = Rex.shared

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Config.rexNameLimits, id: \.self) { limit in
                content(limit)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .pill()
        .help(summary)
        .onTapGesture { rex.focusAgent() }
        .animation(Theme.spring, value: rex.status)
    }

    private func content(_ limit: Int) -> some View {
        HStack(spacing: 8) {
            switch rex.status {
            case .offline:
                note("offline")
            case .empty:
                note("no agents")
            case .groups(let groups, let hidden):
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    if index > 0 { divider }
                    GroupView(group: group, limit: limit)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
                if hidden > 0 {
                    divider
                    note("+\(hidden)")
                }
            }
        }
    }

    private var divider: some View {
        Capsule().fill(.white.opacity(0.14)).frame(width: 1, height: 11)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.font()).foregroundStyle(Theme.muted)
    }

    /// Every repository with its worktrees, unshortened, for the tooltip.
    private var summary: String {
        guard case .groups(let groups, _) = rex.status else { return "" }
        return groups.map { group in
            let names = (group.main == nil ? [] : ["main"]) + group.worktrees.map(\.name)
            return "\(group.name): \(names.joined(separator: ", "))"
        }.joined(separator: "\n")
    }
}

private struct GroupView: View {
    let group: Rex.Group
    let limit: Int

    var body: some View {
        HStack(spacing: 5) {
            Text(short(group.name))
                .font(Theme.font(12, .bold))
                .foregroundStyle(color(group.main, idle: Theme.text))
            if let main = group.main { StatusGlyph(priority: main) }
            ForEach(group.worktrees) { worktree in
                HStack(spacing: 4) {
                    Text(short(worktree.name))
                        .font(Theme.font(10.5, .semibold))
                        .foregroundStyle(color(worktree.priority, idle: Theme.subtext))
                    StatusGlyph(priority: worktree.priority)
                }
                .padding(.horizontal, 5)
                .frame(height: 17)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.white.opacity(0.08)))
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
            if group.hiddenWorktrees > 0 {
                Text("+\(group.hiddenWorktrees)")
                    .font(Theme.font(10.5, .semibold))
                    .foregroundStyle(Theme.muted)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func short(_ name: String) -> String {
        name.count > limit ? name.prefix(limit - 1) + "…" : name
    }

    private func color(_ priority: Rex.Priority?, idle: Color) -> Color {
        switch priority {
        case 0: Theme.red
        case 1: Theme.yellow
        case 2: Theme.green
        default: idle
        }
    }
}

private struct StatusGlyph: View {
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
        .font(.system(size: 11, weight: .bold))
        .transition(.scale(scale: 0.4).combined(with: .opacity))
    }
}

/// A rotating arc drawn by Core Animation: the render server spins it, so it
/// costs the app nothing while it runs.
struct Spinner: NSViewRepresentable {
    var color: Color
    var size: CGFloat = 10

    func makeNSView(context: Context) -> SpinnerView { SpinnerView() }

    func updateNSView(_ view: SpinnerView, context: Context) {
        view.arc.strokeColor = NSColor(color).cgColor
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SpinnerView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

final class SpinnerView: NSView {
    let arc = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        arc.fillColor = nil
        arc.lineWidth = 1.7
        arc.lineCap = .round
        arc.strokeEnd = 0.7
        layer?.addSublayer(arc)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        arc.frame = bounds
        arc.path = CGPath(ellipseIn: bounds.insetBy(dx: 1, dy: 1), transform: nil)
        spin()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        spin()
    }

    private func spin() {
        guard window != nil, arc.animation(forKey: "spin") == nil else { return }
        let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
        rotation.fromValue = 0
        rotation.toValue = -2 * Double.pi
        rotation.duration = 0.9
        rotation.repeatCount = .infinity
        rotation.isRemovedOnCompletion = false
        arc.add(rotation, forKey: "spin")
    }
}
