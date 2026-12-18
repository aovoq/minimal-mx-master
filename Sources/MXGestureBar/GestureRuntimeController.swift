import CoreGraphics
import Foundation
import MXGestureCore

final class GestureRuntimeController {
    var onDeviceNameChanged: ((String) -> Void)?
    var onGestureEvent: ((GestureEvent) -> Void)?
    var onHoldingChanged: ((Bool) -> Void)?
    var onOtherMouseSeen: ((String) -> Void)?

    private var config: AppConfig
    private lazy var recognizer = GestureRecognizer(settings: config.gesture)
    private lazy var executor = ActionExecutor(config: config)
    private let hidManager = HIDDeviceManager()
    private let eventTap = EventTapController()
    private let pointerDevices = PointerDeviceTracker()
    private let currentTime: () -> TimeInterval

    private var holdReleaseTimer: Timer?
    private var state = GestureRuntimeState()
    private var captureServicesActive = false
    private var activeGestureButtonID: String?
    private var cursorFrozenAt: CGPoint?
    private var lastOtherMouseName: String?

    init(
        config: AppConfig,
        currentTime: @escaping () -> TimeInterval = { Date().timeIntervalSinceReferenceDate }
    ) {
        self.config = config
        self.currentTime = currentTime
        wireCallbacks()
        _ = executor
    }

    deinit {
        holdReleaseTimer?.invalidate()
    }

    func update(config: AppConfig) {
        let policy = HIDDevicePolicy.from(config)
        let hidConfigChanged = HIDDevicePolicy.from(self.config) != policy
        self.config = config
        executor.update(config: config)
        recognizer.update(settings: config.gesture)
        hidManager.devicePolicy = policy
        if hidConfigChanged, captureServicesActive {
            releaseHeldGesture()
            hidManager.restart()
        }
    }

    func startCaptureServices() {
        hidManager.devicePolicy = HIDDevicePolicy.from(config)
        hidManager.start()
        captureServicesActive = true
        _ = eventTap.start()
    }

    func restartCaptureServices() {
        releaseHeldGesture()
        hidManager.devicePolicy = HIDDevicePolicy.from(config)
        hidManager.restart()
        captureServicesActive = true
        _ = eventTap.start()
    }

    func stopAndRelease() {
        state.resetStatus()
        eventTap.stop()
        if captureServicesActive {
            hidManager.stop()
            captureServicesActive = false
        }
        releaseHeldGesture()
    }

    func forceReleaseGesture() {
        releaseHeldGesture()
    }

    private func wireCallbacks() {
        recognizer.onEvent = { [weak self] event in
            self?.handleGesture(event)
        }
        recognizer.onHoldChanged = { [weak self] holding in
            guard !holding else { return }
            self?.state.endHold()
            self?.unfreezeCursor()
            self?.publishHolding(false)
        }

        hidManager.onGestureSignal = { [weak self] signal in
            self?.handleGestureSignal(signal)
        }
        hidManager.onStatusChanged = { [weak self] status in
            AppLog.hid.info("Device status: \(status.name, privacy: .public)")
            self?.state.update(status: status)
            self?.onDeviceNameChanged?(status.name)
        }

        eventTap.eventHandlingAllowed = {
            PermissionManager.isAccessibilityTrusted
        }
        eventTap.policy = { [weak self] in
            guard let self else {
                return GestureInputPolicy(mode: .disabled, isHolding: false)
            }
            return self.state.inputPolicy(
                isEnabled: self.config.enabled,
                isHolding: self.recognizer.isHolding,
                now: self.currentTime()
            )
        }
        eventTap.onDelta = { [weak self] dx, dy in
            self?.recognizer.handle(.rawXY(dx: dx, dy: dy))
        }
        eventTap.onButtonSignal = { [weak self] signal in
            self?.handleGestureSignal(signal)
        }
        eventTap.onPointerActivity = { [weak self] event in
            guard let self, self.config.hasOtherMouseAssignments else { return }
            self.pointerDevices.observe(event)
        }
        eventTap.otherMouseSignalCID = { [weak self] button, event in
            self?.otherMouseSignalCID(button: button, event: event)
        }
        eventTap.onPanicRelease = { [weak self] in
            DispatchQueue.main.async {
                AppLog.gesture.error("Panic release fired from EventTap watchdog")
                self?.releaseHeldGesture()
            }
        }
    }

    private func handleGesture(_ event: GestureEvent) {
        let buttonID = activeGestureButtonID ?? config.primaryGestureButtonID
        AppLog.gesture.info("Gesture event: \(buttonID, privacy: .public) \(event.rawValue, privacy: .public)")
        executor.execute(event, buttonID: buttonID)
        DispatchQueue.main.async { [weak self] in
            self?.onGestureEvent?(event)
        }
    }

    private func handleGestureSignal(_ signal: HIDGestureSignal) {
        if case let .buttonDown(cid) = signal, let buttonID = buttonID(for: cid) {
            if config.assignment(forButtonID: buttonID).action == .shortcut {
                if let shortcut = config.clickShortcut(forButtonID: buttonID) {
                    executor.execute(shortcut: shortcut)
                }
                DispatchQueue.main.async { [weak self] in
                    self?.onGestureEvent?(.click)
                }
                return
            }
            activeGestureButtonID = buttonID
        }

        let effect = state.observe(signal, at: currentTime())
        recognizer.handle(signal)
        apply(effect)
    }

    /// Takes over an other-mouse button only when it is assigned and the press
    /// came from a known non-Logitech device. Unknown devices are left alone.
    private func otherMouseSignalCID(button: Int, event: CGEvent) -> UInt16? {
        guard config.enabled, let cid = config.otherMouseSignalCID(forButton: button) else {
            return nil
        }
        guard let identity = pointerDevices.device(for: event) else {
            AppLog.gesture.error("Other mouse button \(button): device unknown; leaving native click")
            return nil
        }
        guard !identity.isLogitech else { return nil }
        let name = identity.product ?? "Other mouse"
        if name != lastOtherMouseName {
            lastOtherMouseName = name
            AppLog.gesture.info("Other mouse: \(name, privacy: .public)")
            DispatchQueue.main.async { [weak self] in
                self?.onOtherMouseSeen?(name)
            }
        }
        return cid
    }

    private func buttonID(for cid: UInt16) -> String? {
        if cid == HIDGestureSignal.unknownCID {
            return config.primaryGestureButtonID
        }
        return config.buttonID(forCID: cid)
    }

    private func apply(_ effect: GestureRuntimeState.SignalEffect) {
        switch effect {
        case .beginHold:
            scheduleHoldFailsafe()
            if state.otherMouseHold, recognizer.isHolding {
                freezeCursor()
            }
            publishHolding(true)
        case .endHold:
            cancelHoldFailsafe()
        case .none:
            break
        }
    }

    private func scheduleHoldFailsafe() {
        holdReleaseTimer?.invalidate()
        holdReleaseTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { [weak self] _ in
            self?.releaseHeldGesture()
        }
    }

    private func cancelHoldFailsafe() {
        holdReleaseTimer?.invalidate()
        holdReleaseTimer = nil
    }

    /// An other mouse keeps moving the cursor while held, so detach the cursor
    /// for the hold and put it back where the hold began.
    private func freezeCursor() {
        guard cursorFrozenAt == nil else { return }
        cursorFrozenAt = CGEvent(source: nil)?.location ?? .zero
        CGAssociateMouseAndMouseCursorPosition(0)
    }

    private func unfreezeCursor() {
        guard let point = cursorFrozenAt else { return }
        cursorFrozenAt = nil
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    private func releaseHeldGesture() {
        state.endHold()
        unfreezeCursor()
        activeGestureButtonID = nil
        recognizer.forceRelease()
        publishHolding(false)
        cancelHoldFailsafe()
    }

    private func publishHolding(_ holding: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.onHoldingChanged?(holding)
        }
    }
}
