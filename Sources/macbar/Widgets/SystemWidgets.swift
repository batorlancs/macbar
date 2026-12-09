import AppKit
import SwiftUI

/// Tailscale, Docker, caffeinate and Keep Awake. Only the ones that are on
/// are shown.
///
/// Tailscale is its grid of nine dots, with one dot lit per active peer
/// (all nine for nine or more).
struct ServicesView: View {
    private let services = Services.shared

    /// Whether there is anything to show.
    static var hasAny: Bool {
        let services = Services.shared
        return services.tailscale || services.docker || services.caffeinate || services.keepAwake
    }

    var body: some View {
        HStack(spacing: 11) {
            if services.tailscale {
                PeerGrid(lit: services.tailscalePeers).transition(Self.appear)
            }
            if services.docker { light("shippingbox.fill", Theme.blue) }
            if services.caffeinate { light("cup.and.saucer.fill", Theme.yellow) }
            if services.keepAwake { light("moon.fill", Theme.red) }
        }
    }

    private static let appear = AnyTransition.scale(scale: 0.4).combined(with: .opacity)

    private func light(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(Theme.symbol)
            .foregroundStyle(color)
            .transition(Self.appear)
    }
}

/// Three by three dots; the first `lit` of them, row by row, are solid grey.
private struct PeerGrid: View {
    let lit: Int

    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { column in
                        Circle()
                            .fill(Theme.gray.opacity(row * 3 + column < lit ? 1 : 0.35))
                            .frame(width: 3.5, height: 3.5)
                    }
                }
            }
        }
        .animation(Theme.spring, value: lit)
    }
}

/// Keyboard layout, volume, Wi-Fi and battery, in the order
/// the system menu bar keeps them. Each part has its own click.
struct SystemGroupView: View {
    var body: some View {
        HStack(spacing: 12) {
            KeyboardView()
            VolumeView()
            WiFiView()
            BatteryView()
        }
    }
}

/// The input menu's badge: the layout's letters on a light rounded square
/// ("A" for ABC, else the language). Click: switch to the next layout.
struct KeyboardView: View {
    private let keyboard = Keyboard.shared

    var body: some View {
        Text(keyboard.badge)
            .font(.system(size: 10.5, weight: .heavy))
            .contentTransition(.numericText())
            .foregroundStyle(Theme.bg0)
            .padding(.horizontal, 3)
            .frame(minWidth: 18, minHeight: 15)
            .background(RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Theme.gray))
            .contentShape(Rectangle())
            .pointerTap { keyboard.selectNext() }
            .animation(Theme.spring, value: keyboard.badge)
    }
}

/// Volume: only the speaker, in the grey of an idle agent like the rest of the right side, whose waves follow the level. The number shows
/// for a moment whenever the volume changes. Click: Sound settings.
struct VolumeView: View {
    private let volume = Volume.shared
    @State private var showValue = false
    @State private var hide: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 4) {
            Image(
                systemName: volume.percent == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                variableValue: Double(volume.percent) / 100
            )
            .font(Theme.symbol)
            .foregroundStyle(Theme.gray)
            .contentTransition(.symbolEffect(.replace))
            if showValue {
                Text("\(volume.percent)")
                    .font(Theme.font())
                    .monospacedDigit()
                    .foregroundStyle(Theme.gray)
                    .contentTransition(.numericText())
                    .transition(.scale(scale: 0.4, anchor: .leading).combined(with: .opacity))
            }
        }
        .contentShape(Rectangle())
        .pointerTap { openSettings("com.apple.Sound-Settings.extension") }
        .animation(Theme.spring, value: showValue)
        .animation(Theme.spring, value: volume.percent)
        .onChange(of: volume.percent) {
            // Every change restarts the countdown; only the last one hides.
            showValue = true
            hide?.cancel()
            hide = Task {
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { showValue = false }
            }
        }
    }
}

/// Memory and CPU: a small symbol with a thin meter beside it that fills
/// from the bottom.
struct StatsView: View {
    private let stats = SystemStats.shared

    var body: some View {
        HStack(spacing: 9) {
            meter("memorychip", stats.memory)
            meter("cpu", stats.cpu)
        }
    }

    private func meter(_ symbol: String, _ percent: Int) -> some View {
        let height: CGFloat = 15
        return HStack(spacing: 3.5) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.gray)
            Capsule()
                .fill(Theme.gray.opacity(0.3))
                .frame(width: 3, height: height)
                .overlay(alignment: .bottom) {
                    Capsule()
                        .fill(Theme.gray)
                        .frame(height: max(3, height * CGFloat(min(percent, 100)) / 100))
                }
                .animation(Theme.spring, value: percent)
        }
    }
}

/// Everything right of the notch in one group that runs to the edge of the
/// screen, with its content at the far end: the services that are on,
/// memory and CPU, the system items and the clock.
struct RightView: View {
    var body: some View {
        HStack(spacing: 13) {
            Spacer(minLength: 0)
            if ServicesView.hasAny {
                ServicesView()
                PillDivider()
            }
            StatsView()
            PillDivider()
            SystemGroupView()
            PillDivider()
            ClockView()
        }
        .pill()
        .animation(Theme.spring, value: Services.shared.tailscale)
        .animation(Theme.spring, value: Services.shared.docker)
        .animation(Theme.spring, value: Services.shared.caffeinate)
        .animation(Theme.spring, value: Services.shared.keepAwake)
    }
}

/// Wi-Fi: the symbol alone says whether it carries a connection. Click: Wi-Fi settings.
struct WiFiView: View {
    var body: some View {
        let connected = WiFi.shared.connected
        Image(systemName: connected ? "wifi" : "wifi.slash")
            .font(Theme.symbol)
            .foregroundStyle(Theme.gray)
            .contentTransition(.symbolEffect(.replace))
            .animation(Theme.spring, value: connected)
            .contentShape(Rectangle())
            .pointerTap { openSettings("com.apple.wifi-settings-extension") }
    }
}

/// Battery as the system draws it, without a number: the grey part is the
/// charge, a bolt shows on power, red below 10%. Click: Battery settings.
struct BatteryView: View {
    private let battery = Battery.shared

    var body: some View {
        if let percent = battery.percent {
            let width: CGFloat = 26, height: CGFloat = 13
            let low = percent < 10 && !battery.onAC
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.gray.opacity(0.45))
                    Rectangle()
                        .fill(low ? Theme.red : Theme.gray)
                        .frame(width: max(2, width * CGFloat(percent) / 100))
                    if battery.onAC {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9, weight: .black))
                            .foregroundStyle(Theme.bg0)
                            .frame(width: width)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 3.8, style: .continuous))
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Theme.gray.opacity(0.45))
                    .frame(width: 1.5, height: 4.5)
            }
            .contentShape(Rectangle())
            .pointerTap { openSettings("com.apple.Battery-Settings.extension") }
            .animation(Theme.spring, value: percent)
            .animation(Theme.spring, value: battery.onAC)
        }
    }
}

/// Date and time, the date in the region's own order. Click: Calendar.
struct ClockView: View {
    private let clock = Clock.shared

    var body: some View {
        HStack(spacing: 7) {
            Text(clock.date)
                .font(Theme.font())
                .foregroundStyle(Theme.gray)
            Text(clock.time)
                .font(Theme.font(13.5, .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.gray)
                .contentTransition(.numericText())
                .animation(Theme.spring, value: clock.time)
        }
        .contentShape(Rectangle())
        .pointerTap {
            Task { await Shell.run("/usr/bin/open", ["-b", "com.apple.iCal"]) }
        }
    }
}

@MainActor
private func openSettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
}
