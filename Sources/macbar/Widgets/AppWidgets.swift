import SwiftUI

/// Front app in the orange pill, with its window count when it has several.
struct FrontAppView: View {
    private let apps = Apps.shared

    var body: some View {
        if !apps.front.isEmpty {
            HStack(spacing: 6) {
                Text(apps.front)
                    .font(Theme.font(11.5, .bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 150)
                    .fixedSize()
                    .contentTransition(.interpolate)
                if apps.frontWindows >= 2 {
                    Text("\(apps.frontWindows)")
                        .font(Theme.font(10, .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .padding(.horizontal, 4.5)
                        .frame(height: 14)
                        .background(Capsule().fill(Theme.bg0.opacity(0.22)))
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .foregroundStyle(Theme.bg0)
            .pill(fill: Theme.orange)
            .animation(Theme.spring, value: apps.front)
            .animation(Theme.spring, value: apps.frontWindows)
        }
    }
}

/// Running apps in fixed numbered slots. Click or `macbar focus N` focuses slot N.
struct SlotsView: View {
    private let apps = Apps.shared

    var body: some View {
        HStack(spacing: Config.pillSpacing) {
            ForEach(Array(apps.slots.enumerated()), id: \.element) { index, app in
                let dimmed = app == apps.current
                HStack(spacing: 6) {
                    Text("\(index + 1)")
                        .font(Theme.font(9.5, .bold))
                        .monospacedDigit()
                        .foregroundStyle(dimmed ? Theme.faint : Theme.subtext)
                        .contentTransition(.numericText())
                        .frame(width: 14, height: 14)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.white.opacity(0.08)))
                    Text(app)
                        .font(Theme.font())
                        .foregroundStyle(dimmed ? Theme.muted : Theme.text)
                        .lineLimit(1)
                        .frame(maxWidth: 110)
                        .fixedSize()
                }
                .pill(padding: 6)
                .onTapGesture { apps.focus(slot: index + 1) }
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .animation(Theme.spring, value: apps.slots)
        .animation(.easeOut(duration: 0.2), value: apps.current)
    }
}
