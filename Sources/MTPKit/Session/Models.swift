import Foundation

/// An event reported by the responder.
public struct MTPEvent: Sendable, Equatable, CustomStringConvertible {
    public var code: EventCode
    public var transactionID: UInt32
    public var parameters: [UInt32]

    public init(code: EventCode, transactionID: UInt32 = 0, parameters: [UInt32] = []) {
        self.code = code
        self.transactionID = transactionID
        self.parameters = parameters
    }

    public init(_ container: Container) {
        self.init(code: EventCode(container.code), transactionID: container.transactionID,
                  parameters: container.parameters)
    }

    public var description: String {
        let p = parameters.map { "0x" + String($0, radix: 16) }.joined(separator: ", ")
        return "\(code)" + (p.isEmpty ? "" : " [\(p)]")
    }
}

/// A storage (volume) on the device.
public struct MTPStorage: Sendable, Hashable, Identifiable {
    public let id: UInt32
    public var info: StorageInfo
    /// Unique, path-safe display name (the storage description, de-duplicated).
    public var name: String

    public init(id: UInt32, info: StorageInfo, name: String) {
        self.id = id
        self.info = info
        self.name = name
    }
}


/// A file or folder on the device.
public struct MTPObject: Sendable, Hashable, Identifiable {
    /// Root of a storage, used as the parent handle of top-level objects.
    public static let rootHandle: UInt32 = 0xFFFF_FFFF

    public let id: UInt32
    public var storageID: UInt32
    public var parent: UInt32
    public var name: String
    public var format: ObjectFormat
    public var size: UInt64
    public var modified: Date?

    public var handle: UInt32 { id }
    public var isFolder: Bool { format == .association }

    public init(handle: UInt32, storageID: UInt32, parent: UInt32, name: String,
                format: ObjectFormat, size: UInt64, modified: Date?) {
        self.id = handle
        self.storageID = storageID
        self.parent = parent
        self.name = name
        self.format = format
        self.size = size
        self.modified = modified
    }

    init(handle: UInt32, info: ObjectInfo, size: UInt64? = nil) {
        self.init(
            handle: handle, storageID: info.storageID,
            parent: info.parentObject == 0 ? Self.rootHandle : info.parentObject,
            name: info.filename, format: info.objectFormat,
            size: size ?? UInt64(info.compressedSize), modified: info.modified)
    }

    /// Builds an object from a GetObjectPropList result; nil when the filename is missing.
    init?(handle: UInt32, properties p: [ObjectPropertyCode: MTPValue]) {
        guard let name = p[.objectFileName]?.stringValue else { return nil }
        let parent = UInt32(truncatingIfNeeded: p[.parentObject]?.integerValue ?? 0)
        self.init(
            handle: handle,
            storageID: UInt32(truncatingIfNeeded: p[.storageID]?.integerValue ?? 0),
            parent: parent == 0 ? Self.rootHandle : parent,
            name: name,
            format: ObjectFormat(UInt16(truncatingIfNeeded: p[.objectFormat]?.integerValue ?? 0x3000)),
            size: p[.objectSize]?.integerValue ?? 0,
            modified: (p[.dateModified]?.stringValue).flatMap(MTPDateTime.parse)
                ?? (p[.dateCreated]?.stringValue).flatMap(MTPDateTime.parse))
    }
}
