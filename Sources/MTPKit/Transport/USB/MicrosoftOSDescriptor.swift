import Foundation
import IOKit
import IOUSBHost

/// Microsoft OS 1.0 descriptors, which MTP devices (including Android) use to tell Windows
/// to bind its MTP driver to a vendor-class interface.
///
/// 1. GET_DESCRIPTOR(string, index 0xEE) → `"MSFT100"` signature + vendor request code.
/// 2. Vendor request (bRequest = that code, wIndex = 4) → Extended Compat ID descriptor whose
///    function sections carry an 8-byte compatible ID, `"MTP"` for MTP interfaces.
enum MicrosoftOSDescriptor {
    static let stringIndex: UInt16 = 0xEE
    static let extendedCompatIDIndex: UInt16 = 0x0004

    /// Parses the 0xEE string descriptor; returns the vendor code if the signature matches.
    static func vendorCode(fromStringDescriptor bytes: [UInt8]) -> UInt8? {
        guard bytes.count >= 18, bytes[1] == 0x03 else { return nil }
        let signature = String(decoding: stride(from: 2, to: 16, by: 2).map {
            UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8
        }, as: UTF16.self)
        return signature == "MSFT100" ? bytes[16] : nil
    }

    /// Parses an Extended Compat ID descriptor into (interface number, compatible ID) pairs.
    static func compatibleIDs(fromExtendedCompatID bytes: [UInt8]) -> [(UInt8, String)] {
        guard bytes.count >= 16 else { return [] }
        let count = Int(bytes[8])
        var out: [(UInt8, String)] = []
        for i in 0..<count {
            let base = 16 + i * 24
            guard base + 10 <= bytes.count else { break }
            let id = bytes[(base + 2)..<min(base + 10, bytes.count)].prefix { $0 != 0 }
            out.append((bytes[base], String(decoding: id, as: UTF8.self)))
        }
        return out
    }

    /// Opens the interface briefly (without seizing) and asks the device. Returns false on any
    /// failure, including when another client owns the interface.
    static func probeIsMTP(service: io_service_t, interfaceNumber: UInt8) -> Bool {
        guard
            let interface = try? IOUSBHostInterface(
                __ioService: service, options: [], queue: nil, interestHandler: nil)
        else { return false }
        defer { interface.destroy() }

        func request(_ type: UInt8, _ req: UInt8, value: UInt16, index: UInt16, length: Int) -> [UInt8]? {
            let data = NSMutableData(length: length)!
            var transferred = 0
            let setup = IOUSBDeviceRequest(
                bmRequestType: type, bRequest: req, wValue: value, wIndex: index, wLength: UInt16(length))
            guard (try? interface.__send(setup, data: data, bytesTransferred: &transferred, completionTimeout: 1)) != nil
            else { return nil }
            return [UInt8](data.prefix(transferred))
        }

        // Standard GET_DESCRIPTOR, string type (3), index 0xEE, language 0.
        guard let str = request(0x80, 0x06, value: 0x0300 | stringIndex, index: 0, length: 18),
            let code = vendorCode(fromStringDescriptor: str),
            // Vendor, device-to-host, device recipient.
            let compat = request(0xC0, code, value: 0, index: extendedCompatIDIndex, length: 40)
        else { return false }
        return compatibleIDs(fromExtendedCompatID: compat).contains {
            $0.0 == interfaceNumber && $0.1.uppercased().hasPrefix("MTP")
        }
    }
}
