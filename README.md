# macbar

A native menu bar replacement written in Swift and SwiftUI. Every widget is a SwiftUI view fed by
an observable data source, so anything SwiftUI or AppKit can draw can go in the bar.

## Run

```sh
./run                      # build (release) and start or restart the bar
.build/release/macbar quit
```

Logs go to `/tmp/macbar.log`. The bar sits where sketchybar does, so hide that one while macbar
runs: `sketchybar --bar hidden=on` (and `hidden=off` to get it back).

Without Xcode, `./run` builds against the macOS 26 SDK of the Command Line Tools: in the macOS 27
SDK `@State` is a macro whose compiler plugin only ships with Xcode.

## Commands

A running bar takes commands from the same binary:

```sh
macbar focus 2          # focus the app in slot 2 (for Karabiner's option+N)
macbar trigger windows  # recount windows now
macbar trigger rex      # reload Rex agents now
```

## Layout

| Path | What |
|---|---|
| `Sources/macbar/main.swift` | CLI, the panel, command handling |
| `Sources/macbar/Config.swift` | sizes, app lists, paths, limits |
| `Sources/macbar/Theme.swift` | palette, fonts, `.pill()` |
| `Sources/macbar/Pointer.swift` | hover and clicks for the bar |
| `Sources/macbar/Data/` | data sources (`@Observable`, one shared instance each) |
| `Sources/macbar/Widgets/` | the views; `BarView.swift` arranges them |

To add a widget: write a view, read a data source in its `body`, and put it inside `RightView`
(the pill right of the notch), or end it with `.pill()` for a pill of its own in `BarView`.

Hover and clicks: use `.pointerHover { inside in }` and `.pointerTap { }`, not SwiftUI's
`onHover` and `onTapGesture`. The system keeps an invisible window over the top of the screen for
the hidden menu bar, and it takes every pointer event there, so the bar watches the pointer
system-wide instead (`Pointer.swift`). Tooltips (`.help`) do not work for the same reason.

The palette defaults to the dotfiles' `colors.toml`. `~/.config/macbar/colors.toml` with the same
`token = "#rrggbb"` lines overrides it at startup.

## Data sources

Pushed by the system: front app, keyboard layout, volume, battery, Wi-Fi, clock, Rex agents (a
`rex do --all` listener that never starts a Rex server). Polled: CPU and memory (3s, read from the
kernel), window counts (5s, plus every app switch; exact while the window-rules agent runs),
Tailscale and Docker (10s), caffeinate and Keep Awake (5s).
