/// GetDeviceInfo dataset (PTP 5.5.1).
public struct DeviceInfo: Sendable, Equatable {
    public var standardVersion: UInt16 = 100
    public var vendorExtensionID: UInt32 = 6  // 6 = Microsoft (MTP)
    public var vendorExtensionVersion: UInt16 = 100
    public var vendorExtensionDesc: String = ""
    public var functionalMode: UInt16 = 0
    public var operationsSupported: [OperationCode] = []
    public var eventsSupported: [EventCode] = []
    public var devicePropertiesSupported: [DevicePropertyCode] = []
    public var captureFormats: [ObjectFormat] = []
    public var playbackFormats: [ObjectFormat] = []
    public var manufacturer: String = ""
    public var model: String = ""
    public var deviceVersion: String = ""
    public var serialNumber: String = ""

    public init() {}

    public init(reader r: inout ByteReader) throws {
        standardVersion = try r.read()
        vendorExtensionID = try r.read()
        vendorExtensionVersion = try r.read()
        vendorExtensionDesc = try r.readString()
        functionalMode = try r.read()
        operationsSupported = try r.readCodes()
        eventsSupported = try r.readCodes()
        devicePropertiesSupported = try r.readCodes()
        captureFormats = try r.readCodes()
        playbackFormats = try r.readCodes()
        manufacturer = try r.readString()
        model = try r.readString()
        deviceVersion = try r.readString()
        serialNumber = try r.readString()
    }

    public func encode(into w: inout ByteWriter) {
        w.write(standardVersion)
        w.write(vendorExtensionID)
        w.write(vendorExtensionVersion)
        w.write(string: vendorExtensionDesc)
        w.write(functionalMode)
        w.write(codes: operationsSupported)
        w.write(codes: eventsSupported)
        w.write(codes: devicePropertiesSupported)
        w.write(codes: captureFormats)
        w.write(codes: playbackFormats)
        w.write(string: manufacturer)
        w.write(string: model)
        w.write(string: deviceVersion)
        w.write(string: serialNumber)
    }

    public func supports(_ op: OperationCode) -> Bool { operationsSupported.contains(op) }

    /// Parsed `vendorExtensionDesc`, e.g. `"microsoft.com: 1.0; android.com: 1.0;"` →
    /// `["microsoft.com": "1.0", "android.com": "1.0"]`.
    public var vendorExtensions: [String: String] {
        var out: [String: String] = [:]
        for part in vendorExtensionDesc.split(separator: ";") {
            let kv = part.split(separator: ":", maxSplits: 1)
            guard let key = kv.first?.trimmingCharacters(in: .whitespaces), !key.isEmpty else { continue }
            out[key] = kv.count > 1 ? kv[1].trimmingCharacters(in: .whitespaces) : ""
        }
        return out
    }

    /// True for Android's MTP stack (frameworks/av/media/mtp).
    public var isAndroid: Bool {
        vendorExtensionDesc.localizedCaseInsensitiveContains(AndroidOperation.vendorExtensionMarker)
    }

    /// True when the device advertises the Android extension *and* the given Android opcode.
    public func supportsAndroid(_ op: OperationCode) -> Bool { isAndroid && supports(op) }
}

import Foundation
