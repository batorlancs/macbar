import SwiftUI

/// The whole bar: one pill on each side of the notch, each running from the
/// notch to its edge of the screen.
///   left   Spaceman's workspaces, then the Rex agents
///   right  services, memory and CPU, keyboard, volume, Wi-Fi, battery,
///          date and time
///
/// The pills sit at the bottom of the bar, level with the end of the notch.
///
/// To add a widget, write a SwiftUI view and put it next to RexView or
/// inside RightView.
struct BarView: View {
    let geometry: BarGeometry

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            HStack(spacing: Theme.container == .none ? 0 : Config.pillSpacing) {
                WorkspaceView()
                RexView()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Theme.spring, value: Spaceman.shared.workspaces)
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
