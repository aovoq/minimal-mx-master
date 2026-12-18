import CoreGraphics
import Foundation
import IOKit.hid

/// Which physical device produced a CGEvent.
///
/// CGEvent has no public device field, so this reads the IOHIDEvent behind the
/// CGEvent (private `CGEventCopyIOHIDEvent`) and takes its sender ID, which is
/// the registry entry ID of the HID event service. Every lookup fails closed:
/// if anything is missing we report "unknown" and callers leave the event alone.
public struct InputDeviceIdentity: Equatable {
    public var vendorID: Int?
    public var productID: Int?
    public var product: String?

    public var isLogitech: Bool {
        vendorID == LogitechDeviceCatalog.vendorID
    }

    public static func of(_ event: CGEvent) -> InputDeviceIdentity? {
        guard let senderID = senderID(of: event) else { return nil }
        return identity(senderID: senderID)
    }

    public static func identity(senderID: UInt64) -> InputDeviceIdentity? {
        resolver.identity(senderID: senderID)
    }

    /// Movement, left/right clicks and scrolling carry a sender ID; the extra
    /// buttons (otherMouseDown/Up) do not, at least on macOS 27.
    public static func senderID(of event: CGEvent) -> UInt64? {
        guard
            let copyHIDEvent = PrivateSymbols.copyIOHIDEvent,
            let getSenderID = PrivateSymbols.getSenderID,
            let hidEvent = copyHIDEvent(event)
        else { return nil }
        let id = getSenderID(hidEvent.takeUnretainedValue())
        hidEvent.release()
        return id == 0 ? nil : id
    }

    private static let resolver = Resolver()

    private final class Resolver {
        private let lock = NSLock()
        private var cache: [UInt64: InputDeviceIdentity?] = [:]

        func identity(senderID: UInt64) -> InputDeviceIdentity? {
            if let cached = lock.withLock({ cache[senderID] }) {
                return cached
            }
            // Only successes are cached, so a device that was still settling
            // gets another try on its next press.
            guard let resolved = Self.lookup(senderID: senderID) else { return nil }
            lock.withLock { cache[senderID] = resolved }
            return resolved
        }

        private static func lookup(senderID: UInt64) -> InputDeviceIdentity? {
            guard let matching = IORegistryEntryIDMatching(senderID) else { return nil }
            let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
            guard service != IO_OBJECT_NULL else { return nil }
            defer { IOObjectRelease(service) }

            func property(_ key: String) -> CFTypeRef? {
                IORegistryEntrySearchCFProperty(
                    service,
                    kIOServicePlane,
                    key as CFString,
                    kCFAllocatorDefault,
                    IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
                )
            }

            let identity = InputDeviceIdentity(
                vendorID: (property(kIOHIDVendorIDKey) as? NSNumber)?.intValue,
                productID: (property(kIOHIDProductIDKey) as? NSNumber)?.intValue,
                product: property(kIOHIDProductKey) as? String
            )
            return identity.vendorID == nil ? nil : identity
        }
    }
}

private enum PrivateSymbols {
    typealias CopyIOHIDEvent = @convention(c) (CGEvent) -> Unmanaged<CFTypeRef>?
    typealias GetSenderID = @convention(c) (CFTypeRef) -> UInt64

    static let handle = dlopen(nil, RTLD_NOW)

    static let copyIOHIDEvent: CopyIOHIDEvent? = dlsym(handle, "CGEventCopyIOHIDEvent")
        .map { unsafeBitCast($0, to: CopyIOHIDEvent.self) }

    static let getSenderID: GetSenderID? = dlsym(handle, "IOHIDEventGetSenderID")
        .map { unsafeBitCast($0, to: GetSenderID.self) }
}
