import AppKit
import Testing
@testable import IslandKit

struct ActivityStoreTests {
    @Test func newestActivityTakesTheMainSlotWithinAPriority() {
        var store = ActivityStore()
        store.upsert(Activity(id: "first"))
        store.upsert(Activity(id: "second"))
        #expect(store.activities.map(\.id) == ["second", "first"])
    }

    @Test func higherPriorityStaysAheadOfNewerActivities() {
        var store = ActivityStore()
        store.upsert(Activity(id: "call", priority: 5))
        store.upsert(Activity(id: "music"))
        #expect(store.activities.map(\.id) == ["call", "music"])
    }

    @Test func updatesMergeFieldsAndKeepTheirPlace() {
        var store = ActivityStore()
        store.upsert(Activity(id: "build", title: "Building", progress: 0.1))
        store.upsert(Activity(id: "music"))
        store.upsert(Activity(id: "build", progress: 0.5))
        #expect(store.activities.map(\.id) == ["music", "build"])
        #expect(store.activities.last?.title == "Building")
        #expect(store.activities.last?.progress == 0.5)
    }

    @Test func raisingPriorityMovesTheActivityAhead() {
        var store = ActivityStore()
        store.upsert(Activity(id: "build"))
        store.upsert(Activity(id: "music"))
        store.upsert(Activity(id: "build", priority: 1))
        #expect(store.primary?.id == "build")
    }

    @Test func promoteBringsAnAlertingActivityToTheFrontOfItsPriority() {
        var store = ActivityStore()
        store.upsert(Activity(id: "call", priority: 5))
        store.upsert(Activity(id: "a"))
        store.upsert(Activity(id: "b"))
        store.promote("a")
        #expect(store.activities.map(\.id) == ["call", "a", "b"])
    }

    @Test func positionRunsWhilePlayingAndHoldsWhenPaused() {
        var store = ActivityStore()
        store.upsert(Activity(id: "song", wave: true, elapsed: 10, duration: 200), now: 100)
        #expect(store.primary?.position(at: 105) == 15)
        store.upsert(Activity(id: "song", wave: false), now: 107)
        #expect(store.primary?.position(at: 150) == 17)
        store.upsert(Activity(id: "song", wave: true), now: 150)
        #expect(store.primary?.position(at: 153) == 20)
        #expect(store.primary?.position(at: 1000) == 200)
        store.upsert(Activity(id: "song", elapsed: 3), now: 1000)
        #expect(store.primary?.position(at: 1001) == 4)
    }

    @Test func dismissRemovesOnlyThatActivity() {
        var store = ActivityStore()
        store.upsert(Activity(id: "a"))
        store.upsert(Activity(id: "b"))
        store.remove("b")
        #expect(store.activities.map(\.id) == ["a"])
    }
}

struct CommandTests {
    @Test func showDecodesTheActivityFromTheSameObject() throws {
        let json = #"{"op":"show","id":"build","title":"Building","progress":0.4,"alert":true}"#
        let command = try JSONDecoder().decode(Command.self, from: Data(json.utf8))
        #expect(command.operation == .show)
        #expect(command.activity == Activity(id: "build", title: "Building", progress: 0.4, alert: true))
    }

    @Test func dismissCarriesOnlyTheId() throws {
        let command = try JSONDecoder().decode(Command.self, from: Data(#"{"op":"dismiss","id":"x"}"#.utf8))
        #expect(command.id == "x")
        #expect(command.activity == nil)
    }

    @Test func showWithoutIdFailsWithAReadableError() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Command.self, from: Data(#"{"op":"show"}"#.utf8))
        }
    }

    @Test @MainActor func errorsReadAsShortSentences() {
        let missing = Result { try JSONDecoder().decode(Command.self, from: Data(#"{"op":"show"}"#.utf8)) }
        let unknown = Result { try JSONDecoder().decode(Command.self, from: Data(#"{"op":"fly"}"#.utf8)) }
        #expect(missing.failure.map(IslandController.describe) == "missing id")
        #expect(unknown.failure.map(IslandController.describe) == "unknown op; see `island help`")
    }
}

struct ClientTests {
    @Test func keyValueArgumentsBecomeTypedJSON() throws {
        let line = try #require(Client.command(from: [
            "show", "id=build", "title=42", "progress=0.5", "priority=2", "alert=true", "trailing=3:12",
        ]))
        let object = try #require(try JSONSerialization.jsonObject(with: line) as? [String: Any])
        #expect(object["op"] as? String == "show")
        #expect(object["title"] as? String == "42")
        #expect(object["progress"] as? Double == 0.5)
        #expect(object["priority"] as? Int == 2)
        #expect(object["alert"] as? Bool == true)
        #expect(object["trailing"] as? String == "3:12")
        let timeline = try #require(Client.command(from: ["show", "id=song", "elapsed=12.5", "duration=307"]))
        let times = try #require(try JSONSerialization.jsonObject(with: timeline) as? [String: Any])
        #expect(times["elapsed"] as? Double == 12.5)
        #expect(times["duration"] as? Double == 307)
    }

    @Test func argumentWithoutEqualsSignIsRejected() {
        #expect(Client.command(from: ["show", "id"]) == nil)
    }
}

struct LayoutTests {
    let hardware = Layout(notch: Notch(width: 179, height: 32, isHardware: true, menuBarHeight: 32), config: Config())
    let pill = Layout(notch: Notch(width: 120, height: 32, isHardware: false), config: Config())

    @Test func idleIslandIsExactlyTheHardwareNotch() {
        #expect(hardware.frame(for: .idle) == CGRect(x: -89.5, y: 0, width: 179, height: 32))
        #expect(hardware.topInset == 0)
    }

    @Test func compactIconIsConcentricWithTheCapsuleEnd() {
        #expect(hardware.compactPad == (32 - Layout.compactIcon) / 2)
        #expect(hardware.leadingWidth == hardware.compactPad + Layout.compactIcon + Layout.compactInner)
    }

    @Test func compactSidesStaySnugAndBalanced() {
        let iconOnly = hardware.compactSide(.none)
        #expect(iconOnly == hardware.leadingWidth)
        #expect(hardware.compactSide(.wave) == iconOnly)
        #expect(hardware.compactSide(.ring) == iconOnly)
        #expect(hardware.compactSide(.text(width: 40)) == Layout.compactTextPad + 40 + Layout.compactInner)
        #expect(hardware.compactSide(.text(width: 500)) == Layout.maximumCompactSide)
        #expect(hardware.frame(for: .compact, side: 50) == CGRect(x: -139.5, y: 0, width: 279, height: 32))
    }

    @Test func theCountOfOtherActivitiesSitsBesideTheTrailingElement() {
        let ring = (32 - Layout.ring) / 2 + Layout.ring + Layout.compactInner
        #expect(hardware.compactSide(.ring, badge: 14) == ring + 14 + Layout.compactBadgeGap)
        #expect(hardware.compactSide(.text(width: 30), badge: 14) == Layout.compactTextPad + 30 + 14 + Layout.compactBadgeGap + Layout.compactInner)
        #expect(hardware.compactSide(.none, badge: 14) == max(hardware.leadingWidth, Layout.compactTextPad + 14 + Layout.compactInner))
    }

    @Test func presentationsGrowInOrder() {
        #expect(Presentation.idle < .compact)
        #expect(Presentation.compact < .expanded)
    }

    @Test func trailingFollowsTextThenWaveThenRing() {
        #expect(Trailing(Activity(id: "a", trailing: "42%", progress: 0.4), textWidth: 30) == .text(width: 30))
        #expect(Trailing(Activity(id: "a", trailing: "", wave: true), textWidth: 0) == .wave)
        #expect(Trailing(Activity(id: "a", progress: 0.4), textWidth: 0) == .ring)
        #expect(Trailing(Activity(id: "a", busy: true), textWidth: 0) == .ring)
        #expect(Trailing(Activity(id: "a", busy: false), textWidth: 0) == Trailing.none)
        #expect(Trailing(nil, textWidth: 0) == Trailing.none)
    }

    @Test func compactIsACapsuleAndExpandedIsConcentricWithItsArt() {
        #expect(hardware.cornerRadius(for: .compact, height: 32) == 16)
        #expect(abs(Config().expandedRadius - (Layout.art * Layout.artRadius + Layout.margin)) < 0.001)
        #expect(hardware.cornerRadius(for: .idle, height: 32) == Config().notchRadius)
        #expect(hardware.cornerRadius(for: .expanded, height: 30) == 15)
        #expect(hardware.cornerRadius(for: .expanded, height: 160) == Config().expandedRadius)
        var square = Config()
        square.compactRadius = 10
        #expect(Layout(notch: hardware.notch, config: square).cornerRadius(for: .compact, height: 32) == 10)
    }

    @Test func expandedIsTheIOSWidthUnlessTheNotchNeedsMore() {
        #expect(hardware.expandedWidth == Config().expandedWidth)
        let wideNotch = Layout(notch: Notch(width: 300, height: 32, isHardware: true), config: Config())
        #expect(wideNotch.expandedWidth == 300 + 2 * (Layout.margin + Layout.leadingBox + Layout.textGap))
    }

    @Test func pillFloatsBelowTheMenuBarEdgeAsACapsule() {
        #expect(pill.topInset == 6)
        #expect(pill.frame(for: .idle) == CGRect(x: -16, y: 0, width: 32, height: 32))
        #expect(pill.cornerRadius(for: .idle, height: 32) == 16)
        #expect(pill.cornerRadius(for: .compact, height: 32) == 16)
    }

    @Test func theWholeVisibleIslandIsHoverableFromBelow() {
        let compact = CGRect(x: 600, y: 0, width: 270, height: 32)
        #expect(Layout.hoverZone(at: CGPoint(x: 610, y: 10), island: compact, menuBarHeight: 32, from: nil) == .island)
        #expect(Layout.hoverZone(at: CGPoint(x: 735, y: 10), island: compact, menuBarHeight: 32, from: nil) == .island)
        #expect(Layout.hoverZone(at: CGPoint(x: 610, y: 60), island: compact, menuBarHeight: 32, from: nil) == nil)
        let expanded = CGRect(x: 545, y: 0, width: 380, height: 200)
        #expect(Layout.hoverZone(at: CGPoint(x: 560, y: 20), island: expanded, menuBarHeight: 32, from: .island) == .island)
        #expect(Layout.hoverZone(at: CGPoint(x: 560, y: 190), island: expanded, menuBarHeight: 32, from: .island) == .island)
    }

    @Test func aPointerSlidingAlongTheMenuBarYieldsUntilItLeavesTheMenuBar() {
        let compact = CGRect(x: 600, y: 0, width: 270, height: 32)
        #expect(Layout.hoverZone(at: CGPoint(x: 590, y: 10), island: compact, menuBarHeight: 32, from: nil) == .menuBar)
        #expect(Layout.hoverZone(at: CGPoint(x: 610, y: 10), island: compact, menuBarHeight: 32, from: .menuBar) == .menuBar)
        #expect(Layout.hoverZone(at: CGPoint(x: 610, y: 40), island: compact, menuBarHeight: 32, from: .menuBar) == nil)
    }

    @Test func activeScreenIsTheOneHoldingMostOfTheFrontWindow() {
        let builtIn = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let external = CGRect(x: 1470, y: 0, width: 2560, height: 1440)
        let straddling = CGRect(x: 1300, y: 100, width: 800, height: 600)
        #expect(Layout.screenIndex(holding: straddling, in: [builtIn, external]) == 1)
        #expect(Layout.screenIndex(holding: CGRect(x: 10, y: 10, width: 50, height: 50), in: [builtIn, external]) == 0)
        #expect(Layout.screenIndex(holding: CGRect(x: -900, y: 0, width: 50, height: 50), in: [builtIn, external]) == nil)
    }

    @Test func windowFitsTheWidestIslandAndTheTallestStack() {
        let widestCompact = hardware.frame(for: .compact, side: hardware.compactSide(.text(width: .infinity)))
        #expect(hardware.windowSize.width >= widestCompact.width)
        #expect(hardware.windowSize.width >= hardware.expandedWidth)
        let others = CGFloat(Layout.maximumRows - 1) * (Layout.leadingBox + Layout.barGap + Layout.barHeight + Layout.rowGap)
        #expect(hardware.windowSize.height >= 32 + Layout.belowNotch + Layout.nowPlayingRow + others + Layout.margin)
    }
}

struct ConfigTests {
    @Test func overridesMergeOverDefaults() throws {
        let config = try Config.decode(Data(#"{"expandedWidth":480,"haptics":false}"#.utf8))
        #expect(config.expandedWidth == 480)
        #expect(config.haptics == false)
        #expect(config.expandResponse == Config().expandResponse)
    }

    @Test func wrongTypeIsAnError() {
        #expect(throws: DecodingError.self) {
            try Config.decode(Data(#"{"expandedWidth":"wide"}"#.utf8))
        }
    }
}

struct ClaudeHookTests {
    let base: [String: Any] = ["session_id": "1ece7e2b-c6f2", "cwd": "/tmp/nowhere/island"]

    func command(_ event: String, _ extra: [String: Any] = [:]) -> [String: Any]? {
        ClaudeHook.command(
            for: base.merging(extra) { $1 }.merging(["hook_event_name": event]) { $1 },
            owner: 4242
        )
    }

    @Test func promptStartsABusyActivityOwnedByTheClaudeProcess() throws {
        let start = try #require(command("UserPromptSubmit"))
        #expect(start["op"] as? String == "show")
        #expect(start["id"] as? String == "claude-1ece7e2b")
        #expect(start["busy"] as? Bool == true)
        #expect(start["pid"] as? Int32 == 4242)
        #expect(start["ttl"] as? Double == ClaudeHook.workingLinger)
        #expect(start["title"] as? String == "Claude · island")
    }

    @Test func toolCallsNameTheToolAndWhatItTouches() {
        let bash: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "ls", "description": "List files"]]
        let edit: [String: Any] = ["tool_name": "Edit", "tool_input": ["file_path": "/a/b/Layout.swift"]]
        let mcp: [String: Any] = ["tool_name": "mcp__hooman-studio__get_task", "tool_input": [:] as [String: Any]]
        #expect(command("PreToolUse", bash)?["subtitle"] as? String == "Bash · List files")
        #expect(command("PreToolUse", edit)?["subtitle"] as? String == "Edit · Layout.swift")
        #expect(command("PreToolUse", mcp)?["subtitle"] as? String == "get_task")
    }

    @Test func attentionAndDoneAlertButInterruptDoesNot() {
        #expect(command("Notification", ["message": "Needs permission"])?["alert"] as? Bool == true)
        #expect(command("Stop")?["alert"] as? Bool == true)
        #expect(command("Stop")?["busy"] as? Bool == false)
        #expect(command("Stop")?["trailing"] as? String == "Done")
        #expect(command("UserPromptSubmit")?["trailing"] as? String == "")
        #expect(command("Interrupt")?["alert"] == nil)
        #expect(command("StopFailure")?["subtitle"] as? String == "Stopped on an error")
    }

    @Test func sessionEndDismissesAndUnknownEventsAreIgnored() {
        #expect(command("SessionEnd")?["op"] as? String == "dismiss")
        #expect(command("PreCompact") == nil)
        #expect(ClaudeHook.command(for: ["hook_event_name": "Stop"], owner: nil) == nil)
    }

    @Test func projectIsTheRepositoryEvenFromAWorktreeOrSubfolder() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let repository = root.appending(path: "porta-europa")
        let worktree = root.appending(path: "worktrees/t3-7666bc68")
        let plain = root.appending(path: "notes")
        for folder in [repository.appending(path: ".git/worktrees/t3-7666bc68"), worktree.appending(path: "src"), plain] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try "gitdir: \(repository.path)/.git/worktrees/t3-7666bc68\n".write(
            to: worktree.appending(path: ".git"), atomically: true, encoding: .utf8
        )
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(ClaudeHook.project(at: worktree.appending(path: "src").path) == "porta-europa")
        #expect(ClaudeHook.project(at: repository.path) == "porta-europa")
        #expect(ClaudeHook.project(at: plain.path) == "notes")
    }
}

struct NowPlayingTests {
    let music = NowPlaying.players[0]

    @Test func controlsBecomeAppleScriptForThePlayerThatReported() {
        #expect(NowPlaying.script(.playPause, player: music) == #"tell application "Music" to playpause"#)
        #expect(NowPlaying.script(.next, player: NowPlaying.players[1]) == #"tell application "Spotify" to next track"#)
    }

    @Test func playingTrackBecomesALowPriorityActivity() throws {
        let activity = try #require(NowPlaying.activity(
            from: ["Player State": "Playing", "Name": "Teardrop", "Artist": "Massive Attack"],
            player: music
        ))
        #expect(activity.title == "Teardrop")
        #expect(activity.subtitle == "Massive Attack")
        #expect(activity.icon == "music.note")
        #expect(activity.wave == true)
        #expect(activity.priority == -1)
        #expect(activity.ttl == 0)
    }

    @Test func pausedTrackLingersThenStoppedTrackDismisses() {
        let paused = NowPlaying.activity(from: ["Player State": "Paused", "Name": "Teardrop"], player: music)
        #expect(paused?.icon == "music.note")
        #expect(paused?.wave == false)
        #expect(paused?.ttl == NowPlaying.pausedLinger)
        #expect(NowPlaying.activity(from: ["Player State": "Stopped", "Name": "Teardrop"], player: music) == nil)
        #expect(NowPlaying.activity(from: ["Player State": "Playing"], player: music) == nil)
    }

    @Test func notificationsCarryTheTimeline() throws {
        let spotify = try #require(NowPlaying.activity(
            from: ["Player State": "Playing", "Name": "Nights", "Duration": 307_000, "Playback Position": 12.5],
            player: NowPlaying.players[1]
        ))
        #expect(spotify.duration == 307)
        #expect(spotify.elapsed == 12.5)
        let song = try #require(NowPlaying.activity(
            from: ["Player State": "Playing", "Name": "Teardrop", "Total Time": 330_000],
            player: music
        ))
        #expect(song.duration == 330)
        #expect(song.elapsed == nil)
    }

    @Test func tracksAreKnownAcrossPlayAndPause() {
        #expect(NowPlaying.track(from: ["Track ID": "spotify:track:1", "Name": "Nights"]) == "spotify:track:1")
        #expect(NowPlaying.track(from: ["PersistentID": 42, "Name": "Teardrop"]) == "42")
        #expect(NowPlaying.track(from: ["Name": "Teardrop", "Artist": "Massive Attack"]) == "Teardrop\u{1F}Massive Attack")
        #expect(NowPlaying.track(from: [:]) == nil)
    }

    @Test func playerIsAskedOnlyForWhatItsNotificationLacks() throws {
        #expect(NowPlaying.query(player: music, artPath: nil, position: false) == nil)
        let musicQuery = try #require(NowPlaying.query(player: music, artPath: "/tmp/a.art", position: true))
        #expect(musicQuery.contains("player position"))
        #expect(musicQuery.contains("raw data of artwork 1 of current track"))
        #expect(musicQuery.contains(#"POSIX file "/tmp/a.art""#))
        let spotifyQuery = try #require(NowPlaying.query(player: NowPlaying.players[1], artPath: "/tmp/a.art", position: false))
        #expect(spotifyQuery.contains("artwork url of current track"))
        #expect(!spotifyQuery.contains("player position"))
        #expect(!spotifyQuery.contains("open for access"))
    }

    @Test func repliesReadInAnyLocale() {
        let music = NowPlaying.answer("12.5|written")
        #expect(music.position == 12.5)
        #expect(music.wroteArt)
        #expect(NowPlaying.answer("12,5|").position == 12.5)
        let spotify = NowPlaying.answer("|https://i.scdn.co/image/ab67")
        #expect(spotify.position == nil)
        #expect(spotify.artURL?.host == "i.scdn.co")
        #expect(NowPlaying.answer("|http://example.com/a").artURL == nil)
        #expect(NowPlaying.answer("").position == nil)
    }
}

struct ClockFaceTests {
    @Test func timesReadLikeTheIOSScrubber() throws {
        let elapsed = try #require(ClockFace(duration: 287, countsDown: false))
        #expect(elapsed.slots == 1)
        #expect(elapsed.text(value: 20) == "0:20")
        let remaining = try #require(ClockFace(duration: 287, countsDown: true))
        #expect(remaining.text(value: 267) == "−4:27")
        let long = try #require(ClockFace(duration: 4583, countsDown: false))
        #expect(long.slots == 2)
        #expect(long.text(value: 305) == "5:05")
        #expect(long.text(value: 3055) == "50:55")
        #expect(ClockFace(duration: 7200, countsDown: false) == nil)
    }

    /// Every digit's loop, started from any reading, shows what the clock reads at every later
    /// moment, counting up and down.
    @Test func everyDigitLoopKeepsTime() throws {
        var mismatches: [String] = []
        for countsDown in [false, true] {
            let face = try #require(ClockFace(duration: 3000, countsDown: countsDown))
            for start in [0.3, 7.3, 59.3, 600.3, 1234.3, 2999.3] {
                for later in stride(from: 0.0, through: 1200, by: 3.5) {
                    let value = countsDown ? start - later : start + later
                    guard value > 0, value < 3000 else { continue }
                    for index in face.places.indices {
                        let cycle = face.cycle(index, value: start)
                        let step = cycle.period / Double(cycle.glyphs.count)
                        let local = (later + cycle.offset).truncatingRemainder(dividingBy: cycle.period)
                        if cycle.glyphs[Int(local / step)] != face.glyph(index, value: value) {
                            mismatches.append("\(countsDown) \(start)+\(later) digit \(index)")
                        }
                    }
                }
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
    }

    @Test func aBlankLeadingDigitComesAndGoesOnTime() throws {
        let elapsed = try #require(ClockFace(duration: 900, countsDown: false))
        #expect(elapsed.blanks(value: 590) == 1)
        #expect(elapsed.blanks(value: 610) == 0)
        #expect(elapsed.blanksChange(value: 590, end: 900) == 10)
        #expect(elapsed.blanksChange(value: 610, end: 900) == nil)
        let remaining = try #require(ClockFace(duration: 900, countsDown: true))
        let change = try #require(remaining.blanksChange(value: 610, end: 0))
        #expect(abs(change - 10) < 0.01)
        #expect(remaining.blanksChange(value: 590, end: 0) == nil)
        #expect(ClockFace(duration: 300, countsDown: false)?.blanksChange(value: 10, end: 300) == nil)
    }
}

@MainActor
struct LabelTests {
    @Test func aTruncatedLabelDrawsOnTheSameLineAsOneThatFits() {
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let fits = Label()
        fits.show("Bash short", font: font, color: .white, scale: 1)
        let truncated = Label()
        truncated.show("Bash Show Now Playing with a real image as album art and capture it", font: font, color: .white, scale: 1)
        truncated.fit(120)
        #expect(Self.inkTop(fits.layer) == Self.inkTop(truncated.layer))
    }

    private static func inkTop(_ layer: CALayer) -> Int? {
        let width = Int(layer.bounds.width)
        let height = Int(layer.bounds.height)
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        layer.render(in: context)
        return (0..<height).first { row in
            (0..<width).contains { column in pixels[(row * width + column) * 4 + 3] > 40 }
        }
    }
}

extension Result {
    var failure: Failure? {
        guard case .failure(let error) = self else { return nil }
        return error
    }
}
