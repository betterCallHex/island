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
    let hardware = Layout(notch: Notch(width: 179, height: 32, isHardware: true), config: Config())
    let pill = Layout(notch: Notch(width: 120, height: 32, isHardware: false), config: Config())

    @Test func idleIslandIsExactlyTheHardwareNotch() {
        #expect(hardware.size(for: .idle, slot: 50, expandedHeight: 100) == CGSize(width: 179, height: 32))
        #expect(hardware.topInset == 0)
    }

    @Test func compactGrowsSymmetricallyAroundTheNotch() {
        let slot = hardware.slot(trailingWidth: 30)
        #expect(slot == 50)
        #expect(hardware.size(for: .compact, slot: slot, expandedHeight: 0) == CGSize(width: 279, height: 32))
    }

    @Test func slotNeverShrinksBelowTheIconAndCapsLongText() {
        #expect(hardware.slot(trailingWidth: 0) == 38)
        #expect(hardware.slot(trailingWidth: 500) == Layout.maximumTrailingWidth + 2 * Layout.slotPadding)
    }

    @Test func pillFloatsBelowTheMenuBarEdgeAsACapsule() {
        #expect(pill.topInset == 6)
        #expect(pill.cornerRadius(for: .compact) == 16)
        #expect(pill.cornerRadius(for: .expanded) == Config().expandedRadius)
    }

    @Test func windowFitsTheWidestIslandPlusTheBubble() {
        let widestCompact = hardware.size(for: .compact, slot: hardware.slot(trailingWidth: .infinity), expandedHeight: 0)
        #expect(hardware.windowSize.width >= widestCompact.width + 2 * (hardware.bubbleDiameter + Layout.bubbleGap))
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

extension Result {
    var failure: Failure? {
        guard case .failure(let error) = self else { return nil }
        return error
    }
}
