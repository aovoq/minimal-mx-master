import CoreGraphics
import XCTest
@testable import MXGestureCore

final class SpaceSwitchTests: XCTestCase {
    // MARK: Which shortcuts count as a Space switch

    func testDefaultShortcutsMoveWhenNothingIsCustomized() {
        XCTAssertEqual(SpaceDirection(shortcut: Shortcut(keys: ["ctrl", "left"]), hotKeys: nil), .left)
        XCTAssertEqual(SpaceDirection(shortcut: Shortcut(keys: ["ctrl", "right"]), hotKeys: [:]), .right)
        XCTAssertNil(SpaceDirection(shortcut: Shortcut(keys: ["ctrl", "up"]), hotKeys: nil))
        XCTAssertNil(SpaceDirection(shortcut: Shortcut(keys: ["cmd", "left"]), hotKeys: nil))
    }

    func testStoredDefaultEntryMatches() {
        let hotKeys = ["79": hotKey(keyCode: 123, flags: 8_650_752)]
        XCTAssertEqual(SpaceDirection(shortcut: Shortcut(keys: ["ctrl", "left"]), hotKeys: hotKeys), .left)
    }

    func testDisabledOrReassignedShortcutStillReachesTheApp() {
        let disabled = ["79": hotKey(enabled: false, keyCode: 123, flags: 8_650_752)]
        XCTAssertNil(SpaceDirection(shortcut: Shortcut(keys: ["ctrl", "left"]), hotKeys: disabled))

        let reassigned = ["81": hotKey(keyCode: 37, flags: CGEventFlags([.maskCommand, .maskAlternate]).rawValue)]
        XCTAssertNil(SpaceDirection(shortcut: Shortcut(keys: ["ctrl", "right"]), hotKeys: reassigned))
        XCTAssertEqual(SpaceDirection(shortcut: Shortcut(keys: ["alt", "cmd", "l"]), hotKeys: reassigned), .right)
    }

    // MARK: Moving

    func testStopsAtFirstAndLastSpace() {
        var posted: [SpaceDirection] = []
        var index = 0
        let switcher = makeSwitcher(index: { index }, now: { 0 }) { posted.append($0); return true }

        XCTAssertTrue(switcher.move(.left))
        XCTAssertEqual(posted, [])
        index = 2
        XCTAssertTrue(switcher.move(.right))
        XCTAssertEqual(posted, [])
    }

    func testRapidMovesCountFromTheExpectedSpaceNotTheLaggingOne() {
        var posted = 0
        var now = 0.0
        let switcher = makeSwitcher(index: { 0 }, now: { now }) { _ in posted += 1; return true }

        for _ in 0..<5 { XCTAssertTrue(switcher.move(.right)) }
        XCTAssertEqual(posted, 2)

        now = SpaceSwitcher.settleTime + 0.1
        XCTAssertTrue(switcher.move(.right))
        XCTAssertEqual(posted, 3)
    }

    func testReportsFailureSoTheKeyboardShortcutCanBeUsed() {
        XCTAssertFalse(makeSwitcher(index: { 0 }, now: { 0 }) { _ in false }.move(.right))
        XCTAssertFalse(SpaceSwitcher(position: { nil }, postSwipe: { _ in true }, isDragging: { false }).move(.right))
    }

    func testDraggingAWindowUsesTheKeyboardShortcut() {
        var posted = 0
        let switcher = makeSwitcher(index: { 0 }, dragging: true, now: { 0 }) { _ in posted += 1; return true }
        XCTAssertFalse(switcher.move(.right))
        XCTAssertEqual(posted, 0)
    }

    func testPositionUsesTheDisplayUnderTheCursor() {
        let displays = [display("A", current: 4, spaces: [4, 5]), display("B", current: 8, spaces: [6, 7, 8])]
        XCTAssertEqual(
            SpaceLayout.position(in: displays, displayID: "B"),
            .init(displayID: "B", index: 2, count: 3)
        )
        XCTAssertNil(SpaceLayout.position(in: displays, displayID: "C"))
        XCTAssertEqual(
            SpaceLayout.position(in: [display("Main", current: 5, spaces: [4, 5])], displayID: "C"),
            .init(displayID: "Main", index: 1, count: 2)
        )
    }

    // MARK: Event

    func testDirectionSign() {
        func sign(_ direction: SpaceDirection, payload: Bool, natural: Bool) -> Double {
            DockSwipeEvent(direction: direction, needsPayload: payload, naturalScrolling: natural).sign
        }
        XCTAssertEqual(sign(.right, payload: false, natural: true), 1)
        XCTAssertEqual(sign(.right, payload: false, natural: false), 1)
        XCTAssertEqual(sign(.right, payload: true, natural: true), -1)
        XCTAssertEqual(sign(.right, payload: true, natural: false), 1)
        XCTAssertEqual(sign(.left, payload: true, natural: true), 1)
    }

    func testEventsCoverAllPhases() throws {
        let plain = try XCTUnwrap(
            DockSwipeEvent(direction: .right, needsPayload: false, naturalScrolling: true).makeEvents()
        )
        XCTAssertEqual(plain.map { $0.getIntegerValueField(DockSwipeEvent.Field.phase) }, [1, 2, 4])

        let withPayload = try XCTUnwrap(
            DockSwipeEvent(direction: .right, needsPayload: true, naturalScrolling: true).makeEvents()
        )
        XCTAssertEqual(
            withPayload.map { $0.getIntegerValueField(DockSwipeEvent.Field.eventType) },
            [30, 29, 30, 29, 30, 29]
        )
    }

    func testPayloadLayout() {
        func payload(_ phase: DockSwipeEvent.Phase) -> Data {
            DockSwipeEvent.payload(phase: phase, progress: -0.000016, positionX: 0.1, velocityX: -9999, timestamp: 1)
        }
        XCTAssertEqual(payload(.began).count, 28 + 40)
        let ended = payload(.ended)
        XCTAssertEqual(ended.count, 28 + 40 + 28)
        XCTAssertEqual(ended[24], 2)
        XCTAssertEqual(ended[28 + 11], 4)
        XCTAssertEqual(Array(ended[64..<68]), [0xFF, 0xFF, 0xFF, 0xFF])
    }

    func testPayloadIsOnlyAddedToTheKnownFormat() {
        XCTAssertNil(DockSwipeEvent.appending(payload: Data([9]), to: Data([0, 0, 0, 3])))
        XCTAssertEqual(
            DockSwipeEvent.appending(payload: Data([9]), to: Data([0, 0, 0, 2])),
            Data([0, 0, 0, 2, 0, 1, 0x10, 0x6D, 9])
        )
    }

    // MARK: Config

    func testAnimationSettingDefaultsToOnAndRoundTrips() throws {
        XCTAssertTrue(try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8)).animatesSpaceSwitch)
        let off = AppConfig(animatesSpaceSwitch: false)
        XCTAssertFalse(
            try JSONDecoder().decode(AppConfig.self, from: JSONEncoder().encode(off)).animatesSpaceSwitch
        )
    }

    // MARK: Helpers

    private func makeSwitcher(
        index: @escaping () -> Int,
        dragging: Bool = false,
        now: @escaping () -> TimeInterval,
        post: @escaping (SpaceDirection) -> Bool
    ) -> SpaceSwitcher {
        SpaceSwitcher(
            position: { .init(displayID: "A", index: index(), count: 3) },
            postSwipe: post,
            isDragging: { dragging },
            currentTime: now
        )
    }

    private func hotKey(enabled: Bool = true, keyCode: Int, flags: UInt64) -> [String: Any] {
        ["enabled": enabled, "value": ["type": "standard", "parameters": [65535, keyCode, Int(flags)]] as [String: Any]]
    }

    private func display(_ id: String, current: Int, spaces: [Int]) -> [String: Any] {
        ["Display Identifier": id, "Current Space": ["id64": current], "Spaces": spaces.map { ["id64": $0] }]
    }
}
