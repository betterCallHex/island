import Foundation
import Testing
@testable import IslandKit

struct ActivityStoreTests {
    @Test func newestActivityTakesTheMainSlotWithinAPriority() {
        var store = ActivityStore()
        store.upsert(Activity(id: "first"))
        store.upsert(Activity(id: "second"))
        #expect(store.primary?.id == "second")
        #expect(store.secondary?.id == "first")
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
        #expect(store.secondary?.title == "Building")
        #expect(store.secondary?.progress == 0.5)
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
        #expect(hardware.minimalWidth == hardware.compactPad + Layout.compactIcon + Layout.compactInner)
    }

    @Test func compactSidesStaySnugAndBalanced() {
        let iconOnly = hardware.compactSide(.none)
        #expect(iconOnly == hardware.minimalWidth)
        #expect(hardware.compactSide(.wave) == iconOnly)
        #expect(hardware.compactSide(.ring) == iconOnly)
        #expect(hardware.compactSide(.text(width: 40)) == Layout.compactTextPad + 40 + Layout.compactInner)
        #expect(hardware.compactSide(.text(width: 500)) == Layout.maximumCompactSide)
        #expect(hardware.frame(for: .compact, side: 50) == CGRect(x: -139.5, y: 0, width: 279, height: 32))
    }

    @Test func minimalIsAttachedToTheLeadingSideOnly() {
        let minimal = hardware.frame(for: .minimal)
        #expect(minimal.maxX == 179 / 2)
        #expect(minimal.minX == -179 / 2 - hardware.minimalWidth)
        #expect(minimal.height == 32)
    }

    @Test func detachedBubbleIsACircleOrAnOvalForAWaveform() {
        #expect(hardware.bubbleWidth(.none) == 32)
        #expect(hardware.bubbleWidth(.ring) == 32)
        #expect(hardware.bubbleWidth(.wave) > 32)
    }

    @Test func presentationsGrowInTheirIOSOrder() {
        #expect(Presentation.idle < .minimal)
        #expect(Presentation.minimal < .compact)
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

    @Test func compactAndMinimalAreCapsulesAndExpandedIsConcentric() {
        #expect(hardware.cornerRadius(for: .compact, height: 32) == 16)
        #expect(hardware.cornerRadius(for: .minimal, height: 32) == 16)
        #expect(hardware.cornerRadius(for: .idle, height: 32) == Config().notchRadius)
        #expect(hardware.cornerRadius(for: .expanded, height: 70) == 35)
        #expect(hardware.cornerRadius(for: .expanded, height: 160) == Config().expandedRadius)
        var square = Config()
        square.compactRadius = 10
        #expect(Layout(notch: hardware.notch, config: square).cornerRadius(for: .compact, height: 32) == 10)
    }

    @Test func expandedLeavesRoomBesideTheTextForTheArtAndTheValue() {
        #expect(hardware.expandedWidth(trailingWidth: 0) == Config().expandedWidth)
        let wide = hardware.expandedWidth(trailingWidth: 200)
        #expect(wide == 179 + 2 * (Layout.margin + Layout.textGap + Layout.maximumExpandedTrailingWidth))
    }

    @Test func pillFloatsBelowTheMenuBarEdgeAsACapsule() {
        #expect(pill.topInset == 6)
        #expect(pill.frame(for: .idle) == CGRect(x: -16, y: 0, width: 32, height: 32))
        #expect(pill.cornerRadius(for: .idle, height: 32) == 16)
        #expect(pill.cornerRadius(for: .compact, height: 32) == 16)
    }

    @Test func menuBarBesideTheNotchYieldsWhileTheNotchItselfExpands() {
        let center: CGFloat = 735
        #expect(hardware.hoverZone(at: CGPoint(x: 735, y: 10), centerX: center) == .handle)
        #expect(hardware.hoverZone(at: CGPoint(x: 735 - 89, y: 10), centerX: center) == .handle)
        #expect(hardware.hoverZone(at: CGPoint(x: 735 - 120, y: 10), centerX: center) == .menuBar)
        #expect(hardware.hoverZone(at: CGPoint(x: 735 + 140, y: 31), centerX: center) == .menuBar)
        #expect(hardware.hoverZone(at: CGPoint(x: 735 - 120, y: 60), centerX: center) == .body)
    }

    @Test func activeScreenIsTheOneHoldingMostOfTheFrontWindow() {
        let builtIn = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let external = CGRect(x: 1470, y: 0, width: 2560, height: 1440)
        let straddling = CGRect(x: 1300, y: 100, width: 800, height: 600)
        #expect(Layout.screenIndex(holding: straddling, in: [builtIn, external]) == 1)
        #expect(Layout.screenIndex(holding: CGRect(x: 10, y: 10, width: 50, height: 50), in: [builtIn, external]) == 0)
        #expect(Layout.screenIndex(holding: CGRect(x: -900, y: 0, width: 50, height: 50), in: [builtIn, external]) == nil)
    }

    @Test func windowFitsTheWidestIslandPlusTheBubble() {
        let widestCompact = hardware.frame(for: .compact, side: hardware.compactSide(.text(width: .infinity)))
        #expect(hardware.windowSize.width >= widestCompact.width + 2 * (hardware.bubbleWidth(.wave) + Layout.bubbleGap))
        #expect(hardware.windowSize.width >= hardware.expandedWidth(trailingWidth: .infinity))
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
}

extension Result {
    var failure: Failure? {
        guard case .failure(let error) = self else { return nil }
        return error
    }
}
