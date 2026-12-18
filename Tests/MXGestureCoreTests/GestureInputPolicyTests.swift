import XCTest
@testable import MXGestureCore

final class GestureInputPolicyTests: XCTestCase {
    func testDisabledModeUsesNoFallbacks() {
        let policy = GestureInputPolicy(
            isEnabled: false,
            hidStatus: .init(connected: true, name: "MX", rawXYEnabled: true, gestureConfigured: true),
            isHolding: true
        )

        XCTAssertEqual(policy.mode, .disabled)
        XCTAssertFalse(policy.usesButtonFallback)
        XCTAssertFalse(policy.capturesMovement)
        XCTAssertFalse(policy.usesMovementFallback)
        XCTAssertFalse(policy.blocksMovement)
    }

    func testEventTapFallbackUsesButtonAndMovementFallbacksWhileHolding() {
        // Fallback should only engage when a supported device is connected but
        // we failed to program its gesture button (e.g. unknown firmware).
        let policy = GestureInputPolicy(
            isEnabled: true,
            hidStatus: .init(connected: true, name: "MX", rawXYEnabled: false),
            isHolding: true
        )

        XCTAssertEqual(policy.mode, .eventTapFallback)
        XCTAssertTrue(policy.usesButtonFallback)
        XCTAssertTrue(policy.usesMovementFallback)
        XCTAssertFalse(policy.blocksMovement)
    }

    func testDisconnectedDeviceStaysCompletelyPassive() {
        // Without a connected device we must not touch input at all — touching
        // unrelated mouse buttons used to steal back/forward from other devices
        // and could deadlock the user out of cursor movement.
        let policy = GestureInputPolicy(
            isEnabled: true,
            hidStatus: .init(connected: false, name: "Not connected", rawXYEnabled: false),
            isHolding: true
        )

        XCTAssertEqual(policy.mode, .disabled)
        XCTAssertFalse(policy.usesButtonFallback)
        XCTAssertFalse(policy.capturesMovement)
        XCTAssertFalse(policy.blocksMovement)
    }

    func testHIDRawXYBlocksMouseMovementWhileHolding() {
        let policy = GestureInputPolicy(
            isEnabled: true,
            hidStatus: .init(connected: true, name: "MX", rawXYEnabled: true, gestureConfigured: true),
            isHolding: true
        )

        XCTAssertEqual(policy.mode, .hidRawXY)
        XCTAssertFalse(policy.usesButtonFallback)
        XCTAssertFalse(policy.usesMovementFallback)
        XCTAssertTrue(policy.blocksMovement)
    }

    func testHIDRawXYCanUseMovementFallbackWhileStillBlockingCursorMovement() {
        let policy = GestureInputPolicy(
            isEnabled: true,
            hidStatus: .init(connected: true, name: "MX", rawXYEnabled: true, gestureConfigured: true),
            isHolding: true,
            rawXYFallbackActive: true
        )

        XCTAssertEqual(policy.mode, .hidRawXYWithMovementFallback)
        XCTAssertTrue(policy.usesMovementFallback)
        XCTAssertTrue(policy.blocksMovement)
    }

    func testNativeButtonsStayPassive() {
        let policy = GestureInputPolicy(
            isEnabled: true,
            hidStatus: .nativeButtons(deviceName: "MX Master"),
            isHolding: false
        )

        XCTAssertEqual(policy.mode, .disabled)
        XCTAssertFalse(policy.usesButtonFallback)
    }

    func testOtherMouseHoldWorksWithoutAnMXMasterAndOnlyWhileHolding() {
        let holding = GestureInputPolicy(
            isEnabled: true, hidStatus: .notConnected, isHolding: true, otherMouseHold: true)
        XCTAssertEqual(holding.mode, .otherMouseHold)
        XCTAssertTrue(holding.usesMovementFallback)
        XCTAssertTrue(holding.blocksMovement)

        let released = GestureInputPolicy(
            isEnabled: true, hidStatus: .notConnected, isHolding: false, otherMouseHold: true)
        XCTAssertEqual(released.mode, .disabled)

        let off = GestureInputPolicy(
            isEnabled: false, hidStatus: .notConnected, isHolding: true, otherMouseHold: true)
        XCTAssertEqual(off.mode, .disabled)
    }
}
