import SwiftUI

/// The whole bar. Three layers share the width:
///   left    front app, numbered app slots
///   centre  Rex agents up to the notch, services and keyboard after it
///   right   volume, memory and CPU, Wi-Fi, battery, date and time
///
/// The pills sit at the bottom of the bar, level with the end of the notch.
///
/// To add a widget, write a SwiftUI view and put it in one of the stacks.
struct BarView: View {
    let geometry: BarGeometry

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: Config.pillSpacing) {
                FrontAppView()
                SlotsView()
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: 0) {
                RexView()
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Color.clear
                    .frame(width: geometry.notchWidth, height: 0)
                HStack(spacing: Config.pillSpacing) {
                    ServicesView()
                    KeyboardView()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: Config.pillSpacing) {
                Spacer(minLength: 0)
                VolumeView()
                StatsView()
                WiFiView()
                BatteryView()
                ClockView()
            }
        }
        .padding(.horizontal, Config.edgePadding)
        .padding(.bottom, Config.bottomMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .environment(\.colorScheme, .dark)
    }
}
