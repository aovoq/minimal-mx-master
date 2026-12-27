import CoreGraphics
import Foundation

enum SpaceDirection: Equatable {
    case left
    case right

    /// Key in com.apple.symbolichotkeys for "Move left/right a space".
    var symbolicHotKeyID: String { self == .left ? "79" : "81" }

    var defaultShortcut: Shortcut { Shortcut(keys: ["ctrl", self == .left ? "left" : "right"]) }
}

extension SpaceDirection {
    /// The direction `shortcut` moves in, going by the user's keyboard
    /// settings. nil when macOS would not change Space for it, so a shortcut
    /// that was turned off or reassigned still reaches the focused app.
    init?(shortcut: Shortcut, hotKeys: [String: Any]?) {
        for direction in [SpaceDirection.left, .right]
        where direction.matches(shortcut, hotKeys: hotKeys) {
            self = direction
            return
        }
        return nil
    }

    static func systemHotKeys() -> [String: Any]? {
        UserDefaults(suiteName: "com.apple.symbolichotkeys")?
            .dictionary(forKey: "AppleSymbolicHotKeys")
    }

    private func matches(_ shortcut: Shortcut, hotKeys: [String: Any]?) -> Bool {
        // macOS only writes an entry once it differs from the default.
        guard let entry = hotKeys?[symbolicHotKeyID] as? [String: Any] else {
            return shortcut == defaultShortcut
        }
        guard (entry["enabled"] as? NSNumber)?.boolValue ?? true else { return false }
        guard let value = entry["value"] as? [String: Any] else {
            return shortcut == defaultShortcut
        }
        guard
            let parameters = value["parameters"] as? [NSNumber], parameters.count == 3,
            let assigned = Shortcut(
                keyCode: parameters[1].uint16Value,
                flags: CGEventFlags(rawValue: parameters[2].uint64Value)
            )
        else { return false }
        return shortcut == assigned
    }
}
