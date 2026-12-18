import CoreGraphics
import XCTest
@testable import MXGestureCore

final class EventTapControllerTests: XCTestCase {
    func testRawXYMovementWatchdogReleasesAndLetsMovementThrough() {
        var now = 100.0
        let controller = EventTapController(currentTime: { now })
        controller.eventHandlingAllowed = { true }
        controller.policy = {
            GestureInputPolicy(mode: .hidRawXY, isHolding: true)
        }

        var panicReleaseCount = 0
        controller.onPanicRelease = {
            panicReleaseCount += 1
        }

        let firstMove = makeMouseMoved(dx: 10, dy: 0)
        XCTAssertNil(controller.handleForTesting(type: .mouseMoved, event: firstMove))
        XCTAssertEqual(panicReleaseCount, 0)

        now += EventTapController.maxDropDurationSeconds + 0.01
        let timedOutMove = makeMouseMoved(dx: 10, dy: 0)
        XCTAssertNotNil(controller.handleForTesting(type: .mouseMoved, event: timedOutMove))
        XCTAssertEqual(panicReleaseCount, 1)

        now += EventTapController.maxDropDurationSeconds + 0.01
        let latchedMove = makeMouseMoved(dx: 10, dy: 0)
        XCTAssertNotNil(controller.handleForTesting(type: .mouseMoved, event: latchedMove))
        XCTAssertEqual(panicReleaseCount, 1)
    }

    func testTapDisabledByTimeoutForcesReleaseAndLetsEventThrough() {
        let controller = EventTapController(currentTime: { 100 })
        controller.eventHandlingAllowed = { true }
        controller.policy = {
            GestureInputPolicy(mode: .hidRawXY, isHolding: true)
        }

        var panicReleaseCount = 0
        controller.onPanicRelease = {
            panicReleaseCount += 1
        }

        let disabledEvent = makeMouseMoved(dx: 0, dy: 0)
        XCTAssertNotNil(controller.handleForTesting(type: .tapDisabledByTimeout, event: disabledEvent))
        XCTAssertEqual(panicReleaseCount, 1)

        let nextMove = makeMouseMoved(dx: 10, dy: 0)
        XCTAssertNotNil(controller.handleForTesting(type: .mouseMoved, event: nextMove))
        XCTAssertEqual(panicReleaseCount, 1)
    }

    func testOtherMouseFallbackSignalsButNeverDropsTheButtonEvent() {
        let controller = EventTapController()
        controller.eventHandlingAllowed = { true }
        controller.policy = {
            GestureInputPolicy(mode: .eventTapFallback, isHolding: false)
        }

        var signals: [HIDGestureSignal] = []
        controller.onButtonSignal = {
            signals.append($0)
        }

        let down = makeOtherMouseEvent(type: .otherMouseDown, buttonNumber: 3)
        let up = makeOtherMouseEvent(type: .otherMouseUp, buttonNumber: 3)

        XCTAssertNotNil(controller.handleForTesting(type: .otherMouseDown, event: down))
        XCTAssertNotNil(controller.handleForTesting(type: .otherMouseUp, event: up))
        XCTAssertEqual(signals, [.buttonDown(cid: HIDGestureSignal.unknownCID), .buttonUp(cid: HIDGestureSignal.unknownCID)])
    }

    func testDisabledPolicyAlwaysPassesMovement() {
        let controller = EventTapController()
        controller.eventHandlingAllowed = { true }
        controller.policy = {
            GestureInputPolicy(mode: .disabled, isHolding: true)
        }
        controller.onDelta = { _, _ in
            XCTFail("Disabled policy must not consume movement")
        }

        let move = makeMouseMoved(dx: 10, dy: 0)
        XCTAssertNotNil(controller.handleForTesting(type: .mouseMoved, event: move))
    }

    func testRawXYMovementFallbackEmitsDeltaAndStillDropsCursorMovement() {
        let controller = EventTapController()
        controller.eventHandlingAllowed = { true }
        controller.policy = {
            GestureInputPolicy(mode: .hidRawXYWithMovementFallback, isHolding: true)
        }

        var deltas: [(Int, Int)] = []
        controller.onDelta = { dx, dy in
            deltas.append((dx, dy))
        }

        let move = makeMouseMoved(dx: 12, dy: -4)
        XCTAssertNil(controller.handleForTesting(type: .mouseMoved, event: move))
        XCTAssertEqual(deltas.count, 1)
        XCTAssertEqual(deltas[0].0, 12)
        XCTAssertEqual(deltas[0].1, -4)
    }

    func testPermissionLossForcesReleaseAndNeverDropsRawXYMovement() {
        let controller = EventTapController()
        controller.eventHandlingAllowed = { false }
        controller.policy = {
            GestureInputPolicy(mode: .hidRawXY, isHolding: true)
        }

        var panicReleaseCount = 0
        controller.onPanicRelease = {
            panicReleaseCount += 1
        }

        let move = makeMouseMoved(dx: 10, dy: 0)
        XCTAssertNotNil(controller.handleForTesting(type: .mouseMoved, event: move))
        XCTAssertEqual(panicReleaseCount, 1)

        let nextMove = makeMouseMoved(dx: 10, dy: 0)
        XCTAssertNotNil(controller.handleForTesting(type: .mouseMoved, event: nextMove))
        XCTAssertEqual(panicReleaseCount, 1)
    }

    func testPermissionLossMakesFallbackButtonsCompletelyPassive() {
        let controller = EventTapController()
        controller.eventHandlingAllowed = { false }
        controller.policy = {
            GestureInputPolicy(mode: .eventTapFallback, isHolding: false)
        }

        var signals: [HIDGestureSignal] = []
        controller.onButtonSignal = {
            signals.append($0)
        }

        let down = makeOtherMouseEvent(type: .otherMouseDown, buttonNumber: 3)
        XCTAssertNotNil(controller.handleForTesting(type: .otherMouseDown, event: down))
        XCTAssertTrue(signals.isEmpty)
    }

    func testOtherMouseTakeoverDropsDownAndUpAsAPairEvenWhenDisabled() {
        let controller = EventTapController()
        controller.eventHandlingAllowed = { true }
        controller.policy = { GestureInputPolicy(mode: .disabled, isHolding: false) }
        var takeOver = true
        controller.otherMouseSignalCID = { button, _ in
            takeOver && button == 3 ? 0xFE03 : nil
        }
        var signals: [HIDGestureSignal] = []
        controller.onButtonSignal = { signals.append($0) }

        XCTAssertNil(controller.handleForTesting(
            type: .otherMouseDown, event: makeOtherMouseEvent(type: .otherMouseDown, buttonNumber: 3)))
        // Even if the assignment changes mid-press, the up still pairs with the down.
        takeOver = false
        XCTAssertNil(controller.handleForTesting(
            type: .otherMouseUp, event: makeOtherMouseEvent(type: .otherMouseUp, buttonNumber: 3)))
        XCTAssertEqual(signals, [.buttonDown(cid: 0xFE03), .buttonUp(cid: 0xFE03)])

        // An up whose down was not taken passes through untouched.
        takeOver = true
        XCTAssertNotNil(controller.handleForTesting(
            type: .otherMouseUp, event: makeOtherMouseEvent(type: .otherMouseUp, buttonNumber: 3)))
        // Unassigned buttons pass through.
        XCTAssertNotNil(controller.handleForTesting(
            type: .otherMouseDown, event: makeOtherMouseEvent(type: .otherMouseDown, buttonNumber: 4)))
        XCTAssertEqual(signals.count, 2)
    }

    func testClicksAndScrollAreObservedButNeverDroppedDuringAHold() {
        let controller = EventTapController()
        controller.eventHandlingAllowed = { true }
        controller.policy = { GestureInputPolicy(mode: .otherMouseHold, isHolding: true) }
        var observed = 0
        controller.onPointerActivity = { _ in observed += 1 }

        let click = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                            mouseCursorPosition: .zero, mouseButton: .left)!
        XCTAssertNotNil(controller.handleForTesting(type: .leftMouseDown, event: click))
        let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                             wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0)!
        XCTAssertNotNil(controller.handleForTesting(type: .scrollWheel, event: scroll))
        XCTAssertNil(controller.handleForTesting(type: .mouseMoved, event: makeMouseMoved(dx: 1, dy: 0)))
        XCTAssertEqual(observed, 3)
    }

    func testOtherMouseHoldBlocksMovementAndReportsDeltas() {
        let controller = EventTapController()
        controller.eventHandlingAllowed = { true }
        controller.policy = { GestureInputPolicy(mode: .otherMouseHold, isHolding: true) }
        var deltas: [[Int]] = []
        controller.onDelta = { deltas.append([$0, $1]) }

        XCTAssertNil(controller.handleForTesting(type: .mouseMoved, event: makeMouseMoved(dx: 7, dy: -3)))
        XCTAssertEqual(deltas, [[7, -3]])
    }

    private func makeMouseMoved(dx: Int64, dy: Int64) -> CGEvent {
        let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: .zero,
            mouseButton: .left
        )!
        event.setIntegerValueField(.mouseEventDeltaX, value: dx)
        event.setIntegerValueField(.mouseEventDeltaY, value: dy)
        return event
    }

    private func makeOtherMouseEvent(type: CGEventType, buttonNumber: Int64) -> CGEvent {
        let event = CGEvent(
            mouseEventSource: nil,
            mouseType: type,
            mouseCursorPosition: .zero,
            mouseButton: .center
        )!
        event.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
        return event
    }
}
