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
            .pill(padding: 6)
            .onTapGesture { keyboard.selectNext() }
            .animation(Theme.spring, value: keyboard.badge)
    }
}

/// Volume: only the speaker, whose waves follow the level. The number shows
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
            .foregroundStyle(volume.percent == 0 ? Theme.muted : Theme.blue)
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
        .pill()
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

/// Memory and CPU share a pill, each as a symbol with a level bar under it.
/// Hover for the numbers.
struct StatsView: View {
    private let stats = SystemStats.shared

    var body: some View {
        HStack(spacing: 9) {
            gauge("memorychip", Theme.orange, stats.memory)
            gauge("cpu", Theme.violet, stats.cpu)
        }
        .pill()
        .help("Memory \(stats.memory)%  CPU \(stats.cpu)%")
    }

    private func gauge(_ symbol: String, _ color: Color, _ percent: Int) -> some View {
        let width: CGFloat = 18
        return VStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(color)
            Capsule()
                .fill(.white.opacity(0.14))
                .frame(width: width, height: 2.5)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(color)
                        .frame(width: max(2.5, width * CGFloat(min(percent, 100)) / 100))
                }
                .animation(Theme.spring, value: percent)
        }
    }
}

/// Wi-Fi: the symbol alone says whether it carries a connection. Click: Wi-Fi settings.
struct WiFiView: View {
    var body: some View {
        let connected = WiFi.shared.connected
        Image(systemName: connected ? "wifi" : "wifi.slash")
            .font(Theme.symbol)
            .foregroundStyle(connected ? Theme.aqua : Theme.muted)
            .contentTransition(.symbolEffect(.replace))
            .animation(Theme.spring, value: connected)
            .pill()
            .onTapGesture { openSettings("com.apple.wifi-settings-extension") }
    }
}

/// Battery without a number: the fill follows the charge and takes its
/// colour from it, a bolt shows on power. Click: Battery settings.
struct BatteryView: View {
    private let battery = Battery.shared

    var body: some View {
        if let percent = battery.percent {
            let width: CGFloat = 21, height: CGFloat = 10.5, inset: CGFloat = 2
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3.2, style: .continuous)
                        .strokeBorder(Theme.subtext.opacity(0.7), lineWidth: 1)
                    RoundedRectangle(cornerRadius: 1.6, style: .continuous)
                        .fill(color(percent))
                        .frame(width: max(2, (width - inset * 2) * CGFloat(percent) / 100))
                        .padding(inset)
                    if battery.onAC {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8, weight: .black))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.9), radius: 0.6)
                            .frame(width: width)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: width, height: height)
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Theme.subtext.opacity(0.7))
                    .frame(width: 1.5, height: 4)
            }
            .pill()
            .help("\(percent)%")
            .onTapGesture { openSettings("com.apple.Battery-Settings.extension") }
            .animation(Theme.spring, value: percent)
            .animation(Theme.spring, value: battery.onAC)
        }
    }

    private func color(_ percent: Int) -> Color {
        if battery.onAC { return Theme.yellow }
        switch percent {
        case 80...: return Theme.green
        case 70...: return Theme.yellow
        case 40...: return Theme.orange
        case 10...: return Theme.red
        default: return Theme.brightRed
        }
    }
}

/// The date in the region's own order. Click: Calendar.
struct DateView: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "calendar")
                .font(Theme.symbol)
                .foregroundStyle(Theme.red)
            Text(Clock.shared.date)
                .font(Theme.font())
                .foregroundStyle(Theme.text)
        }
        .pill()
        .onTapGesture {
            Task { await Shell.run("/usr/bin/open", ["-b", "com.apple.iCal"]) }
        }
    }
}

struct TimeView: View {
    var body: some View {
        Text(Clock.shared.time)
            .font(Theme.font(12, .bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .contentTransition(.numericText())
            .animation(Theme.spring, value: Clock.shared.time)
            .pill(fill: Theme.blue.opacity(0.4))
    }
}

@MainActor
private func openSettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
}
