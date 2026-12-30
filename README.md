# macbar

A native menu bar replacement written in Swift and SwiftUI. Every widget is a SwiftUI view fed by
an observable data source, so anything SwiftUI or AppKit can draw can go in the bar.

## Run

```sh
./run                      # build (release), install as ~/.local/bin/macbar, restart the bar
```

The bar starts at login and is kept alive by the `com.gergelybator.macbar` LaunchAgent, which
lives in the dotfiles; `./run` restarts it through launchd. Logs go to `/tmp/macbar.log`.
macbar wants Accessibility permission (System Settings > Privacy & Security > Accessibility) to
read the title of Rex's window; the grant is tied to the binary, so switch it off and on again
after a rebuild.

Without Xcode, `./run` builds against the macOS 26 SDK of the Command Line Tools: in the macOS 27
SDK `@State` is a macro whose compiler plugin only ships with Xcode.

## Commands

A running bar takes commands from the same binary:

```sh
macbar trigger rex      # reload Rex agents now
macbar demo             # play made-up agents through every state (34 seconds)
macbar quit             # stop the running bar
```

## Layout

| Path | What |
|---|---|
| `Sources/macbar/main.swift` | CLI, the panel, command handling |
| `Sources/macbar/Config.swift` | sizes, paths, limits |
| `Sources/macbar/Theme.swift` | palette, fonts, `.pill()` |
| `Sources/macbar/Pointer.swift` | clicks for the bar |
| `Sources/macbar/Data/` | data sources (`@Observable`, one shared instance each) |
| `Sources/macbar/Widgets/` | the views; `BarView.swift` arranges them |

To add a widget: write a view, read a data source in its `body`, and put it inside `RightView`
(the pill right of the notch), or end it with `.pill()` for a pill of its own in `BarView`.

Clicks: use `.pointerTap { }`, not SwiftUI's `onTapGesture`. The system keeps an invisible window
over the top of the screen for the hidden menu bar, and it takes every pointer event there, so the
bar watches clicks system-wide instead (`Pointer.swift`). `onHover` and tooltips (`.help`) do not
work for the same reason.

Keep `.contentTransition(.numericText())` away from text that changes all the time: the system's
font cache keeps every size the digits roll through, which made the bar grow by about 50 MB an hour.

The palette defaults to the dotfiles' `colors.toml`. `~/.config/macbar/colors.toml` with the same
`token = "#rrggbb"` lines overrides it at startup.

## Data sources

Pushed by the system: keyboard layout, volume, battery, Wi-Fi, clock, Rex agents (a
`rex do --all` listener that never starts a Rex server), Spaceman's workspaces (a watch on its
`workspace-state.json`, which it replaces on every switch). Polled: CPU and memory (3s, read from
the kernel), Tailscale (30s, its command line program), Docker (10s, a ping on its socket),
caffeinate and Keep Awake (5s, the system's list of power assertions).

A Rex session has its art before its name: a picture of sixteen by sixteen pixels from
`~/.config/rex/art/<name>.art`, or the two letters of a name that has no file, in a colour the
name picks. When the names do not fit before the notch, the art stands alone, with the mark of
the session's state after it. The files are text, one letter a pixel (`Data/Art.swift` has the
letters; pick's README has the whole format, and pick shows the same files); mine are in the
dotfiles, and the bar sees a new one within ten seconds.

The sessions stand in the order of Rex's sidebar, and moving one there moves it here. A repository
stands where the first of its sessions does, with its worktrees after it in their order.

After the name comes a mark for every agent of the session, in the order of its panes: pulsing
yellow is working, blue is done and not looked at, red needs you. Idle agents, and done
ones you have looked at, are not shown. When an agent finishes or needs you, its session's icon and
name and its title push the row of agents up for a few seconds and shake a little, white when it is done and red
when it needs you; several wait for their turn, and there is none for the agent that is in front
of you. A click on a mark or the title goes to that agent's pane.

The bar writes the state of every agent, as it shows it, to `~/Library/Caches/macbar/agents.json`
at every load, every ten seconds or sooner but not during `macbar demo`: Rex's own words by block, but a done agent you have
looked at is `idle`. vein takes its states from there.

The workspaces file is Spaceman's own, not a documented format: the workspace cells at the left
of the bar (number and window icons) go away when `Data/Spaceman.swift` can no longer read it.
