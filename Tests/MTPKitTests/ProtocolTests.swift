import Foundation
import Testing
@testable import MTPKit

@Suite("Containers")
struct ContainerTests {
    @Test func commandEncoding() throws {
        let c = Container.command(.getObjectHandles, transactionID: 5, [0x0001_0001, 0, 0xFFFF_FFFF])
        #expect([UInt8](c.encoded()) == [
            24, 0, 0, 0,  // length
            1, 0,  // command
            0x07, 0x10,  // GetObjectHandles
            5, 0, 0, 0,  // transaction
            0x01, 0x00, 0x01, 0x00, 0, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF,
        ])
    }

    @Test func responseDecoding() throws {
        let bytes: [UInt8] = [16, 0, 0, 0, 3, 0, 0x01, 0x20, 9, 0, 0, 0, 0x2A, 0, 0, 0]
        let c = try Container(decoding: bytes)
        #expect(c.type == .response)
        #expect(ResponseCode(c.code) == .ok)
        #expect(c.transactionID == 9)
        #expect(c.parameters == [42])
    }

    @Test func eventDecodingIgnoresPadding() throws {
        // Event with one parameter in a 64-byte interrupt buffer.
        var bytes: [UInt8] = [16, 0, 0, 0, 4, 0, 0x02, 0x40, 0, 0, 0, 0, 7, 0, 0, 0]
        bytes += [UInt8](repeating: 0xEE, count: 48)
        let c = try Container(decoding: bytes)
        #expect(EventCode(c.code) == .objectAdded)
        #expect(c.parameters == [7])
    }

    @Test func dataHeaderLengths() {
        let small = Container.dataHeader(code: 0x1009, transactionID: 1, payloadLength: 100)
        #expect(small.length == 112)
        #expect(small.payloadLength == 100)
        #expect(small.encoded().count == 12)

        let huge = Container.dataHeader(code: 0x1009, transactionID: 1, payloadLength: 5 << 30)
        #expect(huge.length == Container.unknownLength)
        #expect(huge.payloadLength == nil)
    }

    @Test func rejectsGarbage() {
        #expect(throws: MTPError.self) { try Container(decoding: [1, 2, 3]) }
        #expect(throws: MTPError.self) { try Container(decoding: [12, 0, 0, 0, 9, 0, 0, 0, 0, 0, 0, 0]) }
    }

    @Test func codeDescriptions() {
        #expect(OperationCode.getObject.description == "GetObject (0x1009)")
        #expect(AndroidOperation.getPartialObject64.description == "GetPartialObject64 (0x95C1)")
        #expect(OperationCode(0x9999).description == "0x9999")
        #expect(ResponseCode.sessionAlreadyOpen.name == "SessionAlreadyOpen")
    }

    @Test func androidOpcodes() {
        #expect(AndroidOperation.all.map(\.rawValue) == [0x95C1, 0x95C2, 0x95C3, 0x95C4, 0x95C5])
        #expect(AndroidOperation.sendPartialObject.hasHostToDeviceData)
        #expect(!AndroidOperation.getPartialObject64.hasHostToDeviceData)
        #expect(OperationCode.android.truncateObject == 0x95C3)
    }
}

@Suite("Datasets")
struct DatasetTests {
    /// A StorageInfo fixture laid out byte by byte as Android sends it.
    @Test func storageInfoFixture() throws {
        var bytes: [UInt8] = []
        bytes += [0x03, 0x00]  // Fixed RAM
        bytes += [0x02, 0x00]  // Generic hierarchical
        bytes += [0x00, 0x00]  // Read-write
        bytes += [0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00]  // 64 GiB
        bytes += [0x00, 0x00, 0x00, 0x80, 0x02, 0x00, 0x00, 0x00]  // 10 GiB
        bytes += [0xFF, 0xFF, 0xFF, 0xFF]
        let desc = "Internal shared storage"
        bytes += [UInt8(desc.utf16.count + 1)] + desc.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] } + [0, 0]
        bytes += [0]  // empty volume identifier

        let info = try StorageInfo(bytes: bytes)
        #expect(info.type == .fixedRAM)
        #expect(info.access == .readWrite)
        #expect(info.maxCapacity == 64 << 30)
        #expect(info.freeSpaceInBytes == 10 << 30)
        #expect(info.storageDescription == desc)
        #expect(info.volumeIdentifier == "")
        #expect(info.encodedBytes == bytes)
    }

    @Test func deviceInfoRoundTripAndAndroidDetection() throws {
        var info = DeviceInfo()
        info.vendorExtensionDesc = "microsoft.com: 1.0; android.com: 1.0;"
        info.operationsSupported = [.getDeviceInfo, .openSession, AndroidOperation.getPartialObject64]
        info.eventsSupported = [.objectAdded]
        info.manufacturer = "Google"
        info.model = "Pixel 9"
        info.serialNumber = "ABC123"
        let decoded = try DeviceInfo(bytes: info.encodedBytes)
        #expect(decoded == info)
        #expect(decoded.isAndroid)
        #expect(decoded.vendorExtensions == ["microsoft.com": "1.0", "android.com": "1.0"])
        #expect(decoded.supportsAndroid(AndroidOperation.getPartialObject64))
        #expect(!decoded.supportsAndroid(AndroidOperation.truncateObject))

        var plain = info
        plain.vendorExtensionDesc = "microsoft.com: 1.0;"
        #expect(!plain.supportsAndroid(AndroidOperation.getPartialObject64))
    }

    @Test func objectInfoRoundTrip() throws {
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        var info = ObjectInfo(filename: "IMG_0001.jpg", format: .exifJPEG, size: 1234, parent: 7, storageID: 0x10001, modified: date)
        info.imagePixWidth = 4000
        info.imagePixHeight = 3000
        let decoded = try ObjectInfo(bytes: info.encodedBytes)
        #expect(decoded == info)
        #expect(decoded.modified == date)
        #expect(!decoded.isFolder)
        #expect(ObjectInfo(filename: "big.mkv", format: .undefined, size: 5 << 30).sizeIsTruncated)
        #expect(ObjectInfo(filename: "DCIM", format: .association, size: 0).associationType == 1)
    }

    @Test func propDescForms() throws {
        let battery = DevicePropDesc(code: .batteryLevel, dataType: .uint8, writable: false, factoryDefault: .uint8(0),
                                     currentValue: .uint8(80), form: .range(min: .uint8(0), max: .uint8(100), step: .uint8(1)))
        #expect(try DevicePropDesc(bytes: battery.encodedBytes) == battery)

        let enumDesc = ObjectPropDesc(code: .objectFormat, dataType: .uint16, writable: false, defaultValue: .uint16(0x3000),
                                      form: .enumeration([.uint16(0x3801), .uint16(0x380B)]))
        #expect(try ObjectPropDesc(bytes: enumDesc.encodedBytes) == enumDesc)

        let regex = ObjectPropDesc(code: .objectFileName, dataType: .string, writable: true, defaultValue: .string(""),
                                   form: .regularExpression("[^/]+"))
        #expect(try ObjectPropDesc(bytes: regex.encodedBytes) == regex)

        let long = ObjectPropDesc(code: .lyrics, dataType: .array(of: .uint16), writable: true,
                                  defaultValue: .array(.uint16, []), form: .longString(maxLength: 65535))
        #expect(try ObjectPropDesc(bytes: long.encodedBytes) == long)
    }

    @Test func objectPropListGrouping() throws {
        let list = ObjectPropList([
            .init(handle: 1, property: .objectFileName, value: .string("a.txt")),
            .init(handle: 1, property: .objectSize, value: .uint64(10)),
            .init(handle: 2, property: .objectFileName, value: .string("b")),
            .init(handle: 2, property: .objectFormat, value: .uint16(0x3001)),
            .init(handle: 1, property: .persistentUniqueObjectIdentifier, value: .uint128(99)),
        ])
        let decoded = try ObjectPropList(bytes: list.encodedBytes)
        #expect(decoded == list)
        let grouped = decoded.byHandle
        #expect(grouped.map(\.handle) == [1, 2])
        let first = try #require(MTPObject(handle: 1, properties: grouped[0].properties))
        #expect(first.name == "a.txt")
        #expect(first.size == 10)
        let second = try #require(MTPObject(handle: 2, properties: grouped[1].properties))
        #expect(second.isFolder)
        #expect(second.parent == MTPObject.rootHandle)
    }

    @Test func formatsFromExtensions() {
        #expect(ObjectFormat.forFileExtension("JPG") == .exifJPEG)
        #expect(ObjectFormat.forFileExtension("mp4") == .mp4Container)
        #expect(ObjectFormat.forFileExtension("heic") == .heif)
        #expect(ObjectFormat.forFileExtension("xyz") == .undefined)
    }

    @Test func microsoftOSDescriptors() {
        // "MSFT100" string descriptor with vendor code 0x01.
        var string: [UInt8] = [0x12, 0x03]
        for u in "MSFT100".utf16 { string += [UInt8(u), 0] }
        string += [0x01, 0x00]
        #expect(MicrosoftOSDescriptor.vendorCode(fromStringDescriptor: string) == 0x01)
        #expect(MicrosoftOSDescriptor.vendorCode(fromStringDescriptor: [0x12, 0x03] + [UInt8](repeating: 0x41, count: 16)) == nil)

        // Extended compat ID: header (16 bytes) + one function section (24 bytes).
        var compat: [UInt8] = [40, 0, 0, 0, 0x00, 0x01, 0x04, 0x00, 1, 0, 0, 0, 0, 0, 0, 0]
        compat += [0, 1] + Array("MTP".utf8) + [0, 0, 0, 0, 0] + [UInt8](repeating: 0, count: 8) + [UInt8](repeating: 0, count: 6)
        let ids = MicrosoftOSDescriptor.compatibleIDs(fromExtendedCompatID: compat)
        #expect(ids.count == 1)
        #expect(ids.first?.0 == 0)
        #expect(ids.first?.1 == "MTP")
    }

    @Test func pathComponents() {
        #expect(mtpPathComponents("/a//b/./c/../d/") == ["a", "b", "d"])
        #expect(mtpPathComponents("/") == [])
        #expect(mtpPathComponents("../..") == [])
    }
}
