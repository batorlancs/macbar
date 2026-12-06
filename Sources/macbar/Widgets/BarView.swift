import SwiftUI

/// The whole bar. Three layers share the width:
///   left    front app, numbered app slots
///   centre  Rex agents up to the notch, services and keyboard after it
///   right   volume, memory and CPU, Wi-Fi, battery, date, time
///
/// To add a widget, write a SwiftUI view and put it in one of the stacks.
struct BarView: View {
    let geometry: BarGeometry

    var body: some View {
        ZStack {
            HStack(spacing: Config.pillSpacing) {
                FrontAppView()
                SlotsView()
                Spacer(minLength: 0)
            }
            HStack(spacing: 0) {
                RexView()
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Color.clear
                    .frame(width: geometry.notchWidth)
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
                DateView()
                TimeView()
            }
        }
        .padding(.horizontal, Config.edgePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }
}
