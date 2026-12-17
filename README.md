# Island

A Dynamic Island for the Mac notch, driven by anything that can run a shell command.

![Compact, three activities, expanded, and an alert](docs/preview.png)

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

The compact island follows the iOS Dynamic Island, which Apple's guidelines give as the spec for Live Activities in the Mac menu bar, scaled from its 37 pt camera to the notch. Type and spacing follow the macOS text styles:

- **Compact**: the island grows into a capsule around the notch. The front activity's icon sits in the leading end, concentric with its curve; the trailing end holds its live state (text, a progress ring, a spinner or a Now Playing waveform) and, when more activities are running, a count of them (`+2`). Both sides are as wide as the wider one needs, snug against the notch.
- **Expanded**: on hover, on click, for 3 s on `alert=true`, or pinned with `island expand`. A row for every activity, front first: art or icon, title and subtitle, the value, waveform or spinner, then a progress bar, or for an activity with `elapsed` and `duration` a scrubber with the elapsed and remaining times. Now Playing adds previous / play-pause / next. Clicking a row opens its `open` target; otherwise a click pins the island open until the next click.

On a dark background the expanded island takes a thin key line tinted like the front activity, as on iOS. Content leaves faster than it arrives, blurring and scaling with the shape's spring; once the springs settle the blur filters come off and hidden content leaves the render tree.

An alert brings its activity to the front. The island follows the display of the frontmost window; on a display without a notch it floats as a capsule below the top edge. Pointing at the island from below expands it, and leaving it collapses it after a moment. Sliding along the menu bar into it is reaching for a menu it covers, so the island pulls back into the notch until the pointer leaves the menu bar. `"showSecondary": false` hides the count of other activities.

## Now Playing

Music and Spotify announce every play, pause and track change with a system notification, so Island shows the playing track at no cost while idle: the album art and a moving waveform in the art's most vivid color, which holds still when you pause and goes 5 minutes later. It sits behind your other activities (priority -1); expanded, its row has the scrubber with elapsed and remaining times and previous, play/pause and next. The notification carries no art, so Island asks the player for it once per track (Spotify gives a URL, fetched once); the first time, macOS asks whether Island may control the player. The times and the scrubber run in the render server, so a playing track costs Island nothing per second. A click elsewhere on its row opens the player. `"nowPlaying": false` turns it off.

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
