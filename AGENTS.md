# Working on Island

## Map

- `Activity.swift`: the wire model (`Activity`, `Command`, `Reply`). A new field goes here, into `merged(with:)`, into `Client.usage` (plus its typed-key set if it is a number or flag), and into `Content.swift`.
- `ActivityStore.swift`: ordering. Higher priority first, newest first within a priority, and updates keep their place.
- `Layout.swift`: pure geometry derived from the notch: compact sizes from the iOS Dynamic Island, expanded rows in macOS type sizes, `rows`, which picks the lines of the expanded list and folds activities that only spin into one, and `hoverZone`, which decides between expanding and yielding to the menu bar. `Trailing` decides what sits on an activity's trailing side.
- `IslandView.swift`: the layer tree. `body` is the black shape, `leftEar`/`rightEar` are the concave flares joining the screen edge, and the compact and expanded groups only crossfade while the shape morphs. `settle` hides invisible layers once the springs come to rest.
- `Content.swift`: the compact layout (front activity plus a count of the others) and the expanded list, one `ActivityRow` line per activity, with the Now Playing play/pause and next.
- `Parts.swift`: the icon, label, ring and waveform layers. A `Label` draws its own truncated text, since `CATextLayer` truncates below the baseline.
- `Motion.swift`: springs in Apple's response/damping terms, all critically damped, plus the layer helpers that animate with them.
- `IslandController.swift`: state (hover with a grace period on leave, menu bar yield, alert, pin, ttl, owner process exit, active screen) and command handling.
- `SocketServer.swift`, `UnixSocket.swift`, `Client.swift`: newline-delimited JSON over `~/.config/island/island.sock`.
- `ClaudeHook.swift`: `island claude`, which turns a Claude Code hook payload into one socket command.
- `NowPlaying.swift`: the Music and Spotify provider, fed by their distributed notifications, plus one `osascript` at launch for a player that is already playing. One `osascript` per new track fetches the album art they leave out; the controls send the player's own Apple Event (codes from its `sdef`) with no reply, and play/pause flips the activity before the player answers.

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
