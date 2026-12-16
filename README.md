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

The presentations follow the iOS Dynamic Island, with sizes measured from it and scaled from its 37 pt camera to the notch:

- **Compact**: one activity grows the island into a capsule around the notch. The icon sits in the leading end, concentric with its curve; the trailing end holds text, a progress ring, a spinner, or a Now Playing waveform. Both sides are as wide as the wider one needs, snug against the notch.
- **Minimal**: with two activities, the one in front shrinks to its icon, attached to the leading side of the notch, and the other is pulled out into a detached circle (an oval for a waveform) on the trailing side.
- **Expanded**: on hover, on click, for 3 s on `alert=true`, or pinned with `island expand`. Laid out point for point like the iOS 26 Now Playing island: art or icon on the left, title and subtitle just under the notch, the value, waveform or spinner on the right, then a scrubber with the elapsed and remaining times when the activity has `elapsed` and `duration`, and a progress bar or, for Now Playing, previous / play-pause / next.

On a dark menu bar a thin key line, tinted like the activity, outlines the island as it does on iOS. Content leaves faster than it arrives, blurring and scaling with the shape's spring; once the springs settle the blur filters come off and hidden content leaves the render tree.

An alert brings its activity to the front, so the island expands on the activity that needs you. The island follows the display of the frontmost window; on a display without a notch it floats as a capsule below the top edge. The island never blocks the menu bar: when the pointer reaches the menus or status items it covers, it pulls back into the notch and returns once the pointer leaves. Hovering the notch itself expands it. `"showSecondary": false` hides the bubble altogether.

## Now Playing

Music and Spotify announce every play, pause and track change with a system notification, so Island shows the playing track at no cost while idle: the album art and a moving waveform in the art's most vivid color, which holds still when you pause and goes 5 minutes later. It sits behind your other activities (priority -1). Expanded, it shows the scrubber with elapsed and remaining times and offers previous, play/pause and next. The notification carries no art, so Island asks the player for it once per track (Spotify gives a URL, fetched once); the first time, macOS asks whether Island may control the player. The times and the scrubber run in the render server, so a playing track costs Island nothing per second. A click elsewhere opens the player. `"nowPlaying": false` turns it off.

## Claude Code

`island claude` reads a Claude Code hook's JSON on stdin and shows the session as a live activity: a spinner with the tool and what it touches while Claude works, an alert when it needs you, a check and "Done" when it is done. The activity names the repository, worktrees included, and disappears when the Claude process exits, so a crashed or killed session never leaves a spinner behind. It always exits 0 and prints nothing, so a closed Island costs the hook nothing but its 12 ms start.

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
