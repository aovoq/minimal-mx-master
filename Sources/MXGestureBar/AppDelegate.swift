import AppKit
import MXGestureCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var config = AppConfig.load()
    private lazy var runtime = GestureRuntimeController(config: config)
    private lazy var menu = StatusMenuController(config: config)
    private lazy var settingsWindow = SettingsWindowController(config: config)

    private var wakeObserver: NSObjectProtocol?
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        wireCallbacks()
        showInitialMenuState()
        if CommandLine.arguments.contains("--settings") {
            openSettings()
            return
        }
        requestMissingPermissions()
        refreshPermission()
        installWakeObserver()
        installPermissionTimer()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        permissionTimer?.invalidate()
        runtime.stopAndRelease()
    }

    /// Launching the app again while it runs (Finder, Spotlight, a launcher)
    /// is the way in when the menu bar icon is hidden or hard to find.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let window = settingsWindow.window, window.isVisible || window.isMiniaturized {
            // Already open: bring it forward without reloading unsaved edits.
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            openSettings()
        }
        return false
    }

    private func wireCallbacks() {
        runtime.onOtherMouseSeen = { [weak self] name in
            self?.settingsWindow.model.otherMouseName = name
        }
        runtime.onDeviceNameChanged = { [weak self] name in
            self?.settingsWindow.model.deviceName = name
        }
        runtime.onGestureEvent = { [weak self] event in
            self?.settingsWindow.model.lastEvent = event.rawValue
        }
        runtime.onHoldingChanged = { [weak self] holding in
            self?.menu.setHolding(holding)
        }

        menu.onToggleEnabled = { [weak self] enabled in
            self?.setEnabled(enabled)
        }
        menu.onOpenSettings = { [weak self] in self?.openSettings() }
        menu.onQuit = { NSApp.terminate(nil) }

        settingsWindow.onSave = { [weak self] config in
            self?.applyConfig(config)
        }
        settingsWindow.model.onAnimatesSpaceSwitchChanged = { [weak self] animates in
            guard let self else { return }
            self.config.animatesSpaceSwitch = animates
            self.config.save()
            self.applyConfig(self.config)
        }
        settingsWindow.model.onOpenAccessibility = {
            PermissionManager.requestAccessibilityPrompt()
            PermissionManager.openAccessibilitySettings()
        }
        settingsWindow.model.onOpenInputMonitoring = {
            PermissionManager.requestInputMonitoringPrompt()
            PermissionManager.openInputMonitoringSettings()
        }
        settingsWindow.model.onRestartHID = { [weak self] in self?.restartHID() }
    }

    private func showInitialMenuState() {
        updatePermissionMenu(with: .current)
    }

    private func installWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.restartHID()
        }
    }

    private func installPermissionTimer() {
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.refreshPermission()
        }
    }

    private func setEnabled(_ enabled: Bool) {
        config.enabled = enabled
        config.save()
        applyConfig(config)
        runtime.forceReleaseGesture()
        menu.setEnabled(enabled)

        if enabled {
            refreshPermission()
        } else {
            runtime.stopAndRelease()
        }
    }

    private func restartHID() {
        guard canCapture(with: .current) else {
            runtime.stopAndRelease()
            return
        }
        runtime.restartCaptureServices()
    }

    private func refreshPermission() {
        let permissions = PermissionSnapshot.current
        updatePermissionMenu(with: permissions)

        guard canCapture(with: permissions) else {
            runtime.stopAndRelease()
            return
        }

        runtime.startCaptureServices()
    }

    private func canCapture(with permissions: PermissionSnapshot) -> Bool {
        config.enabled && permissions.requiredPermissionsGranted
    }

    private func updatePermissionMenu(with permissions: PermissionSnapshot) {
        menu.setPermission(
            accessibility: permissions.accessibility,
            inputMonitoring: permissions.inputMonitoring
        )
        settingsWindow.model.setPermission(
            accessibility: permissions.accessibility,
            inputMonitoring: permissions.inputMonitoring
        )
    }

    private func requestMissingPermissions() {
        PermissionSnapshot.current.requestMissingPrompts()
    }

    private func openSettings() {
        settingsWindow.update(config: config)
        settingsWindow.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func applyConfig(_ config: AppConfig) {
        self.config = config
        runtime.update(config: config)
    }
}
