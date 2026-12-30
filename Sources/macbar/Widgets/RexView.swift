import QuartzCore
import SwiftUI

/// Rex agents: one segment per repository, its worktrees after a branch mark.
/// A repository has its art before its name (`Art`). Only agents with
/// something to say are here: an idle one, or a done one that was looked at,
/// is not.
///
/// After a name comes a mark for every such agent of that session, in the
/// order of its panes: three pulsing yellow dots = working, blue dot = done
/// and not looked at, throbbing red dot = needs you. The name is red when one
/// of its agents needs you, white when one is done, else grey.
///
/// When an agent finishes or needs you, its icon and title come from below and
/// push the row up; after a moment the row comes back down (`NewsBanner`).
///
/// The pill fills the space it is given (up to the notch) and picks the
/// richest form that fits: every name in full; then a repository's art alone,
/// with its marks and no name; then shorter and shorter names for the
/// worktrees (Config.rexNameLimits).
///
/// Click a mark or the banner to go to that agent, a name for the one in its
/// session that most needs attention, anywhere else in the pill for the one
/// that needs it most of all.
struct RexView: View {
    private let rex = Rex.shared

    private struct Level: Hashable {
        /// Whether a repository has its name after its art.
        let names: Bool
        let limit: Int
    }

    private static let levels =
        [Level(names: true, limit: .max)]
        + Config.rexNameLimits.map { Level(names: false, limit: $0) }

    var body: some View {
        ZStack(alignment: .leading) {
            // Pushed out of sight, not taken away: ViewThatFits comes in
            // without its transition.
            ViewThatFits(in: .horizontal) {
                ForEach(Self.levels, id: \.self) { level in
                    content(level)
                }
            }
            .offset(y: rex.news == nil ? 0 : -Theme.pillHeight)
            if let news = rex.news {
                NewsBanner(news: news)
                    .transition(.offset(y: Theme.pillHeight))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Theme.pillHeight)
        // What is pushed out ends at the bar's edges; the sides have room
        // for the shake.
        .mask { Rectangle().padding(.horizontal, -6) }
        .pill()
        .pointerTap { if rex.status != .empty { rex.focus() } }
        // The inner one wins when both change: the row and the news move as one.
        .animation(.spring(duration: 0.55, bounce: 0.2), value: rex.news)
        .animation(Theme.spring, value: rex.status)
    }

    private func content(_ level: Level) -> some View {
        HStack(spacing: 9) {
            switch rex.status {
            case .offline:
                note("offline")
            case .empty:
                EmptyView()
            case .groups(let groups, let hidden):
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    if index > 0 { PillDivider() }
                    GroupView(group: group, names: level.names, limit: level.limit)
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
        Text(text).font(Theme.agentFont()).foregroundStyle(Theme.muted)
    }
}

private struct GroupView: View {
    let group: Rex.Group
    let names: Bool
    let limit: Int

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 6) {
                ArtView(name: group.name)
                SessionText(
                    text: names ? group.name : nil, agents: group.main?.agents ?? [],
                    size: 13, weight: .semibold)
            }
            .frame(height: Theme.pillHeight)
            .contentShape(Rectangle())
            .pointerTap { Rex.shared.focus(group: group.name, checkout: group.main == nil ? nil : "main") }

            if !group.worktrees.isEmpty {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.muted)
                ForEach(group.worktrees) { worktree in
                    chip(worktree)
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
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return SessionText(
            text: short(worktree.name), agents: worktree.agents, size: 11.5, weight: .medium
        )
        .padding(.horizontal, 7)
        .frame(height: 20)
        // Glass keeps the name readable on any wallpaper; a worktree that
        // needs attention adds a red wash under it.
        .background(shape.fill(worktree.state == .needsYou ? Theme.red.opacity(0.22) : .clear))
        .glassEffect(.clear, in: shape)
    }

    private func short(_ name: String) -> String {
        name.count > limit ? name.prefix(limit - 1) + "…" : name
    }
}

/// A session's name and a mark for each of its agents.
struct SessionText: View {
    let text: String?
    let agents: [Rex.Agent]
    let size: CGFloat
    let weight: Font.Weight

    private var state: Rex.State { agents.map(\.state).min() ?? .quiet }

    private var color: Color {
        switch state {
        case .needsYou: Theme.red
        case .done: Theme.text
        default: Theme.gray
        }
    }

    /// In the order of the panes. With too many, the working ones go first.
    private var marks: [Rex.Agent] {
        guard agents.count > Config.rexMaxMarks else { return agents }
        let kept = Set(agents.sorted { $0.state < $1.state }.prefix(Config.rexMaxMarks).map(\.block))
        return agents.filter { kept.contains($0.block) }
    }

    var body: some View {
        HStack(spacing: 3) {
            if let text {
                Text(text)
                    .font(Theme.agentFont(size, weight))
                    .foregroundStyle(color)
            }
            if !marks.isEmpty {
                HStack(spacing: 0) {
                    // A mark stays the same view when its agent's state
                    // changes, so its dots morph.
                    ForEach(marks) { agent in
                        StatusMark(state: agent.state, height: (size * 0.9).rounded())
                            .frame(width: 9, height: 20)
                            .pointerTap { Rex.shared.focus(block: agent.block) }
                            .transition(.scale(scale: 0.3).combined(with: .opacity))
                    }
                    if agents.count > marks.count {
                        Text("+\(agents.count - marks.count)").font(Theme.agentFont(10)).foregroundStyle(Theme.gray)
                    }
                }
            }
        }
    }
}

/// The news on show. When the next one takes its turn, it pushes this one up.
private struct NewsBanner: View {
    let news: Rex.News

    var body: some View {
        ZStack(alignment: .leading) {
            NewsLine(news: news)
                .id(news.since)
                .transition(.asymmetric(
                    insertion: .offset(y: Theme.pillHeight), removal: .offset(y: -Theme.pillHeight)))
        }
    }
}

/// An agent that finished or needs the user: the icon and name of its session
/// and its title, in the colours of the row (white with a blue dot, or red). It
/// shakes a little once it is there, and one that needs the user does so
/// again every few seconds.
private struct NewsLine: View {
    let news: Rex.News
    @State private var shakes = 0

    /// `<session>: <title>`, the session in grey. Without a title the
    /// session alone, in the colour of the news.
    private var text: Text {
        let color = news.state == .needsYou ? Theme.red : Theme.text
        let session = news.checkout == "main" ? news.group : news.group + "/" + news.checkout
        guard !news.title.isEmpty else { return Text(session).foregroundStyle(color) }
        return Text("\(Text(session + ":").foregroundStyle(Theme.gray)) \(Text(news.title).foregroundStyle(color))")
    }

    var body: some View {
        HStack(spacing: 6) {
            ArtView(name: news.group)
                .keyframeAnimator(initialValue: 0.0, trigger: shakes) { art, angle in
                    art.rotationEffect(.degrees(angle))
                } keyframes: { _ in
                    KeyframeTrack { Self.shake(14) }
                }
            text
                .font(Theme.agentFont(13))
                .lineLimit(1)
            // Red says enough by itself.
            if news.state == .done { StatusMark(state: .done, height: 12) }
        }
        .keyframeAnimator(initialValue: 0.0, trigger: shakes) { line, x in
            line.offset(x: x)
        } keyframes: { _ in
            KeyframeTrack { Self.shake(3) }
        }
        .frame(height: Theme.pillHeight)
        .contentShape(Rectangle())
        .pointerTap { Rex.shared.focus(block: news.block) }
        .task {
            // Once it has come in.
            try? await Task.sleep(for: .seconds(0.45))
            while !Task.isCancelled {
                shakes += 1
                guard news.state == .needsYou else { return }
                try? await Task.sleep(for: .seconds(2.5))
            }
        }
    }

    /// From side to side, less each time, back to where it was.
    @KeyframeTrackContentBuilder<Double>
    private static func shake(_ far: Double) -> some KeyframeTrackContent<Double> {
        CubicKeyframe(-far, duration: 0.09)
        CubicKeyframe(far, duration: 0.12)
        CubicKeyframe(-far * 0.7, duration: 0.12)
        CubicKeyframe(far * 0.45, duration: 0.12)
        CubicKeyframe(-far * 0.2, duration: 0.12)
        CubicKeyframe(0, duration: 0.13)
    }
}

/// Working: three yellow dots stacked in a column, each in turn swelling a
/// little and settling back, top to bottom, then a short rest. Done: the
/// outer two slide into the middle one and fade, and it grows into a blue
/// dot. Needs you: the same in red, and it throbs. Core Animation drives
/// them: the render server runs them, so they cost the app nothing while
/// they run.
struct StatusMark: NSViewRepresentable {
    var state: Rex.State
    var height: CGFloat = 12

    func makeNSView(context: Context) -> StatusMarkView { StatusMarkView() }

    func updateNSView(_ view: StatusMarkView, context: Context) {
        view.set(state)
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
    private var state: Rex.State?
    private var placed = CGRect.zero

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        dots.forEach { layer?.addSublayer($0) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func set(_ state: Rex.State) {
        guard state != self.state else { return }
        let first = self.state == nil
        self.state = state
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
        let state = state ?? .working
        let single = state != .working
        let color = switch state {
        case .needsYou: Theme.red
        case .done: Theme.blue
        case .working: Theme.yellow
        case .quiet: Theme.muted
        }
        let dot = max((bounds.height / 4).rounded(.down), 2)
        let step = (bounds.height - dot) / 2
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        for (index, layer) in dots.enumerated() {
            let middle = index == 1
            let size = single && middle ? (state == .quiet ? 3 : Self.doneSize) : dot
            layer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            layer.cornerRadius = size / 2
            layer.transform = CATransform3DIdentity
            layer.position = single ? centre : CGPoint(x: centre.x, y: dot / 2 + CGFloat(index) * step)
            layer.backgroundColor = NSColor(color).cgColor
            layer.opacity = single ? (middle ? 1 : 0) : Self.rest
        }
    }

    private func pulse() {
        guard window != nil else { return }
        if state == .needsYou, dots[1].animation(forKey: "pulse") == nil {
            let throb = CABasicAnimation(keyPath: "transform.scale")
            throb.fromValue = 1
            throb.toValue = 1.5
            throb.duration = 0.7
            throb.autoreverses = true
            throb.repeatCount = .infinity
            throb.isRemovedOnCompletion = false
            throb.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dots[1].add(throb, forKey: "pulse")
        }
        guard state == .working else { return }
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
