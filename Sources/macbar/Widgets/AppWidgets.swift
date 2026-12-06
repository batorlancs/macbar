import SwiftUI

/// Running apps in fixed numbered slots, shown while option is held.
/// Click or `macbar focus N` focuses slot N.
struct SlotsView: View {
    private let apps = Apps.shared

    var body: some View {
        HStack(spacing: Config.pillSpacing) {
            ForEach(Array(apps.slots.enumerated()), id: \.element) { index, app in
                let dimmed = app == apps.current
                HStack(spacing: 6) {
                    Text("\(index + 1)")
                        .font(Theme.font(10.5, .bold))
                        .monospacedDigit()
                        .foregroundStyle(dimmed ? Theme.faint : Theme.subtext)
                        .contentTransition(.numericText())
                        .frame(width: 17, height: 17)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.white.opacity(0.08)))
                    Text(app)
                        .font(Theme.font())
                        .foregroundStyle(dimmed ? Theme.muted : Theme.text)
                        .lineLimit(1)
                        .frame(maxWidth: 110)
                        .fixedSize()
                }
                .pill(padding: 6)
                .pointerTap { apps.focus(slot: index + 1) }
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .animation(Theme.spring, value: apps.slots)
        .animation(.easeOut(duration: 0.2), value: apps.current)
    }
}
