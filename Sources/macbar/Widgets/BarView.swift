import SwiftUI

/// The whole bar. Two layers share the width:
///   centre  left of the notch: the front app, then the Rex agents filling
///           the space up to the notch. While option is held the numbered
///           app slots take the agents' place. Right of the notch: services.
///   right   memory, CPU, then keyboard, volume, Wi-Fi, battery, date and time
///
/// The pills sit at the bottom of the bar, level with the end of the notch.
///
/// To add a widget, write a SwiftUI view and put it in one of the stacks.
struct BarView: View {
    let geometry: BarGeometry
    private let modifiers = Modifiers.shared

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(alignment: .bottom, spacing: 0) {
                HStack(spacing: Config.pillSpacing) {
                    FrontAppView()
                    ZStack(alignment: .leading) {
                        if modifiers.optionHeld {
                            SlotsView()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .transition(.blurReplace)
                        } else {
                            RexView()
                                .transition(.blurReplace)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(.spring(duration: 0.3, bounce: 0.15), value: modifiers.optionHeld)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear
                    .frame(width: geometry.notchWidth, height: 0)
                ServicesView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: Config.pillSpacing) {
                Spacer(minLength: 0)
                StatsView()
                SystemGroupView()
                ClockView()
            }
        }
        .padding(.horizontal, Config.edgePadding)
        .padding(.bottom, Config.bottomMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .environment(\.colorScheme, .dark)
    }
}
