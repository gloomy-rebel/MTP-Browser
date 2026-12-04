public struct ObjectFormat: MTPCode {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    // Ancillary (PTP)
    public static let undefined: Self = 0x3000
    public static let association: Self = 0x3001  // folder
    public static let script: Self = 0x3002
    public static let executable: Self = 0x3003
    public static let text: Self = 0x3004
    public static let html: Self = 0x3005
    public static let dpof: Self = 0x3006
    public static let aiff: Self = 0x3007
    public static let wav: Self = 0x3008
    public static let mp3: Self = 0x3009
    public static let avi: Self = 0x300A
    public static let mpeg: Self = 0x300B
    public static let asf: Self = 0x300C
    // Images (PTP)
    public static let undefinedImage: Self = 0x3800
    public static let exifJPEG: Self = 0x3801
    public static let tiffEP: Self = 0x3802
    public static let flashPix: Self = 0x3803
    public static let bmp: Self = 0x3804
    public static let ciff: Self = 0x3805
    public static let gif: Self = 0x3807
    public static let jfif: Self = 0x3808
    public static let cd: Self = 0x3809
    public static let pict: Self = 0x380A
    public static let png: Self = 0x380B
    public static let tiff: Self = 0x380D
    public static let tiffIT: Self = 0x380E
    public static let jp2: Self = 0x380F
    public static let jpx: Self = 0x3810
    public static let dng: Self = 0x3811
    public static let heif: Self = 0x3812  // Android
    // MTP
    public static let undefinedFirmware: Self = 0xB802
    public static let windowsImageFormat: Self = 0xB881
    public static let undefinedAudio: Self = 0xB900
    public static let wma: Self = 0xB901
    public static let ogg: Self = 0xB902
    public static let aac: Self = 0xB903
    public static let audible: Self = 0xB904
    public static let flac: Self = 0xB906
    public static let undefinedVideo: Self = 0xB980
    public static let wmv: Self = 0xB981
    public static let mp4Container: Self = 0xB982
    public static let mp2: Self = 0xB983
    public static let threeGPContainer: Self = 0xB984
    public static let undefinedCollection: Self = 0xBA00
    public static let abstractMultimediaAlbum: Self = 0xBA01
    public static let abstractImageAlbum: Self = 0xBA02
    public static let abstractAudioAlbum: Self = 0xBA03
    public static let abstractVideoAlbum: Self = 0xBA04
    public static let abstractAVPlaylist: Self = 0xBA05
    public static let abstractAudioPlaylist: Self = 0xBA09
    public static let abstractVideoPlaylist: Self = 0xBA0A
    public static let wplPlaylist: Self = 0xBA10
    public static let m3uPlaylist: Self = 0xBA11
    public static let mplPlaylist: Self = 0xBA12
    public static let asxPlaylist: Self = 0xBA13
    public static let plsPlaylist: Self = 0xBA14
    public static let undefinedDocument: Self = 0xBA80
    public static let abstractDocument: Self = 0xBA81
    public static let xmlDocument: Self = 0xBA82
    public static let msWordDocument: Self = 0xBA83
    public static let mhtDocument: Self = 0xBA84
    public static let msExcelSpreadsheet: Self = 0xBA85
    public static let msPowerpointPresentation: Self = 0xBA86
    public static let vCard2: Self = 0xBB82
    public static let vCard3: Self = 0xBB83

    public static let names: [UInt16: String] = [
        0x3000: "Undefined", 0x3001: "Association", 0x3002: "Script", 0x3003: "Executable",
        0x3004: "Text", 0x3005: "HTML", 0x3006: "DPOF", 0x3007: "AIFF", 0x3008: "WAV",
        0x3009: "MP3", 0x300A: "AVI", 0x300B: "MPEG", 0x300C: "ASF",
        0x3800: "UndefinedImage", 0x3801: "EXIF/JPEG", 0x3802: "TIFF/EP", 0x3803: "FlashPix",
        0x3804: "BMP", 0x3805: "CIFF", 0x3807: "GIF", 0x3808: "JFIF", 0x3809: "CD",
        0x380A: "PICT", 0x380B: "PNG", 0x380D: "TIFF", 0x380E: "TIFF/IT", 0x380F: "JP2",
        0x3810: "JPX", 0x3811: "DNG", 0x3812: "HEIF",
        0xB802: "UndefinedFirmware", 0xB881: "WindowsImageFormat", 0xB900: "UndefinedAudio",
        0xB901: "WMA", 0xB902: "OGG", 0xB903: "AAC", 0xB904: "Audible", 0xB906: "FLAC",
        0xB980: "UndefinedVideo", 0xB981: "WMV", 0xB982: "MP4", 0xB983: "MP2", 0xB984: "3GP",
        0xBA00: "UndefinedCollection", 0xBA01: "AbstractMultimediaAlbum",
        0xBA02: "AbstractImageAlbum", 0xBA03: "AbstractAudioAlbum", 0xBA04: "AbstractVideoAlbum",
        0xBA05: "AbstractAVPlaylist", 0xBA09: "AbstractAudioPlaylist",
        0xBA0A: "AbstractVideoPlaylist", 0xBA10: "WPLPlaylist", 0xBA11: "M3UPlaylist",
        0xBA12: "MPLPlaylist", 0xBA13: "ASXPlaylist", 0xBA14: "PLSPlaylist",
        0xBA80: "UndefinedDocument", 0xBA81: "AbstractDocument", 0xBA82: "XMLDocument",
        0xBA83: "MSWordDocument", 0xBA84: "MHTDocument", 0xBA85: "MSExcelSpreadsheet",
        0xBA86: "MSPowerpointPresentation", 0xBB82: "vCard2", 0xBB83: "vCard3",
    ]

    public var isFolder: Bool { self == .association }

    /// Best-effort format for an upload, chosen from the file extension (Android's media
    /// scanner uses it to classify the new object).
    public static func forFileExtension(_ ext: String) -> ObjectFormat {
        switch ext.lowercased() {
        case "txt", "log", "md", "csv": return .text
        case "htm", "html": return .html
        case "aif", "aiff": return .aiff
        case "wav": return .wav
        case "mp3": return .mp3
        case "avi": return .avi
        case "mpg", "mpeg": return .mpeg
        case "asf": return .asf
        case "jpg", "jpeg": return .exifJPEG
        case "bmp": return .bmp
        case "gif": return .gif
        case "png": return .png
        case "tif", "tiff": return .tiff
        case "dng": return .dng
        case "heic", "heif": return .heif
        case "wma": return .wma
        case "ogg", "oga", "opus": return .ogg
        case "aac", "m4a": return .aac
        case "flac": return .flac
        case "wmv": return .wmv
        case "mp4", "m4v", "mov": return .mp4Container
        case "3gp", "3gpp": return .threeGPContainer
        case "m3u", "m3u8": return .m3uPlaylist
        case "pls": return .plsPlaylist
        case "wpl": return .wplPlaylist
        case "xml": return .xmlDocument
        case "doc", "docx": return .msWordDocument
        case "xls", "xlsx": return .msExcelSpreadsheet
        case "ppt", "pptx": return .msPowerpointPresentation
        case "vcf": return .vCard3
        default: return .undefined
        }
    }
}

/// PTP AssociationType (only "generic folder" is used in practice).
public enum AssociationType: UInt16, Sendable {
    case undefined = 0x0000
    case genericFolder = 0x0001
    case album = 0x0002
    case timeSequence = 0x0003
    case horizontalPanoramic = 0x0004
    case verticalPanoramic = 0x0005
    case twoDPanoramic = 0x0006
    case ancillaryData = 0x0007
}
