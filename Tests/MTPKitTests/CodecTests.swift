import Foundation
import Testing
@testable import MTPKit

@Suite("Codec")
struct CodecTests {
    @Test func integersAreLittleEndian() throws {
        var w = ByteWriter()
        w.write(UInt8(0x01))
        w.write(UInt16(0x0302))
        w.write(UInt32(0x0706_0504))
        w.write(UInt64(0x0F0E_0D0C_0B0A_0908))
        w.write(Int32(-2))
        #expect(w.bytes == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0xFE, 0xFF, 0xFF, 0xFF])

        var r = ByteReader(w.bytes)
        #expect(try r.read(UInt8.self) == 1)
        #expect(try r.read(UInt16.self) == 0x0302)
        #expect(try r.read(UInt32.self) == 0x0706_0504)
        #expect(try r.read(UInt64.self) == 0x0F0E_0D0C_0B0A_0908)
        #expect(try r.read(Int32.self) == -2)
        #expect(r.isAtEnd)
    }

    @Test func uint128RoundTrip() throws {
        let value: UInt128 = (UInt128(0x0123_4567_89AB_CDEF) << 64) | 0xFEDC_BA98_7654_3210
        var w = ByteWriter()
        w.write(value)
        #expect(w.bytes.first == 0x10)  // low byte first
        #expect(w.bytes.last == 0x01)
        var r = ByteReader(w.bytes)
        #expect(try r.readUInt128() == value)
    }

    @Test func truncatedReadThrows() {
        var r = ByteReader([1, 2, 3])
        #expect(throws: MTPError.self) { try r.read(UInt32.self) }
    }

    @Test func emptyStringIsSingleZeroByte() throws {
        var w = ByteWriter()
        w.write(string: "")
        #expect(w.bytes == [0])
        var r = ByteReader(w.bytes)
        #expect(try r.readString() == "")
    }

    @Test func stringLayout() throws {
        var w = ByteWriter()
        w.write(string: "Hi")
        // count includes NUL: 3; UTF-16LE "H" "i" NUL
        #expect(w.bytes == [3, 0x48, 0, 0x69, 0, 0, 0])
    }

    @Test(arguments: ["readme.txt", "Ünïcødé", "📷 Camera", "日本語のファイル名.jpg"])
    func stringRoundTrip(_ s: String) throws {
        var w = ByteWriter()
        w.write(string: s)
        var r = ByteReader(w.bytes)
        #expect(try r.readString() == s)
        #expect(r.isAtEnd)
    }

    @Test func longStringsAreTruncatedWithoutSplittingSurrogates() throws {
        let s = String(repeating: "a", count: 253) + "😀😀"  // 253 + 4 code units
        var w = ByteWriter()
        w.write(string: s)
        #expect(w.bytes[0] == 254)  // 253 units + NUL, the pair didn't fit
        var r = ByteReader(w.bytes)
        #expect(try r.readString() == String(repeating: "a", count: 253))
    }

    @Test func arrays() throws {
        var w = ByteWriter()
        w.write(array: [UInt32(1), 2, 0xFFFF_FFFF])
        #expect(w.bytes.count == 4 + 12)
        var r = ByteReader(w.bytes)
        #expect(try r.readArray(UInt32.self) == [1, 2, 0xFFFF_FFFF])
    }

    @Test func absurdArrayCountIsRejected() {
        var w = ByteWriter()
        w.write(UInt32(1_000_000))
        var r = ByteReader(w.bytes)
        #expect(throws: MTPError.self) { try r.readArray(UInt32.self) }
    }

    @Test func valuesRoundTrip() throws {
        let values: [MTPValue] = [
            .int8(-5), .uint8(200), .int16(-300), .uint16(60000), .int32(-70000), .uint32(4_000_000_000),
            .int64(-1), .uint64(.max), .int128(-42), .uint128(UInt128(1) << 100), .string("héllo"),
            .array(.uint16, [.uint16(1), .uint16(2)]), .array(.uint8, []),
        ]
        for v in values {
            var w = ByteWriter()
            v.write(to: &w)
            var r = ByteReader(w.bytes)
            #expect(try MTPValue.read(v.dataType, from: &r) == v)
            #expect(r.isAtEnd)
        }
    }

    @Test func dataTypeNames() {
        #expect(DataType.array(of: .uint16) == DataType(0x4004))
        #expect(DataType(0x4004).name == "AUINT16")
        #expect(DataType.string.name == "STR")
    }

    @Test func dateParsing() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let expected = utc.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 12, minute: 34, second: 56))!

        #expect(MTPDateTime.parse("20261130T123456Z") == expected)
        #expect(MTPDateTime.parse("20261130T143456+0200") == expected)
        #expect(MTPDateTime.parse("20261130T123456.5Z") == expected.addingTimeInterval(0.5))
        #expect(MTPDateTime.parse("") == nil)
        #expect(MTPDateTime.parse("garbage") == nil)
    }

    @Test func dateFormattingRoundTripsInLocalTime() throws {
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        let s = MTPDateTime.format(date)
        #expect(s.count == 15)
        #expect(MTPDateTime.parse(s) == date)
    }
}
