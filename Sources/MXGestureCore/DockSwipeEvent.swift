import CoreGraphics
import Foundation

/// Builds the synthetic trackpad swipe that makes the Dock change Space at once.
///
/// The Dock animates a Space change by how far the fingers travelled. A swipe
/// with almost no travel but a high end velocity commits the change and leaves
/// nothing to animate. The event layout is undocumented and was worked out by
/// InstantSpaceSwitcher (MIT, see THIRD_PARTY_NOTICES.md).
struct DockSwipeEvent {
    enum Phase: Int64, CaseIterable {
        case began = 1
        case changed = 2
        case ended = 4
    }

    static let gestureEventType: Int64 = 29
    static let dockControlEventType: Int64 = 30
    /// Smallest travel that still carries a direction (1 in 16.16 fixed point).
    static let minimalProgress = 0.000016
    static let legacyVelocity = 2000.0
    /// The macOS 27 payload stores velocity as 16.16 fixed point (max ~32767).
    static let payloadVelocity = 9999.0

    let direction: SpaceDirection
    /// macOS 27 ignores a posted swipe without a raw IOHID payload.
    let needsPayload: Bool
    let naturalScrolling: Bool

    /// macOS 27 flipped the sign and reads it through the natural scrolling
    /// setting; earlier versions use positive for right.
    var sign: Double {
        guard needsPayload else { return direction == .right ? 1 : -1 }
        let natural: Double = direction == .right ? -1 : 1
        return naturalScrolling ? natural : -natural
    }

    /// All three phases, in order. nil when any of them cannot be built, so a
    /// half-finished swipe is never posted.
    func makeEvents() -> [CGEvent]? {
        var events: [CGEvent] = []
        for phase in Phase.allCases {
            guard let swipe = makeSwipe(phase) else { return nil }
            events.append(swipe)
            if needsPayload {
                // The Dock ignores the swipe without a companion gesture event.
                guard let companion = CGEvent(source: nil) else { return nil }
                companion.setIntegerValueField(Field.eventType, value: Self.gestureEventType)
                events.append(companion)
            }
        }
        return events
    }

    private func makeSwipe(_ phase: Phase) -> CGEvent? {
        guard let event = CGEvent(source: nil) else { return nil }
        let progress = sign * Self.minimalProgress
        event.setIntegerValueField(Field.eventType, value: Self.dockControlEventType)
        event.setIntegerValueField(Field.hidType, value: Int64(Self.dockSwipeHIDType))
        event.setIntegerValueField(Field.phase, value: phase.rawValue)
        event.setIntegerValueField(Field.motion, value: Int64(Self.horizontalMotion))
        event.setDoubleValueField(Field.progress, value: progress)

        guard needsPayload else {
            event.setDoubleValueField(Field.velocityX, value: sign * Self.legacyVelocity)
            event.setDoubleValueField(Field.velocityY, value: sign * Self.legacyVelocity)
            return event
        }

        let velocity = phase == .ended ? sign * Self.payloadVelocity : 0
        let positionX = 0.1
        let timestamp = mach_absolute_time()
        event.setIntegerValueField(Field.phaseAlias, value: phase.rawValue)
        event.setDoubleValueField(Field.zoomDeltaY, value: 3)
        event.setDoubleValueField(Field.timestampAlias, value: Double(timestamp))
        event.setDoubleValueField(Field.positionX, value: positionX)
        event.setDoubleValueField(Field.velocityX, value: velocity)

        let payload = Self.payload(
            phase: phase,
            progress: progress,
            positionX: positionX,
            velocityX: velocity,
            timestamp: event.timestamp == 0 ? timestamp : event.timestamp
        )
        guard
            let data = event.data as Data?,
            let augmented = Self.appending(payload: payload, to: data)
        else { return nil }
        return CGEvent(withDataAllocator: kCFAllocatorDefault, data: augmented as CFData)
    }

    /// Adds the payload as serialized CGEvent field 4205. Returns nil for any
    /// serialization format other than the known version 2.
    static func appending(payload: Data, to event: Data) -> Data? {
        guard event.prefix(4).elementsEqual([0, 0, 0, 2]) else { return nil }
        var result = event
        result.appendInteger(UInt16(payload.count).bigEndian)
        result.appendInteger(UInt16(4205).bigEndian)
        result.append(payload)
        return result
    }

    /// An IOHID system queue element: header, fluid touch gesture, and for the
    /// ended phase a velocity record. Little endian, no padding.
    static func payload(
        phase: Phase,
        progress: Double,
        positionX: Double,
        velocityX: Double,
        timestamp: UInt64
    ) -> Data {
        let hasVelocity = phase == .ended
        var data = Data()
        data.appendInteger(timestamp)
        data.appendInteger(UInt64(0)) // sender
        data.appendInteger(UInt32(0)) // options
        data.appendInteger(UInt32(0)) // attribute length
        data.appendInteger(UInt32(hasVelocity ? 2 : 1)) // record count

        data.appendInteger(UInt32(40)) // record size
        data.appendInteger(dockSwipeHIDType)
        data.appendInteger(UInt32(phase.rawValue) << 24)
        data.appendInteger(UInt32(0)) // depth
        data.appendInteger(fixed1616(positionX))
        data.appendInteger(Int32(0)) // position y
        data.appendInteger(Int32(0)) // position z
        data.appendInteger(UInt32(0)) // swipe mask
        data.appendInteger(horizontalMotion)
        data.appendInteger(UInt16(3)) // flavor: primary Dock gesture
        data.appendInteger(fixed1616(progress))

        if hasVelocity {
            data.appendInteger(UInt32(28)) // record size
            data.appendInteger(UInt32(9)) // velocity
            data.appendInteger(UInt32(0)) // options
            data.appendInteger(UInt32(1)) // depth
            data.appendInteger(fixed1616(velocityX))
            data.appendInteger(Int32(0)) // velocity y
            data.appendInteger(Int32(0)) // velocity z
        }
        return data
    }

    /// Never rounds a nonzero value to zero: the sign is the direction.
    static func fixed1616(_ value: Double) -> Int32 {
        let fixed = Int32(value * 65536)
        if fixed == 0, value != 0 { return value > 0 ? 1 : -1 }
        return fixed
    }

    private static let dockSwipeHIDType: UInt32 = 23
    private static let horizontalMotion: UInt16 = 1

    enum Field {
        static let eventType = CGEventField(rawValue: 55)!
        static let hidType = CGEventField(rawValue: 110)!
        static let motion = CGEventField(rawValue: 123)!
        static let progress = CGEventField(rawValue: 124)!
        static let positionX = CGEventField(rawValue: 125)!
        static let velocityX = CGEventField(rawValue: 129)!
        static let velocityY = CGEventField(rawValue: 130)!
        static let phase = CGEventField(rawValue: 132)!
        static let phaseAlias = CGEventField(rawValue: 134)!
        static let zoomDeltaY = CGEventField(rawValue: 138)!
        static let timestampAlias = CGEventField(rawValue: 169)!
    }
}

private extension Data {
    mutating func appendInteger<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value) { append(contentsOf: $0) }
    }
}
