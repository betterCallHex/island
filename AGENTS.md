# Working on Island

## Map

- `Activity.swift`: the wire model (`Activity`, `Command`, `Reply`). A new field goes here, into `merged(with:)`, into `Client.usage` (plus its typed-key set if it is a number or flag), and into `Content.swift`.
- `ActivityStore.swift`: ordering. Higher priority first, newest first within a priority, and updates keep their place.
- `Layout.swift`: pure geometry derived from the notch, measured from the iOS Dynamic Island. `Trailing` decides what sits on an activity's trailing side.
- `IslandView.swift`: the layer tree. `body` is the black shape (its outline can grow on one side only, for the minimal presentation), `leftEar`/`rightEar` are the concave flares joining the screen edge, `bubble` is the detached minimal presentation, and two content groups crossfade with blur. `settle` drops the blur filters and hides invisible layers once the springs come to rest.
- `Content.swift`: the compact/minimal and expanded layouts, including the Now Playing scrubber and transport controls.
- `Parts.swift`, `ClockFace.swift`: the icon, label, ring, waveform and clock layers. A `Clock` runs its digits as discrete keyframe animations in the render server; `ClockFace` is its arithmetic, tested on its own.
- `Motion.swift`: springs in Apple's response/damping terms, plus the layer helpers that animate with them.
- `IslandController.swift`: state (hover zone, menu bar yield, alert, pin, ttl, owner process exit, active screen) and command handling.
- `SocketServer.swift`, `UnixSocket.swift`, `Client.swift`: newline-delimited JSON over `~/.config/island/island.sock`.
- `ClaudeHook.swift`: `island claude`, which turns a Claude Code hook payload into one socket command.
- `NowPlaying.swift`: the Music and Spotify provider, fed by their distributed notifications. One `osascript` per notification fetches what they leave out (album art, Music's position); the controls run `osascript` on click.

## Rules that keep it fast

- Animate only through the `Motion.swift` helpers. Shape springs are additive, so a retarget mid-flight keeps its velocity instead of jumping.
- Nothing runs on a timer or per frame in this process. New behaviour reacts to an event or a socket command. Anything that runs on by itself (a spinner, a waveform, a clock) is a Core Animation loop in the render server.
- Change layer properties inside `render`, which disables implicit actions; a stray implicit animation fights the springs.
- AppKit and Core Animation only. Measure `footprint` before and after adding any framework.
- Images are rasterized to their display box in `Artwork`, so a large picture costs only a few KB.

## Verify

- `make test`, not bare `swift test`: under Command Line Tools the Swift Testing macros live in `plugins/testing`, which the Makefile adds to the compiler's plugin path.
- `make run`, drive it with `.build/release/island show …`, and capture only the island window with `screencapture -x -o -l <window id>`. The window id is listed by `CGWindowListCopyWindowInfo` under owner `Island`.
- `footprint $(pgrep -x island)` stays near 12 MB, and `ps -o time= -p $(pgrep -x island)` does not advance at rest.
