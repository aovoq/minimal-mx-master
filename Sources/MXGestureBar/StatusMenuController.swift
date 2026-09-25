import AppKit
import MXGestureCore

final class StatusMenuController: NSObject {
    var onToggleEnabled: ((Bool) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let enabledItem = NSMenuItem()
    private let permissionItem = NSMenuItem()

    private var enabled: Bool

    init(config: AppConfig) {
        self.enabled = config.enabled
        super.init()
        buildMenu()
        statusItem.menu = menu
        statusItem.button?.image = NSImage(systemSymbolName: "computermouse", accessibilityDescription: "MX")
        statusItem.button?.image?.isTemplate = true
        setEnabled(config.enabled)
    }

    func setEnabled(_ enabled: Bool) {
        self.enabled = enabled
        enabledItem.title = enabled ? "Disable" : "Enable"
        statusItem.button?.contentTintColor = enabled ? nil : .disabledControlTextColor
    }

    func setHolding(_ holding: Bool) {
        if holding {
            statusItem.button?.contentTintColor = .controlAccentColor
        } else {
            statusItem.button?.contentTintColor = enabled ? nil : .disabledControlTextColor
        }
    }

    func setPermission(accessibility: Bool, inputMonitoring: Bool) {
        permissionItem.isHidden = accessibility && inputMonitoring
    }

    private func buildMenu() {
        enabledItem.target = self
        enabledItem.action = #selector(toggleEnabled)
        menu.addItem(enabledItem)

        permissionItem.title = "Permissions Required..."
        permissionItem.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
        permissionItem.target = self
        permissionItem.action = #selector(openSettings)
        permissionItem.isHidden = true
        menu.addItem(permissionItem)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let quit = NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func toggleEnabled() {
        onToggleEnabled?(!enabled)
    }

    @objc private func openSettings() {
        onOpenSettings?()
    }

    @objc private func quit() {
        onQuit?()
    }
}
