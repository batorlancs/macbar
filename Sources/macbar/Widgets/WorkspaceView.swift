import SwiftUI

/// Spaceman's workspaces as a row of numbers: one for every workspace that
/// holds a window, the one in front in white and the others in the grey of
/// an idle agent. Each number is also the key that goes there (alt+number).
///
/// Click a number to switch to that workspace. Nothing shows while Spaceman
/// is not running.
struct WorkspaceView: View {
    private let spaceman = Spaceman.shared

    var body: some View {
        if !spaceman.workspaces.isEmpty {
            HStack(spacing: 0) {
                ForEach(spaceman.workspaces) { workspace in
                    Text(String(workspace.number))
                        .font(Theme.font(13, workspace.active ? .semibold : .medium).monospacedDigit())
                        .foregroundStyle(workspace.active ? Theme.text : Theme.gray)
                        // As wide for a bold digit as for a regular one, so
                        // the row keeps its place when the workspace changes.
                        .frame(minWidth: 17)
                        .frame(height: Theme.pillHeight)
                        .pointerTap { spaceman.activate(workspace.number) }
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
                // Without containers a line sets the numbers apart from the
                // widget that follows, as far from one as from the other.
                if Theme.container == .none {
                    PillDivider().padding(.leading, 7)
                }
            }
            .pill()
        }
    }
}
