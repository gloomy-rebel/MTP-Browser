/// MTP object property codes (MTP 1.1 Appendix B).
public struct ObjectPropertyCode: MTPCode {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let storageID: Self = 0xDC01
    public static let objectFormat: Self = 0xDC02
    public static let protectionStatus: Self = 0xDC03
    public static let objectSize: Self = 0xDC04
    public static let associationType: Self = 0xDC05
    public static let associationDesc: Self = 0xDC06
    public static let objectFileName: Self = 0xDC07
    public static let dateCreated: Self = 0xDC08
    public static let dateModified: Self = 0xDC09
    public static let keywords: Self = 0xDC0A
    public static let parentObject: Self = 0xDC0B
    public static let allowedFolderContents: Self = 0xDC0C
    public static let hidden: Self = 0xDC0D
    public static let systemObject: Self = 0xDC0E
    public static let persistentUniqueObjectIdentifier: Self = 0xDC41
    public static let syncID: Self = 0xDC42
    public static let propertyBag: Self = 0xDC43
    public static let name: Self = 0xDC44
    public static let createdBy: Self = 0xDC45
    public static let artist: Self = 0xDC46
    public static let dateAuthored: Self = 0xDC47
    public static let description_: Self = 0xDC48
    public static let urlReference: Self = 0xDC49
    public static let languageLocale: Self = 0xDC4A
    public static let copyrightInformation: Self = 0xDC4B
    public static let source: Self = 0xDC4C
    public static let originLocation: Self = 0xDC4D
    public static let dateAdded: Self = 0xDC4E
    public static let nonConsumable: Self = 0xDC4F
    public static let corruptOrUnplayable: Self = 0xDC50
    public static let producerSerialNumber: Self = 0xDC51
    public static let representativeSampleFormat: Self = 0xDC81
    public static let representativeSampleSize: Self = 0xDC82
    public static let representativeSampleHeight: Self = 0xDC83
    public static let representativeSampleWidth: Self = 0xDC84
    public static let representativeSampleDuration: Self = 0xDC85
    public static let representativeSampleData: Self = 0xDC86
    public static let width: Self = 0xDC87
    public static let height: Self = 0xDC88
    public static let duration: Self = 0xDC89
    public static let rating: Self = 0xDC8A
    public static let track: Self = 0xDC8B
    public static let genre: Self = 0xDC8C
    public static let credits: Self = 0xDC8D
    public static let lyrics: Self = 0xDC8E
    public static let subscriptionContentID: Self = 0xDC8F
    public static let producedBy: Self = 0xDC90
    public static let useCount: Self = 0xDC91
    public static let skipCount: Self = 0xDC92
    public static let lastAccessed: Self = 0xDC93
    public static let parentalRating: Self = 0xDC94
    public static let metaGenre: Self = 0xDC95
    public static let composer: Self = 0xDC96
    public static let effectiveRating: Self = 0xDC97
    public static let subtitle: Self = 0xDC98
    public static let originalReleaseDate: Self = 0xDC99
    public static let albumName: Self = 0xDC9A
    public static let albumArtist: Self = 0xDC9B
    public static let mood: Self = 0xDC9C
    public static let drmStatus: Self = 0xDC9D
    public static let subDescription: Self = 0xDC9E
    public static let isCropped: Self = 0xDCD1
    public static let isColourCorrected: Self = 0xDCD2
    public static let imageBitDepth: Self = 0xDCD3
    public static let fNumber: Self = 0xDCD4
    public static let exposureTime: Self = 0xDCD5
    public static let exposureIndex: Self = 0xDCD6
    public static let displayName: Self = 0xDCE0
    public static let totalBitRate: Self = 0xDE91
    public static let bitrateType: Self = 0xDE92
    public static let sampleRate: Self = 0xDE93
    public static let numberOfChannels: Self = 0xDE94
    public static let audioBitDepth: Self = 0xDE95
    public static let scanType: Self = 0xDE97
    public static let audioWAVECodec: Self = 0xDE99
    public static let audioBitRate: Self = 0xDE9A
    public static let videoFourCCCodec: Self = 0xDE9B
    public static let videoBitRate: Self = 0xDE9C
    public static let framesPerThousandSeconds: Self = 0xDE9D
    public static let keyFrameDistance: Self = 0xDE9E
    public static let bufferSize: Self = 0xDE9F
    public static let encodingQuality: Self = 0xDEA0
    public static let encodingProfile: Self = 0xDEA1

    public static let names: [UInt16: String] = [
        0xDC01: "StorageID", 0xDC02: "ObjectFormat", 0xDC03: "ProtectionStatus",
        0xDC04: "ObjectSize", 0xDC05: "AssociationType", 0xDC06: "AssociationDesc",
        0xDC07: "ObjectFileName", 0xDC08: "DateCreated", 0xDC09: "DateModified",
        0xDC0A: "Keywords", 0xDC0B: "ParentObject", 0xDC0C: "AllowedFolderContents",
        0xDC0D: "Hidden", 0xDC0E: "SystemObject", 0xDC41: "PersistentUniqueObjectIdentifier",
        0xDC42: "SyncID", 0xDC43: "PropertyBag", 0xDC44: "Name", 0xDC45: "CreatedBy",
        0xDC46: "Artist", 0xDC47: "DateAuthored", 0xDC48: "Description", 0xDC49: "URLReference",
        0xDC4A: "LanguageLocale", 0xDC4B: "CopyrightInformation", 0xDC4C: "Source",
        0xDC4D: "OriginLocation", 0xDC4E: "DateAdded", 0xDC4F: "NonConsumable",
        0xDC50: "CorruptOrUnplayable", 0xDC51: "ProducerSerialNumber",
        0xDC81: "RepresentativeSampleFormat", 0xDC82: "RepresentativeSampleSize",
        0xDC83: "RepresentativeSampleHeight", 0xDC84: "RepresentativeSampleWidth",
        0xDC85: "RepresentativeSampleDuration", 0xDC86: "RepresentativeSampleData",
        0xDC87: "Width", 0xDC88: "Height", 0xDC89: "Duration", 0xDC8A: "Rating", 0xDC8B: "Track",
        0xDC8C: "Genre", 0xDC8D: "Credits", 0xDC8E: "Lyrics", 0xDC8F: "SubscriptionContentID",
        0xDC90: "ProducedBy", 0xDC91: "UseCount", 0xDC92: "SkipCount", 0xDC93: "LastAccessed",
        0xDC94: "ParentalRating", 0xDC95: "MetaGenre", 0xDC96: "Composer",
        0xDC97: "EffectiveRating", 0xDC98: "Subtitle", 0xDC99: "OriginalReleaseDate",
        0xDC9A: "AlbumName", 0xDC9B: "AlbumArtist", 0xDC9C: "Mood", 0xDC9D: "DRMStatus",
        0xDC9E: "SubDescription", 0xDCD1: "IsCropped", 0xDCD2: "IsColourCorrected",
        0xDCD3: "ImageBitDepth", 0xDCD4: "Fnumber", 0xDCD5: "ExposureTime",
        0xDCD6: "ExposureIndex", 0xDCE0: "DisplayName", 0xDE91: "TotalBitRate",
        0xDE92: "BitrateType", 0xDE93: "SampleRate", 0xDE94: "NumberOfChannels",
        0xDE95: "AudioBitDepth", 0xDE97: "ScanType", 0xDE99: "AudioWAVECodec",
        0xDE9A: "AudioBitRate", 0xDE9B: "VideoFourCCCodec", 0xDE9C: "VideoBitRate",
        0xDE9D: "FramesPerThousandSeconds", 0xDE9E: "KeyFrameDistance", 0xDE9F: "BufferSize",
        0xDEA0: "EncodingQuality", 0xDEA1: "EncodingProfile",
    ]
}

/// PTP/MTP device property codes.
public struct DevicePropertyCode: MTPCode {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let batteryLevel: Self = 0x5001
    public static let functionalMode: Self = 0x5002
    public static let imageSize: Self = 0x5003
    public static let compressionSetting: Self = 0x5004
    public static let whiteBalance: Self = 0x5005
    public static let rgbGain: Self = 0x5006
    public static let fNumber: Self = 0x5007
    public static let focalLength: Self = 0x5008
    public static let focusDistance: Self = 0x5009
    public static let focusMode: Self = 0x500A
    public static let exposureMeteringMode: Self = 0x500B
    public static let flashMode: Self = 0x500C
    public static let exposureTime: Self = 0x500D
    public static let exposureProgramMode: Self = 0x500E
    public static let exposureIndex: Self = 0x500F
    public static let exposureBiasCompensation: Self = 0x5010
    public static let dateTime: Self = 0x5011
    // MTP
    public static let synchronizationPartner: Self = 0xD401
    public static let deviceFriendlyName: Self = 0xD402
    public static let volume: Self = 0xD403
    public static let supportedFormatsOrdered: Self = 0xD404
    public static let deviceIcon: Self = 0xD405
    public static let sessionInitiatorVersionInfo: Self = 0xD406
    public static let perceivedDeviceType: Self = 0xD407
    public static let playbackRate: Self = 0xD410
    public static let playbackObject: Self = 0xD411
    public static let playbackContainerIndex: Self = 0xD412
    public static let playbackPosition: Self = 0xD413

    public static let names: [UInt16: String] = [
        0x5001: "BatteryLevel", 0x5002: "FunctionalMode", 0x5003: "ImageSize",
        0x5004: "CompressionSetting", 0x5005: "WhiteBalance", 0x5006: "RGBGain",
        0x5007: "FNumber", 0x5008: "FocalLength", 0x5009: "FocusDistance", 0x500A: "FocusMode",
        0x500B: "ExposureMeteringMode", 0x500C: "FlashMode", 0x500D: "ExposureTime",
        0x500E: "ExposureProgramMode", 0x500F: "ExposureIndex",
        0x5010: "ExposureBiasCompensation", 0x5011: "DateTime",
        0xD401: "SynchronizationPartner", 0xD402: "DeviceFriendlyName", 0xD403: "Volume",
        0xD404: "SupportedFormatsOrdered", 0xD405: "DeviceIcon",
        0xD406: "SessionInitiatorVersionInfo", 0xD407: "PerceivedDeviceType",
        0xD410: "PlaybackRate", 0xD411: "PlaybackObject", 0xD412: "PlaybackContainerIndex",
        0xD413: "PlaybackPosition",
    ]
}
