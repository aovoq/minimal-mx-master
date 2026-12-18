import XCTest
@testable import MXGestureCore

final class GestureButtonCatalogTests: XCTestCase {
    func testEmptySelectionMeansDedicatedGestureButton() {
        let gesture = GestureButtonCatalog.options.first { $0.id == "gesture" }!
        let back = GestureButtonCatalog.options.first { $0.id == "back" }!

        XCTAssertTrue(GestureButtonCatalog.isSelected(gesture, cids: []))
        XCTAssertFalse(GestureButtonCatalog.isSelected(back, cids: []))
        XCTAssertEqual(GestureButtonCatalog.summary(cids: []), "Gesture")
    }

    func testCatalogIncludesLeftAndRightInNamedOrder() {
        XCTAssertEqual(
            GestureButtonCatalog.options.map(\.id),
            ["gesture", "back", "forward", "left", "middle", "right", "smartShift",
             "otherMiddle", "otherBack", "otherForward"]
        )
        XCTAssertEqual(GestureButtonCatalog.option(id: "left")?.cids, [0x0050])
        XCTAssertEqual(GestureButtonCatalog.option(id: "right")?.cids, [0x0051])
    }

    func testSelectedIDsExpandToKnownCIDs() {
        XCTAssertEqual(
            GestureButtonCatalog.cids(fromSelectedIDs: ["gesture", "back"]),
            ReprogControls.preferredGestureCIDs + [0x0053]
        )
    }

    func testSummaryListsCheckedButtons() {
        XCTAssertEqual(
            GestureButtonCatalog.summary(cids: [0x00C3, 0x0053, 0x0056]),
            "Gesture, Back, Forward"
        )
    }

    func testSummaryListsAssignedActions() {
        var config = AppConfig()
        config.buttonAssignments = [
            "gesture": .gesture(),
            "back": ButtonAssignment(action: .shortcut, shortcut: Shortcut(keys: ["cmd", "["]))
        ]

        XCTAssertEqual(
            GestureButtonCatalog.summary(config: config),
            "Gesture: Gesture, Back: Shortcut"
        )
    }

    func testOtherMouseButtonsHaveNoHIDPPCIDsAndOwnSignalCIDs() {
        let back = GestureButtonCatalog.otherMouseOption(button: 3)!
        XCTAssertEqual(back.id, "otherBack")
        XCTAssertEqual(back.cids, [])
        XCTAssertEqual(back.displayTitle, "Other mouse Back")
        XCTAssertTrue(GestureButtonCatalog.isOtherMouseSignal(back.signalCID!))
        XCTAssertFalse(GestureButtonCatalog.isOtherMouseSignal(0x0053))
        XCTAssertEqual(GestureButtonCatalog.option(containingCID: back.signalCID!)?.id, "otherBack")
        XCTAssertNil(GestureButtonCatalog.otherMouseOption(button: 0))
    }

    func testOtherMouseAssignmentsAreNotDivertedOnTheMXMaster() {
        var config = AppConfig()
        config.buttonAssignments = [
            "otherBack": .gesture(),
            "otherMiddle": ButtonAssignment(action: .shortcut, shortcut: Shortcut(keys: ["cmd", "w"]))
        ]
        XCTAssertFalse(config.divertCIDs.contains { GestureButtonCatalog.isOtherMouseSignal($0) })
        XCTAssertEqual(config.otherMouseSignalCID(forButton: 3), 0xFE03)
        XCTAssertEqual(config.otherMouseSignalCID(forButton: 2), 0xFE02)
        XCTAssertNil(config.otherMouseSignalCID(forButton: 4))
        XCTAssertEqual(config.buttonID(forCID: 0xFE03), "otherBack")
        XCTAssertEqual(config.gestureButtonIDs, ["gesture", "otherBack"])
    }
}
