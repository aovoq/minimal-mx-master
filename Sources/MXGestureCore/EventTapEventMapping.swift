import CoreGraphics

extension CGEventType {
    var isTapDisabledNotification: Bool {
        self == .tapDisabledByTimeout || self == .tapDisabledByUserInput
    }

    var isObserveOnly: Bool {
        self == .leftMouseDown || self == .rightMouseDown || self == .scrollWheel
    }

    var isPointerActivity: Bool {
        isObserveOnly || isMovement
    }

    var isMovement: Bool {
        self == .mouseMoved || self == .leftMouseDragged ||
            self == .rightMouseDragged || self == .otherMouseDragged
    }

    var isOtherMouseButtonEvent: Bool {
        self == .otherMouseDown || self == .otherMouseUp
    }

    var hidButtonSignal: HIDGestureSignal? {
        switch self {
        case .otherMouseDown:
            return .buttonDown(cid: HIDGestureSignal.unknownCID)
        case .otherMouseUp:
            return .buttonUp(cid: HIDGestureSignal.unknownCID)
        default:
            return nil
        }
    }
}

extension CGEvent {
    var isMXGestureSyntheticEvent: Bool {
        getIntegerValueField(.eventSourceUserData) == SyntheticEventMarker.userData
    }

    var otherMouseButtonNumber: Int {
        Int(getIntegerValueField(.mouseEventButtonNumber))
    }

    var mouseDelta: (dx: Int, dy: Int) {
        (
            dx: Int(getIntegerValueField(.mouseEventDeltaX)),
            dy: Int(getIntegerValueField(.mouseEventDeltaY))
        )
    }
}
