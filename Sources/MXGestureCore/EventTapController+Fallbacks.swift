import CoreGraphics

extension EventTapController {
    func handleOtherMouseButton(type: CGEventType, event: CGEvent, policy: GestureInputPolicy) {
        let button = event.otherMouseButtonNumber
        AppLog.gesture.info("Other mouse \(type.rawValue) button \(button)")
        // Only emit a fallback signal for buttons we conceivably care about.
        // CRITICAL: never drop the event. We have no way to know whether the
        // press came from the MX Master vs. another device, so swallowing
        // would steal e.g. back/forward buttons from unrelated mice.
        guard policy.usesButtonFallback, button >= 3, let signal = type.hidButtonSignal else {
            return
        }
        onButtonSignal(signal)
    }

    /// Drops the native click of an other-mouse button assigned Gesture or
    /// Shortcut and turns it into a button signal. Down and up are always
    /// dropped as a pair: an up is only taken if its down was.
    func takeOverOtherMouseButton(type: CGEventType, event: CGEvent) -> Bool {
        let button = event.otherMouseButtonNumber
        switch type {
        case .otherMouseDown:
            // A new down replaces any stale entry left by a missed up.
            takenOverButtons[button] = nil
            guard let cid = otherMouseSignalCID(button, event) else { return false }
            takenOverButtons[button] = cid
            onButtonSignal(.buttonDown(cid: cid))
            return true
        case .otherMouseUp:
            guard let cid = takenOverButtons.removeValue(forKey: button) else { return false }
            onButtonSignal(.buttonUp(cid: cid))
            return true
        default:
            return false
        }
    }

    func emitMovementFallback(from event: CGEvent) {
        let delta = event.mouseDelta
        if delta.dx != 0 || delta.dy != 0 {
            onDelta(delta.dx, delta.dy)
        }
    }
}
