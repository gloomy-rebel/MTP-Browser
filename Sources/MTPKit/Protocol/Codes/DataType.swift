/// PTP datatype codes used by property descriptions and ObjectPropList entries.
public struct DataType: MTPCode {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let undefined: Self = 0x0000
    public static let int8: Self = 0x0001
    public static let uint8: Self = 0x0002
    public static let int16: Self = 0x0003
    public static let uint16: Self = 0x0004
    public static let int32: Self = 0x0005
    public static let uint32: Self = 0x0006
    public static let int64: Self = 0x0007
    public static let uint64: Self = 0x0008
    public static let int128: Self = 0x0009
    public static let uint128: Self = 0x000A
    public static let string: Self = 0xFFFF

    /// Array of `element` (`0x4000 | element`).
    public static func array(of element: DataType) -> DataType { DataType(0x4000 | element.rawValue) }

    public var isArray: Bool { rawValue & 0xF000 == 0x4000 }
    public var elementType: DataType { DataType(rawValue & 0x0FFF) }

    /// Byte size of a scalar integer type, nil for strings/arrays/unknown.
    public var scalarSize: Int? {
        switch self {
        case .int8, .uint8: 1
        case .int16, .uint16: 2
        case .int32, .uint32: 4
        case .int64, .uint64: 8
        case .int128, .uint128: 16
        default: nil
        }
    }

    public static let names: [UInt16: String] = {
        let base: [UInt16: String] = [
            0x0000: "UNDEF", 0x0001: "INT8", 0x0002: "UINT8", 0x0003: "INT16", 0x0004: "UINT16",
            0x0005: "INT32", 0x0006: "UINT32", 0x0007: "INT64", 0x0008: "UINT64",
            0x0009: "INT128", 0x000A: "UINT128",
        ]
        var all = base
        for (k, v) in base where k != 0 { all[0x4000 | k] = "A" + v }
        all[0xFFFF] = "STR"
        return all
    }()
}

/// StorageInfo.storageType
public enum StorageType: UInt16, Sendable, CustomStringConvertible {
    case undefined = 0, fixedROM = 1, removableROM = 2, fixedRAM = 3, removableRAM = 4
    public var description: String {
        switch self {
        case .undefined: "Undefined"
        case .fixedROM: "Fixed ROM"
        case .removableROM: "Removable ROM"
        case .fixedRAM: "Fixed RAM"
        case .removableRAM: "Removable RAM"
        }
    }
}

/// StorageInfo.filesystemType
public enum FilesystemType: UInt16, Sendable {
    case undefined = 0, genericFlat = 1, genericHierarchical = 2, dcf = 3
}

/// StorageInfo.accessCapability
public enum AccessCapability: UInt16, Sendable, CustomStringConvertible {
    case readWrite = 0, readOnlyWithoutDeletion = 1, readOnlyWithDeletion = 2
    public var description: String {
        switch self {
        case .readWrite: "read-write"
        case .readOnlyWithoutDeletion: "read-only"
        case .readOnlyWithDeletion: "read-only (delete allowed)"
        }
    }
}

/// Container types of the USB Still Image Capture Device "generic container".
public enum ContainerType: UInt16, Sendable {
    case undefined = 0, command = 1, data = 2, response = 3, event = 4
}
