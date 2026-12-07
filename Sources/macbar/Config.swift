import Foundation

/// Everything you are likely to tune that is not a colour or a view.
enum Config {
    // Bar geometry (points).
    /// Height of the bar on a display without a notch. With a notch the bar
    /// is as tall as the notch, and the pills end where the notch ends.
    static let barHeight: CGFloat = 32
    /// Extra window height under the pills, so their glass edge is not cut off.
    static let bottomMargin: CGFloat = 4
    static let edgePadding: CGFloat = 23
    static let pillSpacing: CGFloat = 5
    /// Space kept free in the middle of a display with a notch.
    static let notchWidth: CGFloat = 200

    // Numbered app slots.
    static let maxSlots = 4
    /// Apps that have their own shortcut and never take a slot.
    static let hiddenApps: Set<String> = [
        "Ghostty", "Helium", "Microsoft Teams", "Microsoft Outlook", "Mail", "YouTube Music",
        "Quiet Mail", "Rex",
    ]
    /// System processes that briefly take focus (permission prompts, login window).
    static let ignoredApps: Set<String> = [
        "universalAccessAuthWarn", "loginwindow", "SecurityAgent", "UserNotificationCenter",
        "CoreServicesUIAgent", "ScreenSaverEngine",
    ]

    // Rex agents.
    static let rex = "/opt/homebrew/bin/rex"
    static let rexBundleID = "com.superlogical.rex"
    static let rexMaxGroups = 5
    /// Longest repository or worktree name, tried in this order. The widget
    /// shows every name in full while that fits. When it does not, idle
    /// worktrees shrink to dots and the names left get these limits in turn.
    static let rexNameLimits = [Int.max, 16, 12, 8, 5]

    // Status pill.
    static let tailscale = "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
    static let dockerSocket = NSHomeDirectory() + "/.docker/run/docker.sock"
    /// Name of the power assertion Vorssaint's Keep Awake holds while a session runs.
    static let keepAwakeAssertion = "Vorssaint: keep the Mac awake"

    /// Exact window counts written by the window-rules agent.
    static let windowCountsFile = stateHome + "/window-rules/counts.tsv"
    static let slotsFile = stateHome + "/macbar/slots"
    static let sketchybarSlotsFile = stateHome + "/sketchybar/recent_apps"

    private static let stateHome =
        ProcessInfo.processInfo.environment["XDG_STATE_HOME"] ?? NSHomeDirectory() + "/.local/state"
}
