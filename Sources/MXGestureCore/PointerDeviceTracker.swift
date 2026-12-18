import CoreGraphics
import Foundation

/// Remembers which pointing device was used last.
///
/// Extra-button events have no device identity, so a press is credited to the
/// mouse that last moved, clicked or scrolled. Using one mouse at a time, that
/// is the mouse whose button was pressed.
public final class PointerDeviceTracker {
    private var lastSenderID: UInt64?
    private let senderID: (CGEvent) -> UInt64?
    private let identity: (UInt64) -> InputDeviceIdentity?

    public convenience init() {
        self.init(senderID: InputDeviceIdentity.senderID(of:), identity: InputDeviceIdentity.identity(senderID:))
    }

    init(
        senderID: @escaping (CGEvent) -> UInt64?,
        identity: @escaping (UInt64) -> InputDeviceIdentity?
    ) {
        self.senderID = senderID
        self.identity = identity
    }

    public func observe(_ event: CGEvent) {
        if let id = senderID(event) {
            lastSenderID = id
        }
    }

    /// The device behind `event`, or else the device used last.
    public func device(for event: CGEvent) -> InputDeviceIdentity? {
        if let id = senderID(event), let found = identity(id) {
            return found
        }
        return lastSenderID.flatMap(identity)
    }

    public func reset() {
        lastSenderID = nil
    }
}
