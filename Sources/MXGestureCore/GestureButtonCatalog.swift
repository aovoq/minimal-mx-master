import Foundation

public enum GestureButtonCatalog {
    public enum Group: String, CaseIterable, Equatable {
        /// Logitech HID++ mouse (MX Master). Buttons are diverted on the device.
        case mxMaster
        /// Any other mouse (e.g. Keychron). Buttons are caught in the event tap.
        case otherMouse

        public var title: String {
            switch self {
            case .mxMaster: return "MX Master"
            case .otherMouse: return "Other mouse"
            }
        }
    }

    public struct Option: Equatable {
        public var id: String
        public var title: String
        /// HID++ control IDs. Empty for other-mouse buttons.
        public var cids: [UInt16]
        public var group: Group = .mxMaster
        /// CGEvent `mouseEventButtonNumber` for other-mouse buttons.
        public var mouseButton: Int? = nil
        /// Button number to replay for a Native click. nil: the button has no
        /// click worth replaying (thumb gesture, Smart Shift) or replaying is
        /// unsafe (left, right).
        public var nativeButton: Int? = nil

        public var replayButton: Int? {
            nativeButton ?? mouseButton
        }

        /// Signal ID used for other-mouse buttons. These never reach a device.
        public var signalCID: UInt16? {
            mouseButton.map { GestureButtonCatalog.otherMouseCIDBase | UInt16($0) }
        }

        public var displayTitle: String {
            group == .mxMaster ? title : "\(group.title) \(title)"
        }
    }

    static let otherMouseCIDBase: UInt16 = 0xFE00

    public static let options: [Option] = [
        Option(id: "gesture", title: "Gesture", cids: ReprogControls.preferredGestureCIDs),
        Option(id: "back", title: "Back", cids: [0x0053], nativeButton: 3),
        Option(id: "forward", title: "Forward", cids: [0x0056], nativeButton: 4),
        Option(id: "left", title: "Left", cids: [0x0050]),
        Option(id: "middle", title: "Middle", cids: [0x0052], nativeButton: 2),
        Option(id: "right", title: "Right", cids: [0x0051]),
        Option(id: "smartShift", title: "Smart Shift", cids: [0x00C4]),
        Option(id: "otherMiddle", title: "Middle", cids: [], group: .otherMouse, mouseButton: 2),
        Option(id: "otherBack", title: "Back", cids: [], group: .otherMouse, mouseButton: 3),
        Option(id: "otherForward", title: "Forward", cids: [], group: .otherMouse, mouseButton: 4)
    ]

    public static func isOtherMouseSignal(_ cid: UInt16) -> Bool {
        cid & 0xFF00 == otherMouseCIDBase
    }

    public static func options(in group: Group) -> [Option] {
        options.filter { $0.group == group }
    }

    public static func otherMouseOption(button: Int) -> Option? {
        options.first { $0.group == .otherMouse && $0.mouseButton == button }
    }

    public static func option(id: String) -> Option? {
        options.first { $0.id == id }
    }

    public static func option(containingCID cid: UInt16) -> Option? {
        options.first { $0.cids.contains(cid) || $0.signalCID == cid }
    }

    public static func isSelected(_ option: Option, cids: [UInt16]) -> Bool {
        if cids.isEmpty {
            return option.id == "gesture"
        }
        return option.cids.contains { cids.contains($0) }
    }

    public static func cids(fromSelectedIDs ids: Set<String>) -> [UInt16] {
        options.filter { ids.contains($0.id) }.flatMap(\.cids)
    }

    public static func summary(cids: [UInt16]) -> String {
        let selected = options.filter { isSelected($0, cids: cids) }
        if !selected.isEmpty {
            return selected.map(\.title).joined(separator: ", ")
        }
        return cids.map { "0x\(String($0, radix: 16))" }.joined(separator: ", ")
    }

    public static func summary(config: AppConfig) -> String {
        let parts = options.compactMap { option -> String? in
            let action = config.assignment(forButtonID: option.id).action
            guard action != .default else { return nil }
            return "\(option.displayTitle): \(action.title)"
        }
        return parts.isEmpty ? "Default" : parts.joined(separator: ", ")
    }
}