/// GetStorageInfo dataset (PTP 5.5.3).
public struct StorageInfo: Sendable, Hashable {
    public var storageType: UInt16 = StorageType.fixedRAM.rawValue
    public var filesystemType: UInt16 = FilesystemType.genericHierarchical.rawValue
    public var accessCapability: UInt16 = AccessCapability.readWrite.rawValue
    public var maxCapacity: UInt64 = 0
    public var freeSpaceInBytes: UInt64 = 0
    public var freeSpaceInObjects: UInt32 = 0xFFFF_FFFF
    public var storageDescription: String = ""
    public var volumeIdentifier: String = ""

    public init() {}

    public init(reader r: inout ByteReader) throws {
        storageType = try r.read()
        filesystemType = try r.read()
        accessCapability = try r.read()
        maxCapacity = try r.read()
        freeSpaceInBytes = try r.read()
        freeSpaceInObjects = try r.read()
        storageDescription = try r.readString()
        volumeIdentifier = try r.readString()
    }

    public func encode(into w: inout ByteWriter) {
        w.write(storageType)
        w.write(filesystemType)
        w.write(accessCapability)
        w.write(maxCapacity)
        w.write(freeSpaceInBytes)
        w.write(freeSpaceInObjects)
        w.write(string: storageDescription)
        w.write(string: volumeIdentifier)
    }

    public var type: StorageType? { StorageType(rawValue: storageType) }
    public var access: AccessCapability? { AccessCapability(rawValue: accessCapability) }
    public var isReadOnly: Bool { accessCapability != AccessCapability.readWrite.rawValue }
}
