import SwiftUI

/// Spaceman's workspaces, like the switcher Spaceman shows on a switch: one
/// cell for every workspace that holds a window, its number followed by the
/// icons of its windows (tiles in reading order, then floating windows). The
/// workspace in front sits in a chip with a white number and its icons in
/// full colour; the others have a grey number and dimmed icons. The number
/// is also the key that goes there (alt+number).
///
/// Click a cell to switch to that workspace, an icon to go to that window.
/// Nothing shows while Spaceman is not running.
struct WorkspaceView: View {
    private let spaceman = Spaceman.shared
    @Namespace private var chip

    var body: some View {
        if !spaceman.workspaces.isEmpty {
            HStack(spacing: 0) {
                HStack(spacing: 2) {
                    ForEach(spaceman.workspaces) { workspace in
                        cell(workspace)
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                // Without containers a line sets the workspaces apart from
                // the widget that follows, as far from one as from the other.
                if Theme.container == .none {
                    PillDivider().padding(.leading, 6)
                }
            }
            .pill()
        }
    }

    private func cell(_ workspace: Spaceman.Workspace) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let hidden = workspace.windows.count - Config.workspaceMaxIcons
        return HStack(spacing: 4) {
            Text(String(workspace.number))
                .font(Theme.font(12, .semibold).monospacedDigit())
                .foregroundStyle(workspace.active ? Theme.text : Theme.gray)
            if !workspace.windows.isEmpty {
                HStack(spacing: 1) {
                    ForEach(workspace.windows.prefix(Config.workspaceMaxIcons)) { window in
                        Image(nsImage: spaceman.icon(of: window))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 16, height: 16)
                            .pointerTap { spaceman.activate(workspace.number, window: window) }
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                    if hidden > 0 {
                        Text("+\(hidden)").font(Theme.font(10.5)).foregroundStyle(Theme.gray)
                    }
                }
                .saturation(workspace.active ? 1 : 0.35)
                .opacity(workspace.active ? 1 : 0.6)
            }
        }
        // Every cell has the chip's padding, so the row keeps its place
        // when the chip moves to another workspace.
        .padding(.horizontal, 6)
        .frame(height: 20)
        .background {
            if workspace.active {
                // The glass of the worktree chips, with a wash that shows on
                // a dark wallpaper too. One chip that slides between cells.
                shape.fill(.white.opacity(0.08))
                    .glassEffect(.clear, in: shape)
                    .matchedGeometryEffect(id: "active", in: chip)
            }
        }
        .frame(height: Theme.pillHeight)
        .pointerTap { spaceman.activate(workspace.number) }
    }
}
