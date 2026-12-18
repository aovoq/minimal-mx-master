import CoreGraphics
import XCTest
@testable import MXGestureCore

final class PointerDeviceTrackerTests: XCTestCase {
    private let keychron = InputDeviceIdentity(vendorID: 0x3434, productID: 0xD09D, product: "Keychron")
    private let mx = InputDeviceIdentity(vendorID: LogitechDeviceCatalog.vendorID, productID: 0xB034, product: "MX")

    func testButtonWithoutSenderIsCreditedToTheMouseUsedLast() {
        var senders: [CGEvent: UInt64] = [:]
        let tracker = PointerDeviceTracker(
            senderID: { senders[$0] },
            identity: { [keychron, mx] in $0 == 1 ? keychron : $0 == 2 ? mx : nil }
        )
        let button = CGEvent(source: nil)!
        XCTAssertNil(tracker.device(for: button))

        let keychronMove = CGEvent(source: nil)!
        senders[keychronMove] = 1
        tracker.observe(keychronMove)
        XCTAssertEqual(tracker.device(for: button), keychron)

        let mxMove = CGEvent(source: nil)!
        senders[mxMove] = 2
        tracker.observe(mxMove)
        XCTAssertEqual(tracker.device(for: button), mx)

        // An event with no sender does not erase what we know.
        tracker.observe(CGEvent(source: nil)!)
        XCTAssertEqual(tracker.device(for: button), mx)
    }
}
