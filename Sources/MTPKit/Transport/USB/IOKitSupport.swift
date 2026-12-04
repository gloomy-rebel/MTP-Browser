import Foundation
import IOKit

/// IOReturn values that are defined through function-like C macros and therefore aren't
/// imported into Swift.
enum IOReturnCode {
    static let success: Int32 = 0
    static let noDevice = Int32(bitPattern: 0xE000_02C0)
    static let exclusiveAccess = Int32(bitPattern: 0xE000_02C5)
    static let notOpen = Int32(bitPattern: 0xE000_02CD)
    static let timeout = Int32(bitPattern: 0xE000_02D6)
    static let offline = Int32(bitPattern: 0xE000_02DE)
    static let underrun = Int32(bitPattern: 0xE000_02E7)
    static let overrun = Int32(bitPattern: 0xE000_02E8)
    static let aborted = Int32(bitPattern: 0xE000_02EB)
    static let notResponding = Int32(bitPattern: 0xE000_02ED)
    static let notPermitted = Int32(bitPattern: 0xE000_02E2)
    static let notPrivileged = Int32(bitPattern: 0xE000_02C1)
    static let usbPipeStalled = Int32(bitPattern: 0xE000_404F)
    static let usbTransactionTimeout = Int32(bitPattern: 0xE000_4051)

    static func of(_ error: Error) -> Int32 { Int32(truncatingIfNeeded: (error as NSError).code) }
}

/// kIOMessageServiceIsTerminated (iokit_common_msg(0x010)).
let kIOMessageServiceIsTerminatedValue: UInt32 = 0xE000_0010

enum Registry {
    static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
    }

    static func int(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        (property(entry, key) as? NSNumber)?.intValue
    }

    static func string(_ entry: io_registry_entry_t, _ keys: String...) -> String? {
        for key in keys {
            if let s = property(entry, key) as? String, !s.isEmpty { return s }
        }
        return nil
    }

    static func name(_ entry: io_registry_entry_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 128)
        let kr = buffer.withUnsafeMutableBufferPointer { IORegistryEntryGetName(entry, $0.baseAddress!) }
        guard kr == KERN_SUCCESS else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func entryID(_ entry: io_registry_entry_t) -> UInt64? {
        var id: UInt64 = 0
        return IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS ? id : nil
    }

    static func parent(_ entry: io_registry_entry_t) -> io_registry_entry_t? {
        var parent: io_registry_entry_t = 0
        return IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS ? parent : nil
    }

    static func service(withEntryID id: UInt64) -> io_service_t? {
        guard let matching = IORegistryEntryIDMatching(id) else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        return service == 0 ? nil : service
    }
}
