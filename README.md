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

Island does not add itself to your login items. To start it at login, add `~/Applications/Island.app` under System Settings → General → Login Items.

## Use

```sh
island show id=build icon=hammer.fill tint=orange title=Building subtitle=release trailing=42% progress=0.42
island show id=build progress=1 trailing=Done ttl=3 alert=true
island help
```

The presentations follow iOS Live Activities and Apple's Live Activity specifications:

- **Compact**: one activity grows the island into a capsule around the notch, icon on the leading side, text, progress ring or spinner on the trailing side, both concentric with the rounded ends.
- **Minimal**: with two activities, the one in front shrinks to its icon, attached to the leading side of the notch, and the other is pulled out into a detached bubble on the trailing side.
- **Expanded**: on hover, on click, for 3 s on `alert=true`, or pinned with `island expand`. The icon and the trailing value wrap around the camera, the title and subtitle sit below it, and the progress bar runs along the bottom. It is at least 84 pt tall, with corners concentric to the display (44 pt).

Content leaves faster than it arrives, blurring and scaling with the shape's spring, so a morph never reads as a double exposure. Once the springs settle, the blur filters come off and hidden content is taken out of the layer tree, so a settled island, spinner included, composites as plain layers.

An alert brings its activity to the front, so the island expands on the activity that needs you. The island follows the display of the frontmost window; on a display without a notch it floats as a capsule below the top edge. The island never blocks the menu bar: when the pointer reaches the menus or status items it covers, it pulls back into the notch and returns once the pointer leaves. Hovering the notch itself expands it. `"showSecondary": false` hides the bubble altogether.

## Now Playing

Music and Spotify announce every track change with a system notification, so Island shows the playing track at no cost while idle. It sits behind your other activities (priority -1), shows a pause icon for 5 minutes after you pause, and a click opens the player. `"nowPlaying": false` turns it off.

## Claude Code

`island claude` reads a Claude Code hook's JSON on stdin and shows the session as a live activity: a spinner with the tool and what it touches while Claude works, an alert when it needs you, a check when it is done. The activity names the repository, worktrees included, and disappears when the Claude process exits, so a crashed or killed session never leaves a spinner behind. It always exits 0 and prints nothing, so a closed Island costs the hook nothing but its 12 ms start.

```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "~/.local/bin/island claude", "async": true }] }],
    "PreToolUse": [{ "matcher": "*", "hooks": [{ "type": "command", "command": "~/.local/bin/island claude", "timeout": 2 }] }],
    "Notification": [{ "hooks": [{ "type": "command", "command": "~/.local/bin/island claude", "async": true }] }],
    "Stop": [{ "hooks": [{ "type": "command", "command": "~/.local/bin/island claude", "async": true }] }],
    "StopFailure": [{ "hooks": [{ "type": "command", "command": "~/.local/bin/island claude", "async": true }] }],
    "Interrupt": [{ "hooks": [{ "type": "command", "command": "~/.local/bin/island claude", "async": true }] }],
    "SessionEnd": [{ "hooks": [{ "type": "command", "command": "~/.local/bin/island claude", "async": true }] }]
  }
}
```

`PreToolUse` runs in step with Claude so a late tool update can never land after `Stop` and restart the spinner.

Any other tool talks to the same socket: `island <op> key=value…`, or newline-delimited JSON piped into `island -`. Pass `pid=<process>` to tie an activity to a process's lifetime.

## Config

`~/.config/island/config.json` takes any subset of the keys in [`Config.swift`](Sources/IslandKit/Config.swift) (sizes, corner radii, spring response and damping, hover delay, haptics, `showSecondary`, `followActiveScreen`, `nowPlaying`). Apply with `island reload`.
