import SwiftUI

/// The whole bar: one pill on each side of the notch, each running from the
/// notch to its edge of the screen.
///   left   the Rex agents. While option is held the numbered app slots
///          take their place.
///   right  services, memory and CPU, keyboard, volume, Wi-Fi, battery,
///          date and time
///
/// The pills sit at the bottom of the bar, level with the end of the notch.
///
/// To add a widget, write a SwiftUI view and put it in RexView's place or
/// inside RightView.
struct BarView: View {
    let geometry: BarGeometry
    private let modifiers = Modifiers.shared

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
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
            Color.clear
                .frame(width: geometry.notchWidth, height: 0)
            RightView()
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, Config.edgePadding)
        .padding(.bottom, Config.bottomMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .environment(\.colorScheme, .dark)
    }
}
