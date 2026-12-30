import Foundation

/// Everything you are likely to tune that is not a colour or a view.
enum Config {
    // Bar geometry (points).
    /// Height of the bar on a display without a notch. With a notch the bar
    /// is as tall as the notch, and the pills end where the notch ends.
    static let barHeight: CGFloat = 32
    /// Extra window height under the pills, so the shadow of the text is not cut off.
    static let bottomMargin: CGFloat = 4
    static let edgePadding: CGFloat = 23
    /// Space between the two pills on a display without a notch.
    static let middleGap: CGFloat = 5
    /// Space kept free in the middle of a display with a notch.
    static let notchWidth: CGFloat = 200

    // Spaceman workspaces.
    static let spaceman = "/opt/homebrew/bin/spaceman"
    static let spacemanBundleID = "anomaly.spaceman"
    /// A workspace with more windows shows this many icons and a count of the rest.
    static let workspaceMaxIcons = 4
    /// Where Spaceman saves which workspace is in front and what is on each.
    static let spacemanState = NSHomeDirectory() + "/Library/Application Support/Spaceman/workspace-state.json"

    // Rex agents.
    static let rex = "/opt/homebrew/bin/rex"
    static let rexBundleID = "com.superlogical.rex"
    static let rexMaxGroups = 5
    /// Longest worktree name, tried in this order. The widget shows every
    /// name in full while that fits. When it does not, a repository is its
    /// art alone and the worktree names get these limits in turn.
    static let rexNameLimits = [Int.max, 16, 12, 8, 5]

    /// A session with more agents shows this many marks and a count of the rest.
    static let rexMaxMarks = 6
    /// How long the banner of an agent that finished, or needs you, stays.
    static let rexDoneSeconds = 5.0
    static let rexNeedsYouSeconds = 8.0

    // Status pill.
    static let tailscale = "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
    static let dockerSocket = NSHomeDirectory() + "/.docker/run/docker.sock"
    /// Name of the power assertion Vorssaint's Keep Awake holds while a session runs.
    static let keepAwakeAssertion = "Vorssaint: keep the Mac awake"
}
