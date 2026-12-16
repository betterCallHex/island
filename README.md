# Island

A Dynamic Island for the Mac notch, driven by anything that can run a shell command.

![Compact, two activities, expanded, and an alert](docs/preview.png)

AppKit and Core Animation only: no SwiftUI, no timers, no polling. Spring animations are handed to the window server's render process, so the app itself does no work per frame.

| Measured on MacBook Air M4, macOS 27 | |
| --- | --- |
| Binary | 367 KB |
| Memory (`footprint`) | 12 MB |
| CPU over 10 s at rest | 0.00 s |
| CPU for 200 live updates + 20 expand/collapse morphs | 0.05 s |

## Install

```sh
make install   # builds Island.app into ~/Applications, links ~/.local/bin/island, launches it
```

To start it at login, add Island.app under System Settings → General → Login Items.

## Use

```sh
island show id=build icon=hammer.fill tint=orange title=Building subtitle=release trailing=42% progress=0.42
island show id=build progress=1 trailing=Done ttl=3 alert=true
island help
```

The presentations follow iOS Live Activities:

- **Compact**: the island grows out of the notch, icon on the left, text, progress ring or spinner on the right.
- **Minimal**: a second activity splits off as a detached bubble.
- **Expanded**: on hover, on click, for 3 s on `alert=true`, or pinned with `island expand`.

On a display without a notch the island floats as a capsule below the top edge.

## Agents

`examples/claude-code.sh` turns Claude Code hooks into a live activity: a spinner while it works, the tool it is running, an alert when it needs you, a check when it is done. Add to `~/.claude/settings.json`, with the script's absolute path:

```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "/path/to/examples/claude-code.sh start" }] }],
    "PreToolUse": [{ "matcher": "*", "hooks": [{ "type": "command", "command": "/path/to/examples/claude-code.sh tool" }] }],
    "Notification": [{ "hooks": [{ "type": "command", "command": "/path/to/examples/claude-code.sh attention" }] }],
    "Stop": [{ "hooks": [{ "type": "command", "command": "/path/to/examples/claude-code.sh stop" }] }],
    "SessionEnd": [{ "hooks": [{ "type": "command", "command": "/path/to/examples/claude-code.sh end" }] }]
  }
}
```

Any other tool talks to the same socket: `island <op> key=value…`, or newline-delimited JSON piped into `island -`.

## Config

`~/.config/island/config.json` takes any subset of the keys in [`Config.swift`](Sources/IslandKit/Config.swift) (sizes, corner radii, spring response and damping, hover delay, haptics). Apply with `island reload`.
