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

    @Test func nowPlayingKeepsTheLastLineWhenTheListIsFull() {
        let sessions = (1...7).map { Activity(id: "claude-\($0)") }
        let music = Activity(id: NowPlaying.id, priority: -1)
        let shown = Layout.rows(sessions + [music], keeping: NowPlaying.id)
        #expect(shown.count == Layout.maximumRows)
        #expect(shown.last?.id == NowPlaying.id)
        #expect(shown.dropLast().map(\.id) == (1..<Layout.maximumRows).map { "claude-\($0)" })
        #expect(Layout.rows(Array(sessions.prefix(2)) + [music], keeping: NowPlaying.id).count == 3)
        #expect(Layout.rows(sessions, keeping: NowPlaying.id).count == Layout.maximumRows)
    }

    @Test func sessionsThatAreOnlyWorkingShareOneLine() {
        let music = Activity(id: NowPlaying.id, title: "Teardrop", wave: true, priority: 1)
        let working = ["island", "porta-europa", "island"].enumerated().map { index, title in
            Activity(id: "claude-\(index)", icon: "sparkle", tint: "#D97757", title: title, busy: true)
        }
        let done = Activity(id: "claude-9", icon: "checkmark.circle.fill", title: "notes", trailing: "Done")
        let build = Activity(id: "build", icon: "hammer", title: "Building", progress: 0.4, busy: true)
        let rows = Layout.rows([music] + working + [done, build], keeping: NowPlaying.id)
        #expect(rows.map(\.id) == [NowPlaying.id, "working sparkle", "claude-9", "build"])
        #expect(rows[1].title == "3 working")
        #expect(rows[1].subtitle == "island, porta-europa")
        #expect(rows[1].icon == "sparkle")
        #expect(rows[1].busy == true)
        #expect(Layout.rows([music, working[0], done], keeping: NowPlaying.id).map(\.id) == [NowPlaying.id, "claude-0", "claude-9"])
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
        let rows = CGFloat(Layout.maximumRows) * Layout.rowHeight + CGFloat(Layout.maximumRows - 1) * Layout.rowGap
        #expect(hardware.windowSize.height >= 32 + Layout.belowNotch + rows + Layout.margin)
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
        #expect(start["title"] as? String == "island")
    }

    @Test func onlyASessionWaitingOnYouCarriesAMessage() {
        let bash: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "ls", "description": "List files"]]
        #expect(command("PreToolUse", bash)?["subtitle"] as? String == "")
        #expect(command("PreToolUse", bash)?["busy"] as? Bool == true)
        #expect(command("UserPromptSubmit")?["subtitle"] as? String == "")
        #expect(command("Notification", ["message": "Needs permission"])?["subtitle"] as? String == "Needs permission")
        #expect(command("Stop")?["subtitle"] as? String == "")
    }

    @Test func onlyWhatNeedsYouOpensTheIsland() {
        #expect(command("Notification", ["message": "Needs permission"])?["alert"] as? Bool == true)
        #expect(command("StopFailure")?["alert"] as? Bool == true)
        #expect(command("StopFailure")?["trailing"] as? String == "Error")
        #expect(command("Stop")?["alert"] == nil)
        #expect(command("Stop")?["busy"] as? Bool == false)
        #expect(command("Stop")?["trailing"] as? String == "Done")
        #expect(command("UserPromptSubmit")?["trailing"] as? String == "")
        #expect(command("Interrupt")?["alert"] == nil)
    }

    @Test func aPlayingTrackOutranksSessionsThatAreOnlyWorking() throws {
        let playing = try #require(NowPlaying.activity(from: ["Player State": "Playing", "Name": "Teardrop"], player: NowPlaying.players[1]))
        func activity(_ event: String) throws -> Activity {
            var fields = try #require(command(event))
            fields["op"] = nil
            return try JSONDecoder().decode(Activity.self, from: JSONSerialization.data(withJSONObject: fields))
        }
        var store = ActivityStore()
        store.upsert(playing)
        store.upsert(try activity("UserPromptSubmit"))
        #expect(store.primary?.id == NowPlaying.id)
        for event in ["Notification", "Stop", "StopFailure"] {
            store.upsert(try activity(event))
            #expect(store.primary?.id == "claude-1ece7e2b", "\(event)")
            store.upsert(try activity("PreToolUse"))
            #expect(store.primary?.id == NowPlaying.id, "\(event) then working")
        }
        store.upsert(NowPlaying.toggled(playing))
        #expect(store.primary?.id == "claude-1ece7e2b")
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

    @Test func controlsBecomeAppleEventsForThePlayerThatReported() {
        let playPause = NowPlaying.event(.playPause, player: music)
        #expect(playPause.eventClass == NSHFSTypeCodeFromFileType("'hook'"))
        #expect(playPause.eventID == NSHFSTypeCodeFromFileType("'PlPs'"))
        let next = NowPlaying.event(.next, player: NowPlaying.players[1])
        #expect(next.eventClass == NSHFSTypeCodeFromFileType("'spfy'"))
        #expect(next.eventID == NSHFSTypeCodeFromFileType("'Next'"))
    }

    @Test func playPauseFlipsTheTrackBeforeThePlayerAnswers() throws {
        let playing = try #require(NowPlaying.activity(from: ["Player State": "Playing", "Name": "Teardrop"], player: music))
        let paused = NowPlaying.toggled(playing)
        #expect(paused.wave == false)
        #expect(paused.ttl == NowPlaying.pausedLinger)
        #expect(NowPlaying.toggled(paused).wave == true)
        #expect(NowPlaying.toggled(paused).ttl == 0)
    }

    @Test func playingTrackBecomesAnActivityThatSinksWhenPaused() throws {
        let activity = try #require(NowPlaying.activity(
            from: ["Player State": "Playing", "Name": "Teardrop", "Artist": "Massive Attack"],
            player: music
        ))
        #expect(activity.title == "Teardrop")
        #expect(activity.subtitle == "Massive Attack")
        #expect(activity.icon == "music.note")
        #expect(activity.wave == true)
        #expect(activity.priority == NowPlaying.playingPriority)
        #expect(activity.ttl == 0)
        #expect(NowPlaying.toggled(activity).priority == NowPlaying.pausedPriority)
        #expect(NowPlaying.toggled(NowPlaying.toggled(activity)).priority == NowPlaying.playingPriority)
    }

    @Test func aTrackAlreadyPlayingAtLaunchIsReadFromThePlayer() throws {
        let spotify = NowPlaying.players[1]
        #expect(NowPlaying.stateQuery(player: spotify).contains("id of t"))
        #expect(!NowPlaying.stateQuery(player: music).contains("id of t"))
        let info = try #require(NowPlaying.info(fromState: "playing\nOgre Battle\nQueen\nQueen II\nspotify:track:11vl"))
        #expect(NowPlaying.track(from: info) == "spotify:track:11vl")
        let activity = try #require(NowPlaying.activity(from: info, player: spotify))
        #expect(activity.title == "Ogre Battle")
        #expect(activity.subtitle == "Queen")
        #expect(activity.wave == true)
        let paused = try #require(NowPlaying.info(fromState: "paused\nA\nB\nC"))
        #expect(NowPlaying.activity(from: paused, player: music)?.wave == false)
        let noAlbum = try #require(NowPlaying.info(fromState: "playing\nTeardrop"))
        #expect(NowPlaying.activity(from: noAlbum, player: music)?.title == "Teardrop")
        #expect(NowPlaying.info(fromState: "") == nil)
    }

    @Test func pausedTrackLingersThenStoppedTrackDismisses() {
        let paused = NowPlaying.activity(from: ["Player State": "Paused", "Name": "Teardrop"], player: music)
        #expect(paused?.icon == "music.note")
        #expect(paused?.wave == false)
        #expect(paused?.ttl == NowPlaying.pausedLinger)
        #expect(NowPlaying.activity(from: ["Player State": "Stopped", "Name": "Teardrop"], player: music) == nil)
        #expect(NowPlaying.activity(from: ["Player State": "Playing"], player: music) == nil)
    }

    @Test func tracksAreKnownAcrossPlayAndPause() {
        #expect(NowPlaying.track(from: ["Track ID": "spotify:track:1", "Name": "Nights"]) == "spotify:track:1")
        #expect(NowPlaying.track(from: ["PersistentID": 42, "Name": "Teardrop"]) == "42")
        #expect(NowPlaying.track(from: ["Name": "Teardrop", "Artist": "Massive Attack"]) == "Teardrop\u{1F}Massive Attack")
        #expect(NowPlaying.track(from: [:]) == nil)
    }

    @Test func playerIsAskedOnlyForTheArt() {
        let musicQuery = NowPlaying.query(player: music, artPath: "/tmp/a.art")
        #expect(musicQuery.contains("raw data of artwork 1 of current track"))
        #expect(musicQuery.contains(#"POSIX file "/tmp/a.art""#))
        #expect(!musicQuery.contains("player position"))
        let spotifyQuery = NowPlaying.query(player: NowPlaying.players[1], artPath: "/tmp/a.art")
        #expect(spotifyQuery.contains("artwork url of current track"))
        #expect(!spotifyQuery.contains("open for access"))
    }

    @Test func repliesNameWrittenArtOrASecureURL() {
        #expect(NowPlaying.answer("written").wroteArt)
        #expect(NowPlaying.answer("https://i.scdn.co/image/ab67").artURL?.host == "i.scdn.co")
        #expect(NowPlaying.answer("http://example.com/a").artURL == nil)
        #expect(!NowPlaying.answer("").wroteArt)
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

@MainActor
struct MotionTests {
    let presentations: [Presentation] = [.idle, .compact, .expanded]

    @Test func noSpringOvershootsItsTarget() {
        for from in presentations {
            for to in presentations {
                let motion = Motion.between(from, to, config: Config())
                for spring in [motion.shape, motion.fade, motion.conceal] {
                    #expect(spring.damping >= 1, "\(from) to \(to)")
                }
            }
        }
    }

    @Test func contentCrossfadesWithoutBlurOrScale() {
        let view = IslandView(frame: CGRect(x: 0, y: 0, width: 600, height: 300))
        let layout = Layout(notch: Notch(width: 179, height: 32, isHardware: true, menuBarHeight: 32), config: Config())
        let activities = [Activity(id: "a", title: "island", busy: true), Activity(id: "b", title: "Teardrop", wave: true)]
        for (from, to) in [(Presentation.idle, Presentation.compact), (.compact, .expanded), (.expanded, .compact)] {
            view.render(
                IslandState(presentation: to, activities: activities),
                layout: layout,
                motion: Motion.between(from, to, config: Config())
            )
        }
        var layers = [view.layer!]
        while let layer = layers.popLast() {
            #expect(layer.filters == nil)
            #expect(!(layer.animationKeys() ?? []).contains("transform.scale"))
            layers += layer.sublayers ?? []
        }
    }

    /// Core Animation standardizes a rect with a negative size, so an additive delta from a
    /// small rect to a larger one would start the shape far too big, its content pushed down.
    @Test func growingStartsFromTheShapeOnScreen() {
        let layer = CALayer()
        let small = CGRect(x: -140, y: 0, width: 280, height: 32)
        let large = CGRect(x: -186, y: 0, width: 372, height: 213)
        layer.bounds = small
        layer.spring(bounds: large, Spring(response: 0.4, damping: 1))
        var start = layer.bounds
        for key in layer.animationKeys() ?? [] {
            let animation = layer.animation(forKey: key) as! CABasicAnimation
            #expect(animation.isAdditive)
            guard let delta = (animation.fromValue as? NSNumber)?.doubleValue else {
                Issue.record("\(animation.keyPath ?? "") animates \(String(describing: animation.fromValue))")
                continue
            }
            switch animation.keyPath {
            case "bounds.origin.x": start.origin.x += delta
            case "bounds.origin.y": start.origin.y += delta
            case "bounds.size.width": start.size.width += delta
            case "bounds.size.height": start.size.height += delta
            default: Issue.record("unexpected \(animation.keyPath ?? "")")
            }
        }
        #expect(start == small)
    }
}

extension Result {
    var failure: Failure? {
        guard case .failure(let error) = self else { return nil }
        return error
    }
}
