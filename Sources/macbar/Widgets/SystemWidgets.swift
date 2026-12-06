import AppKit
import SwiftUI

/// Tailscale (with its active peer count), Docker, caffeinate and Keep Awake
/// in one pill. Each symbol is coloured while its service runs, muted otherwise.
struct ServicesView: View {
    private let services = Services.shared

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                light("circle.grid.3x3.fill", on: services.tailscale, color: .white)
                if services.tailscale {
                    Text("\(services.tailscalePeers)")
                        .font(Theme.font())
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            light("shippingbox.fill", on: services.docker, color: Theme.blue)
            light("cup.and.saucer.fill", on: services.caffeinate, color: Theme.yellow)
            light("moon.fill", on: services.keepAwake, color: Theme.red)
        }
        .pill()
        .animation(Theme.spring, value: services.tailscale)
        .animation(Theme.spring, value: services.tailscalePeers)
    }

    private func light(_ symbol: String, on: Bool, color: Color) -> some View {
        Image(systemName: symbol)
            .font(Theme.symbol)
            .foregroundStyle(on ? color : Theme.muted)
            .symbolEffect(.bounce, value: on)
            .animation(.easeOut(duration: 0.25), value: on)
    }
}

/// Keyboard layout, volume, Wi-Fi and battery in one pill, in the order
/// the system menu bar keeps them. Each part has its own click.
struct SystemGroupView: View {
    var body: some View {
        HStack(spacing: 11) {
            KeyboardView()
            VolumeView()
            WiFiView()
            BatteryView()
        }
        .pill()
    }
}

/// The input menu's badge: the layout's letters on a light rounded square
/// ("A" for ABC, else the language). Click: switch to the next layout.
struct KeyboardView: View {
    private let keyboard = Keyboard.shared

    var body: some View {
        Text(keyboard.badge)
            .font(.system(size: 9.5, weight: .heavy))
            .contentTransition(.numericText())
            .foregroundStyle(Theme.bg0)
            .padding(.horizontal, 3)
            .frame(minWidth: 16, minHeight: 13)
            .background(RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Theme.text))
            .contentShape(Rectangle())
            .onTapGesture { keyboard.selectNext() }
            .animation(Theme.spring, value: keyboard.badge)
    }
}

/// Volume: only the speaker, white like the system's, whose waves follow the level. The number shows
/// for a moment whenever the volume changes. Click: Sound settings.
struct VolumeView: View {
    private let volume = Volume.shared
    @State private var showValue = false
    @State private var seen: Int?

    var body: some View {
        HStack(spacing: 4) {
            Image(
                systemName: volume.percent == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                variableValue: Double(volume.percent) / 100
            )
            .font(Theme.symbol)
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            if showValue {
                Text("\(volume.percent)")
                    .font(Theme.font())
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText())
                    .transition(.scale(scale: 0.4, anchor: .leading).combined(with: .opacity))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { openSettings("com.apple.Sound-Settings.extension") }
        .animation(Theme.spring, value: showValue)
        .animation(Theme.spring, value: volume.percent)
        .task(id: volume.percent) {
            defer { seen = volume.percent }
            guard seen != nil, seen != volume.percent else { return }
            showValue = true
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { showValue = false }
        }
    }
}

/// Memory and CPU, each in its own square: the symbol fills the square and
/// a level bar runs along its bottom edge. Hover for the number.
struct StatsView: View {
    private let stats = SystemStats.shared

    var body: some View {
        gauge("memorychip", stats.memory).help("Memory \(stats.memory)%")
        gauge("cpu", stats.cpu).help("CPU \(stats.cpu)%")
    }

    private func gauge(_ symbol: String, _ percent: Int) -> some View {
        let side = Theme.pillHeight, bar: CGFloat = 3
        return Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: side, height: side - bar)
            .padding(.bottom, bar)
            .overlay(alignment: .bottomLeading) {
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.14))
                    Rectangle().fill(.white).frame(width: side * CGFloat(min(percent, 100)) / 100)
                }
                .frame(width: side, height: bar)
            }
            // Clip the bar to the pill's corners before the glass goes behind it.
            .clipShape(RoundedRectangle(cornerRadius: Theme.pillRadius, style: .continuous))
            .pill(padding: 0)
            .animation(Theme.spring, value: percent)
    }
}

/// Wi-Fi: the symbol alone says whether it carries a connection. Click: Wi-Fi settings.
struct WiFiView: View {
    var body: some View {
        let connected = WiFi.shared.connected
        Image(systemName: connected ? "wifi" : "wifi.slash")
            .font(Theme.symbol)
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .animation(Theme.spring, value: connected)
            .contentShape(Rectangle())
            .onTapGesture { openSettings("com.apple.wifi-settings-extension") }
    }
}

/// Battery as the system draws it, without a number: the white part is the
/// charge, a bolt shows on power, red below 10%. Click: Battery settings.
struct BatteryView: View {
    private let battery = Battery.shared

    var body: some View {
        if let percent = battery.percent {
            let width: CGFloat = 24, height: CGFloat = 12
            let low = percent < 10 && !battery.onAC
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.38))
                    Rectangle()
                        .fill(low ? Theme.red : .white)
                        .frame(width: max(2, width * CGFloat(percent) / 100))
                    if battery.onAC {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8.5, weight: .black))
                            .foregroundStyle(Theme.bg0)
                            .frame(width: width)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 3.8, style: .continuous))
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(.white.opacity(0.38))
                    .frame(width: 1.5, height: 4.5)
            }
            .contentShape(Rectangle())
            .help("\(percent)%")
            .onTapGesture { openSettings("com.apple.Battery-Settings.extension") }
            .animation(Theme.spring, value: percent)
            .animation(Theme.spring, value: battery.onAC)
        }
    }
}

/// Date and time in one pill, the date in the region's own order. Click: Calendar.
struct ClockView: View {
    private let clock = Clock.shared

    var body: some View {
        HStack(spacing: 7) {
            Text(clock.date)
                .font(Theme.font())
                .foregroundStyle(.white.opacity(0.8))
            Text(clock.time)
                .font(Theme.font(12.5, .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .animation(Theme.spring, value: clock.time)
        }
        .pill(bright: true)
        .onTapGesture {
            Task { await Shell.run("/usr/bin/open", ["-b", "com.apple.iCal"]) }
        }
    }
}

@MainActor
private func openSettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
}
