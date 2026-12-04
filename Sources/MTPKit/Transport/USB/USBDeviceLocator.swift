import Foundation
import IOKit
import IOUSBHost

/// A USB interface that speaks PTP/MTP, discovered from the IORegistry. Discovery never
/// opens the interface, so listing works even while another process owns the device.
public struct MTPDeviceDescriptor: Sendable, Hashable, Identifiable, CustomStringConvertible {
    public enum Detection: String, Sendable {
        /// bInterfaceClass 6 / subclass 1 / protocol 1 (USB Still Image Capture, i.e. PTP).
        case stillImageClass
        /// The interface string descriptor is "MTP" (Android uses vendor class 0xFF).
        case mtpInterfaceString
        /// The Microsoft OS descriptor's extended compat ID is "MTP".
        case microsoftOSDescriptor
    }

    /// IORegistry entry ID of the interface; stable while the device stays connected.
    public let id: UInt64
    public let vendorID: UInt16
    public let productID: UInt16
    public let manufacturer: String?
    public let product: String?
    public let serialNumber: String?
    public let interfaceName: String?
    public let interfaceNumber: UInt8
    public let interfaceClass: UInt8
    public let interfaceSubClass: UInt8
    public let interfaceProtocol: UInt8
    public let locationID: UInt32
    public let detection: Detection

    public var displayName: String {
        [manufacturer, product].compactMap { $0 }.joined(separator: " ").nonEmpty
            ?? String(format: "USB device %04x:%04x", vendorID, productID)
    }

    public var description: String {
        String(
            format: "%@ [%04x:%04x] serial=%@ location=0x%08x interface=%d (%@)",
            displayName, vendorID, productID, serialNumber ?? "-", locationID, interfaceNumber,
            detection.rawValue)
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// Finds MTP/PTP interfaces and reports hot-plug changes.
public final class USBDeviceLocator: @unchecked Sendable {
    public enum Change: Sendable {
        case attached(MTPDeviceDescriptor)
        case detached(id: UInt64)
    }

    /// When true, vendor-class interfaces that aren't named "MTP" are probed with the Microsoft
    /// OS descriptor requests. This briefly opens the interface, so it's off by default.
    public let probeMicrosoftOSDescriptors: Bool

    private let queue = DispatchQueue(label: "rebel.gloomy.MTPKit.USBDeviceLocator")
    private var notifyPort: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var handler: (@Sendable (Change) -> Void)?
    private var known: Set<UInt64> = []

    public init(probeMicrosoftOSDescriptors: Bool = false) {
        self.probeMicrosoftOSDescriptors = probeMicrosoftOSDescriptors
        queue.setSpecific(key: Self.queueKey, value: true)
    }

    deinit { stop() }

    // MARK: One-shot scan

    /// All currently connected MTP/PTP interfaces.
    public func devices() -> [MTPDeviceDescriptor] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching(kIOUSBHostInterfaceClassName),
            IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [MTPDeviceDescriptor] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let d = classify(service) { result.append(d) }
        }
        return result.sorted { ($0.locationID, $0.interfaceNumber) < ($1.locationID, $1.interfaceNumber) }
    }

    public static func devices(probeMicrosoftOSDescriptors: Bool = false) -> [MTPDeviceDescriptor] {
        USBDeviceLocator(probeMicrosoftOSDescriptors: probeMicrosoftOSDescriptors).devices()
    }

    // MARK: Hot-plug

    /// Starts IOKit matching notifications. `handler` is called on a private queue, first with
    /// `.attached` for every device already present.
    public func startMonitoring(_ handler: @escaping @Sendable (Change) -> Void) {
        queue.sync {
            guard notifyPort == nil else { return }
            self.handler = handler
            let port = IONotificationPortCreate(kIOMainPortDefault)
            IONotificationPortSetDispatchQueue(port, queue)
            notifyPort = port
            let refcon = Unmanaged.passUnretained(self).toOpaque()

            let attachedCallback: IOServiceMatchingCallback = { refcon, iterator in
                let me = Unmanaged<USBDeviceLocator>.fromOpaque(refcon!).takeUnretainedValue()
                me.drain(iterator, attached: true)
            }
            let detachedCallback: IOServiceMatchingCallback = { refcon, iterator in
                let me = Unmanaged<USBDeviceLocator>.fromOpaque(refcon!).takeUnretainedValue()
                me.drain(iterator, attached: false)
            }
            for (type, callback) in [
                (kIOFirstMatchNotification, attachedCallback), (kIOTerminatedNotification, detachedCallback),
            ] {
                var iterator: io_iterator_t = 0
                let matching = IOServiceMatching(kIOUSBHostInterfaceClassName)
                if IOServiceAddMatchingNotification(port, type, matching, callback, refcon, &iterator) == KERN_SUCCESS {
                    iterators.append(iterator)
                    drain(iterator, attached: type == kIOFirstMatchNotification)
                }
            }
        }
    }

    public func stop() {
        let work = {
            for it in self.iterators { IOObjectRelease(it) }
            self.iterators.removeAll()
            if let port = self.notifyPort { IONotificationPortDestroy(port) }
            self.notifyPort = nil
            self.handler = nil
            self.known.removeAll()
        }
        if DispatchQueue.getSpecific(key: Self.queueKey) != nil { work() } else { queue.sync(execute: work) }
    }

    private static let queueKey = DispatchSpecificKey<Bool>()

    private func drain(_ iterator: io_iterator_t, attached: Bool) {
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if attached {
                if let d = classify(service), !known.contains(d.id) {
                    known.insert(d.id)
                    handler?(.attached(d))
                }
            } else if let id = Registry.entryID(service), known.remove(id) != nil {
                handler?(.detached(id: id))
            }
        }
    }

    // MARK: Classification

    func classify(_ service: io_service_t) -> MTPDeviceDescriptor? {
        guard let id = Registry.entryID(service) else { return nil }
        let cls = UInt8(truncatingIfNeeded: Registry.int(service, "bInterfaceClass") ?? 0)
        let sub = UInt8(truncatingIfNeeded: Registry.int(service, "bInterfaceSubClass") ?? 0)
        let proto = UInt8(truncatingIfNeeded: Registry.int(service, "bInterfaceProtocol") ?? 0)
        let number = UInt8(truncatingIfNeeded: Registry.int(service, "bInterfaceNumber") ?? 0)
        let endpoints = Registry.int(service, "bNumEndpoints")
        var interfaceName = Registry.string(service, "kUSBString", "USB Interface Name")
        if interfaceName == nil, let n = Registry.name(service), n != kIOUSBHostInterfaceClassName {
            interfaceName = n
        }

        let detection: MTPDeviceDescriptor.Detection
        if cls == 6, sub == 1, proto == 1 {
            detection = .stillImageClass
        } else if let name = interfaceName, name.range(of: "MTP", options: .caseInsensitive) != nil {
            detection = .mtpInterfaceString
        } else if probeMicrosoftOSDescriptors, cls == 0xFF, endpoints == nil || endpoints == 3,
            MicrosoftOSDescriptor.probeIsMTP(service: service, interfaceNumber: number)
        {
            detection = .microsoftOSDescriptor
        } else {
            return nil
        }

        let device = Registry.parent(service)
        defer { if let device { IOObjectRelease(device) } }
        func d(_ keys: String...) -> String? {
            guard let device else { return nil }
            for k in keys { if let s = Registry.string(device, k) { return s } }
            return nil
        }
        return MTPDeviceDescriptor(
            id: id,
            vendorID: UInt16(truncatingIfNeeded: device.flatMap { Registry.int($0, "idVendor") } ?? 0),
            productID: UInt16(truncatingIfNeeded: device.flatMap { Registry.int($0, "idProduct") } ?? 0),
            manufacturer: d("kUSBVendorString", "USB Vendor Name"),
            product: d("kUSBProductString", "USB Product Name"),
            serialNumber: d("kUSBSerialNumberString", "USB Serial Number"),
            interfaceName: interfaceName,
            interfaceNumber: number,
            interfaceClass: cls, interfaceSubClass: sub, interfaceProtocol: proto,
            locationID: UInt32(truncatingIfNeeded: device.flatMap { Registry.int($0, "locationID") } ?? 0),
            detection: detection)
    }
}
