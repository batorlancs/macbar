import SwiftUI

/// Spaceman's workspaces: one dark capsule with the number of every workspace
/// that holds a window. The one in front is a lighter segment that opens to
/// show the icons of its windows (tiles in reading order, then floating
/// windows); the others are a grey number alone. The capsule keeps them apart
/// from the Rex agents, which sit straight on the wallpaper. The number is
/// also the key that goes there (alt+number).
///
/// Click a number to switch to that workspace, an icon to go to that window.
/// Nothing shows while Spaceman is not running.
struct WorkspaceView: View {
    private let spaceman = Spaceman.shared
    @Namespace private var segment

    var body: some View {
        if !spaceman.workspaces.isEmpty {
            HStack(spacing: 0) {
                ForEach(spaceman.workspaces) { workspace in
                    cell(workspace)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 2)
            .background {
                Capsule()
                    .fill(.white.opacity(0.07))
                    .strokeBorder(.white.opacity(0.09), lineWidth: 0.5)
                    .frame(height: 22)
            }
            .pill()
            // The gap to the agents, in place of a divider.
            .padding(.trailing, 6)
        }
    }

    private func cell(_ workspace: Spaceman.Workspace) -> some View {
        let hidden = workspace.windows.count - Config.workspaceMaxIcons
        return HStack(spacing: 5) {
            Text(String(workspace.number))
                .font(Theme.font(11.5, .semibold).monospacedDigit())
                .foregroundStyle(workspace.active ? Theme.text : Theme.gray)
            if workspace.active, !workspace.windows.isEmpty {
                HStack(spacing: 2) {
                    ForEach(workspace.windows.prefix(Config.workspaceMaxIcons)) { window in
                        Image(nsImage: spaceman.icon(of: window))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 14, height: 14)
                            .pointerTap { spaceman.activate(workspace.number, window: window) }
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                    if hidden > 0 {
                        Text("+\(hidden)").font(Theme.font(10.5)).foregroundStyle(Theme.gray)
                    }
                }
                .transition(.scale(scale: 0.5, anchor: .leading).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 18)
        .background {
            if workspace.active {
                // One segment that slides between the numbers.
                Capsule().fill(.white.opacity(0.14))
                    .matchedGeometryEffect(id: "active", in: segment)
            }
        }
        .frame(height: Theme.pillHeight)
        .contentShape(Rectangle())
        .pointerTap { spaceman.activate(workspace.number) }
    }
}
