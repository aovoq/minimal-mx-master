import ApplicationServices
import Foundation

/// Moves one Space left or right without the slide animation.
/// Not thread safe; ActionExecutor calls it on its own queue.
final class SpaceSwitcher {
    struct Position: Equatable {
        var displayID: String
        var index: Int
        var count: Int
    }

    private let position: () -> Position?
    private let postSwipe: (SpaceDirection) -> Bool
    private let isDragging: () -> Bool
    private let currentTime: () -> TimeInterval
    private var expected: (displayID: String, index: Int, at: TimeInterval)?

    /// The reported Space lags behind the Dock right after a switch, so our own
    /// count is trusted for this long.
    static let settleTime: TimeInterval = 1

    init(
        position: @escaping () -> Position? = SpaceLayout.positionUnderCursor,
        postSwipe: @escaping (SpaceDirection) -> Bool = SpaceSwitcher.postDockSwipe,
        isDragging: @escaping () -> Bool = {
            CGEventSource.buttonState(.combinedSessionState, button: .left)
        },
        currentTime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.position = position
        self.postSwipe = postSwipe
        self.isDragging = isDragging
        self.currentTime = currentTime
    }

    /// Returns false when the caller should use the keyboard shortcut instead:
    /// the swipe could not be sent, or a window is being dragged. The Dock ignores
    /// swipes during a drag, while the shortcut takes the window along. Being at the last Space counts as handled:
    /// swiping past the end can leave the macOS 27 Dock stuck on a black screen.
    func move(_ direction: SpaceDirection) -> Bool {
        guard let position = position() else { return false }
        let now = currentTime()
        var index = position.index
        if let expected, expected.displayID == position.displayID, now - expected.at < Self.settleTime {
            index = expected.index
        }
        let target = direction == .left ? index - 1 : index + 1
        guard (0..<position.count).contains(target) else { return true }
        let dragging = isDragging()
        guard dragging || postSwipe(direction) else { return false }
        expected = (position.displayID, target, now)
        return !dragging
    }

    static func postDockSwipe(_ direction: SpaceDirection) -> Bool {
        let swipe = DockSwipeEvent(
            direction: direction,
            needsPayload: ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27,
            naturalScrolling: UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
        )
        guard let events = swipe.makeEvents() else { return false }
        events.forEach { $0.post(tap: .cgSessionEventTap) }
        return true
    }
}

/// Reads the Space list from WindowServer. The functions are private, so they
/// are looked up at run time and a missing one only disables this feature.
enum SpaceLayout {
    static func positionUnderCursor() -> SpaceSwitcher.Position? {
        guard
            let connection = mainConnectionID?(),
            let displays = copyManagedDisplaySpaces?(connection, nil)?
                .takeRetainedValue() as? [[String: Any]]
        else { return nil }
        return position(in: displays, displayID: displayIDUnderCursor())
    }

    static func position(in displays: [[String: Any]], displayID: String?) -> SpaceSwitcher.Position? {
        // With "Displays have separate Spaces" off there is one shared entry
        // that carries no display UUID.
        let match = displays.first { $0["Display Identifier"] as? String == displayID }
        guard
            let display = match ?? (displays.count == 1 ? displays[0] : nil),
            let spaces = display["Spaces"] as? [[String: Any]],
            let current = (display["Current Space"] as? [String: Any])?["id64"] as? NSNumber,
            let index = spaces.firstIndex(where: { $0["id64"] as? NSNumber == current })
        else { return nil }
        return SpaceSwitcher.Position(
            displayID: display["Display Identifier"] as? String ?? "",
            index: index,
            count: spaces.count
        )
    }

    private static func displayIDUnderCursor() -> String? {
        guard let location = CGEvent(source: nil)?.location else { return nil }
        var display: CGDirectDisplayID = 0
        var count: UInt32 = 0
        guard
            CGGetDisplaysWithPoint(location, 1, &display, &count) == .success, count > 0,
            let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpaces = @convention(c) (Int32, CFString?) -> Unmanaged<CFArray>?

    private static let mainConnectionID = symbol("CGSMainConnectionID", as: MainConnectionID.self)
    private static let copyManagedDisplaySpaces = symbol(
        "CGSCopyManagedDisplaySpaces", as: CopyManagedDisplaySpaces.self
    )

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(address, to: type)
    }
}
