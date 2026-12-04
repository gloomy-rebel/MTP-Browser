import Foundation

/// GetObjectInfo / SendObjectInfo dataset (PTP 5.5.2).
public struct ObjectInfo: Sendable, Equatable {
    public var storageID: UInt32 = 0
    public var objectFormat: ObjectFormat = .undefined
    public var protectionStatus: UInt16 = 0
    /// Object size, or 0xFFFFFFFF when it doesn't fit in 32 bits (query `ObjectSize`).
    public var compressedSize: UInt32 = 0
    public var thumbFormat: ObjectFormat = .undefined
    public var thumbCompressedSize: UInt32 = 0
    public var thumbPixWidth: UInt32 = 0
    public var thumbPixHeight: UInt32 = 0
    public var imagePixWidth: UInt32 = 0
    public var imagePixHeight: UInt32 = 0
    public var imageBitDepth: UInt32 = 0
    public var parentObject: UInt32 = 0
    public var associationType: UInt16 = 0
    public var associationDesc: UInt32 = 0
    public var sequenceNumber: UInt32 = 0
    public var filename: String = ""
    public var captureDate: String = ""
    public var modificationDate: String = ""
    public var keywords: String = ""

    public init() {}

    /// Convenience for SendObjectInfo.
    public init(filename: String, format: ObjectFormat, size: UInt64, parent: UInt32 = 0,
                storageID: UInt32 = 0, modified: Date? = nil) {
        self.filename = filename
        self.objectFormat = format
        self.compressedSize = size >= 0xFFFF_FFFF ? 0xFFFF_FFFF : UInt32(size)
        self.parentObject = parent
        self.storageID = storageID
        if format == .association {
            associationType = AssociationType.genericFolder.rawValue
        }
        if let modified {
            modificationDate = MTPDateTime.format(modified)
            captureDate = modificationDate
        }
    }

    public init(reader r: inout ByteReader) throws {
        storageID = try r.read()
        objectFormat = ObjectFormat(try r.read(UInt16.self))
        protectionStatus = try r.read()
        compressedSize = try r.read()
        thumbFormat = ObjectFormat(try r.read(UInt16.self))
        thumbCompressedSize = try r.read()
        thumbPixWidth = try r.read()
        thumbPixHeight = try r.read()
        imagePixWidth = try r.read()
        imagePixHeight = try r.read()
        imageBitDepth = try r.read()
        parentObject = try r.read()
        associationType = try r.read()
        associationDesc = try r.read()
        sequenceNumber = try r.read()
        filename = try r.readString()
        captureDate = try r.readString()
        modificationDate = try r.readString()
        keywords = try r.readString()
    }

    public func encode(into w: inout ByteWriter) {
        w.write(storageID)
        w.write(objectFormat.rawValue)
        w.write(protectionStatus)
        w.write(compressedSize)
        w.write(thumbFormat.rawValue)
        w.write(thumbCompressedSize)
        w.write(thumbPixWidth)
        w.write(thumbPixHeight)
        w.write(imagePixWidth)
        w.write(imagePixHeight)
        w.write(imageBitDepth)
        w.write(parentObject)
        w.write(associationType)
        w.write(associationDesc)
        w.write(sequenceNumber)
        w.write(string: filename)
        w.write(string: captureDate)
        w.write(string: modificationDate)
        w.write(string: keywords)
    }

    public var isFolder: Bool { objectFormat == .association }
    public var modified: Date? { MTPDateTime.parse(modificationDate) ?? MTPDateTime.parse(captureDate) }
    /// True when `compressedSize` is the 4 GiB sentinel and the real size must be queried.
    public var sizeIsTruncated: Bool { compressedSize == 0xFFFF_FFFF }
}
