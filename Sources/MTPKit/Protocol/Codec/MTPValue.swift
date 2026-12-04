import Foundation

/// A dynamically typed PTP/MTP value, as found in property descriptions and ObjectPropLists.
public enum MTPValue: Sendable, Hashable, CustomStringConvertible {
    case undefined
    case int8(Int8), uint8(UInt8)
    case int16(Int16), uint16(UInt16)
    case int32(Int32), uint32(UInt32)
    case int64(Int64), uint64(UInt64)
    case int128(Int128), uint128(UInt128)
    case string(String)
    /// Array of scalar values with the given element type.
    case array(DataType, [MTPValue])

    public var dataType: DataType {
        switch self {
        case .undefined: .undefined
        case .int8: .int8
        case .uint8: .uint8
        case .int16: .int16
        case .uint16: .uint16
        case .int32: .int32
        case .uint32: .uint32
        case .int64: .int64
        case .uint64: .uint64
        case .int128: .int128
        case .uint128: .uint128
        case .string: .string
        case .array(let element, _): .array(of: element)
        }
    }

    /// Reads one value of `type` from `reader`.
    public static func read(_ type: DataType, from reader: inout ByteReader) throws -> MTPValue {
        switch type {
        case .undefined: return .undefined
        case .int8: return .int8(try reader.read())
        case .uint8: return .uint8(try reader.read())
        case .int16: return .int16(try reader.read())
        case .uint16: return .uint16(try reader.read())
        case .int32: return .int32(try reader.read())
        case .uint32: return .uint32(try reader.read())
        case .int64: return .int64(try reader.read())
        case .uint64: return .uint64(try reader.read())
        case .int128: return .int128(try reader.readInt128())
        case .uint128: return .uint128(try reader.readUInt128())
        case .string: return .string(try reader.readString())
        default:
            guard type.isArray, let size = type.elementType.scalarSize else {
                throw MTPError.malformed("unsupported data type \(type)")
            }
            let count = Int(try reader.read(UInt32.self))
            guard count <= reader.remaining / size else {
                throw MTPError.malformed("array of \(count) × \(type.elementType) exceeds dataset")
            }
            var elements: [MTPValue] = []
            elements.reserveCapacity(count)
            for _ in 0..<count { elements.append(try read(type.elementType, from: &reader)) }
            return .array(type.elementType, elements)
        }
    }

    public func write(to writer: inout ByteWriter) {
        switch self {
        case .undefined: break
        case .int8(let v): writer.write(v)
        case .uint8(let v): writer.write(v)
        case .int16(let v): writer.write(v)
        case .uint16(let v): writer.write(v)
        case .int32(let v): writer.write(v)
        case .uint32(let v): writer.write(v)
        case .int64(let v): writer.write(v)
        case .uint64(let v): writer.write(v)
        case .int128(let v): writer.write(v)
        case .uint128(let v): writer.write(v)
        case .string(let s): writer.write(string: s)
        case .array(_, let elements):
            writer.write(UInt32(elements.count))
            for e in elements { e.write(to: &writer) }
        }
    }

    /// Integer interpretation of scalar values (nil for strings/arrays/undefined, and for
    /// 128-bit values that don't fit).
    public var integerValue: UInt64? {
        switch self {
        case .int8(let v): UInt64(truncatingIfNeeded: v)
        case .uint8(let v): UInt64(v)
        case .int16(let v): UInt64(truncatingIfNeeded: v)
        case .uint16(let v): UInt64(v)
        case .int32(let v): UInt64(truncatingIfNeeded: v)
        case .uint32(let v): UInt64(v)
        case .int64(let v): UInt64(truncatingIfNeeded: v)
        case .uint64(let v): v
        case .int128(let v): UInt64(exactly: v)
        case .uint128(let v): UInt64(exactly: v)
        default: nil
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        // MTP "long strings" (e.g. lyrics) are AUINT16.
        if case .array(.uint16, let units) = self {
            let codeUnits = units.compactMap { $0.integerValue.map { UInt16(truncatingIfNeeded: $0) } }
            return String(decoding: codeUnits.prefix { $0 != 0 }, as: UTF16.self)
        }
        return nil
    }

    public var description: String {
        switch self {
        case .undefined: "undefined"
        case .int8(let v): "\(v)"
        case .uint8(let v): "\(v)"
        case .int16(let v): "\(v)"
        case .uint16(let v): "\(v)"
        case .int32(let v): "\(v)"
        case .uint32(let v): "\(v)"
        case .int64(let v): "\(v)"
        case .uint64(let v): "\(v)"
        case .int128(let v): "\(v)"
        case .uint128(let v): "0x" + String(v, radix: 16)
        case .string(let s): "\"\(s)\""
        case .array(let t, let e):
            if t == .uint16, let s = stringValue, !s.isEmpty { "\"\(s)\"" } else { "[" + e.map(\.description).joined(separator: ", ") + "]" }
        }
    }
}

/// PTP DateTime strings: `YYYYMMDDThhmmss[.s][Z|±hhmm]`.
public enum MTPDateTime {
    /// Parses a PTP date string. Strings without a zone designator are local time.
    public static func parse(_ string: String) -> Date? {
        let s = Array(string.utf8)
        guard s.count >= 15, s[8] == UInt8(ascii: "T") else { return nil }
        func num(_ from: Int, _ len: Int) -> Int? {
            guard from + len <= s.count else { return nil }
            var v = 0
            for c in s[from..<from + len] {
                guard c >= 48, c <= 57 else { return nil }
                v = v * 10 + Int(c - 48)
            }
            return v
        }
        guard let year = num(0, 4), let month = num(4, 2), let day = num(6, 2),
            let hour = num(9, 2), let minute = num(11, 2), let second = num(13, 2)
        else { return nil }

        var idx = 15
        var tenths = 0
        if idx < s.count, s[idx] == UInt8(ascii: ".") {
            tenths = num(idx + 1, 1) ?? 0
            idx += 2
        }
        var timeZone = TimeZone.current
        if idx < s.count {
            if s[idx] == UInt8(ascii: "Z") {
                timeZone = TimeZone(secondsFromGMT: 0)!
            } else if s[idx] == UInt8(ascii: "+") || s[idx] == UInt8(ascii: "-"),
                let hh = num(idx + 1, 2), let mm = num(idx + 3, 2)
            {
                let sign = s[idx] == UInt8(ascii: "-") ? -1 : 1
                timeZone = TimeZone(secondsFromGMT: sign * (hh * 3600 + mm * 60)) ?? .current
            }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute, second: second,
            nanosecond: tenths * 100_000_000)
        return calendar.date(from: components)
    }

    /// Formats a date in local time without a zone designator (what Android expects).
    public static func format(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func p(_ v: Int?, _ w: Int) -> String { String(v ?? 0).leftPadded(to: w) }
        return "\(p(c.year, 4))\(p(c.month, 2))\(p(c.day, 2))T\(p(c.hour, 2))\(p(c.minute, 2))\(p(c.second, 2))"
    }
}
