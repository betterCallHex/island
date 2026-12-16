# Working on Island

## Map

- `Activity.swift`: the wire model (`Activity`, `Command`, `Reply`). A new field goes here, into `merged(with:)`, into `Client.usage` (plus its typed-key set if it is a number or flag), and into `Content.swift`.
- `ActivityStore.swift`: ordering. Higher priority first, newest first within a priority, and updates keep their place.
- `Layout.swift`: pure geometry derived from the notch.
- `IslandView.swift`: the layer tree. `body` is the black shape, `leftEar`/`rightEar` are the concave flares joining the screen edge, `bubble` is the minimal presentation, and two content groups crossfade with blur.
- `Content.swift`: the compact and expanded layouts.
- `Motion.swift`: springs in Apple's response/damping terms, plus the layer helpers that animate with them.
- `IslandController.swift`: state (hover, alert, pin, ttl) and command handling.
- `SocketServer.swift`, `UnixSocket.swift`, `Client.swift`: newline-delimited JSON over `~/.config/island/island.sock`.

## Rules that keep it fast

- Animate only through the `Motion.swift` helpers. Shape springs are additive, so a retarget mid-flight keeps its velocity instead of jumping.
- Nothing runs on a timer or per frame in this process. New behaviour reacts to an event or a socket command.
- Change layer properties inside `render`, which disables implicit actions; a stray implicit animation fights the springs.
- AppKit and Core Animation only. Measure `footprint` before and after adding any framework.
- Images are rasterized to their display box in `Artwork`, so a large picture costs only a few KB.

## Verify

- `make test`. If Swift Testing reports `plugin for module 'TestingMacros' not found`, rerun it; that is a Command Line Tools flake.
- `make run`, drive it with `.build/release/island show …`, and capture only the island window with `screencapture -x -o -l <window id>`. The window id is listed by `CGWindowListCopyWindowInfo` under owner `Island`.
- `footprint $(pgrep -x island)` stays near 12 MB, and `ps -o time= -p $(pgrep -x island)` does not advance at rest.
