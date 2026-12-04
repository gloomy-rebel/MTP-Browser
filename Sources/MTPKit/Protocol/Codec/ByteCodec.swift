import Foundation

/// Little-endian serializer for PTP/MTP datasets.
public struct ByteWriter: Sendable {
    public private(set) var bytes: [UInt8] = []

    public init(capacity: Int = 64) { bytes.reserveCapacity(capacity) }

    public var data: Data { Data(bytes) }
    public var count: Int { bytes.count }

    public mutating func write<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
    }

    public mutating func write(_ value: UInt128) {
        write(UInt64(truncatingIfNeeded: value))
        write(UInt64(truncatingIfNeeded: value >> 64))
    }

    public mutating func write(_ value: Int128) { write(UInt128(bitPattern: value)) }

    public mutating func write(bytes other: some Sequence<UInt8>) { bytes.append(contentsOf: other) }

    /// PTP string: UInt8 number of UTF-16 code units *including* the terminating NUL,
    /// followed by UTF-16LE code units. The empty string is a single 0x00 byte.
    /// Strings longer than 254 code units are truncated (PTP limit).
    public mutating func write(string: String) {
        if string.isEmpty {
            write(UInt8(0))
            return
        }
        var units = Array(string.utf16.prefix(254))
        // Never split a surrogate pair.
        if let last = units.last, UTF16.isLeadSurrogate(last) { units.removeLast() }
        write(UInt8(units.count + 1))
        for unit in units { write(unit) }
        write(UInt16(0))
    }

    /// PTP array: UInt32 element count followed by the elements.
    public mutating func write<T: FixedWidthInteger>(array: [T]) {
        write(UInt32(array.count))
        for element in array { write(element) }
    }

    public mutating func write<C: MTPCode>(codes: [C]) {
        write(array: codes.map(\.rawValue))
    }
}

/// Bounds-checked little-endian reader for PTP/MTP datasets.
public struct ByteReader: Sendable {
    public let bytes: [UInt8]
    public private(set) var offset: Int

    public init(_ bytes: [UInt8], offset: Int = 0) {
        self.bytes = bytes
        self.offset = offset
    }

    public init(_ data: Data) { self.init([UInt8](data)) }

    public var remaining: Int { bytes.count - offset }
    public var isAtEnd: Bool { offset >= bytes.count }

    private mutating func take(_ n: Int, _ what: @autoclosure () -> String) throws -> ArraySlice<UInt8> {
        guard n >= 0, remaining >= n else {
            throw MTPError.malformed("truncated \(what()) at offset \(offset): need \(n) bytes, have \(remaining)")
        }
        defer { offset += n }
        return bytes[offset..<offset + n]
    }

    public mutating func read<T: FixedWidthInteger>(_: T.Type = T.self) throws -> T {
        let slice = try take(MemoryLayout<T>.size, "\(T.self)")
        var value: T = 0
        for (i, b) in slice.enumerated() { value |= T(truncatingIfNeeded: b) << (8 * i) }
        return value
    }

    public mutating func readUInt128() throws -> UInt128 {
        let lo: UInt64 = try read()
        let hi: UInt64 = try read()
        return UInt128(hi) << 64 | UInt128(lo)
    }

    public mutating func readInt128() throws -> Int128 { Int128(bitPattern: try readUInt128()) }

    public mutating func readBytes(_ n: Int) throws -> [UInt8] { Array(try take(n, "byte block")) }

    public mutating func skip(_ n: Int) throws { _ = try take(n, "skip") }

    public mutating func readString() throws -> String {
        let count = Int(try read(UInt8.self))
        if count == 0 { return "" }
        var units: [UInt16] = []
        units.reserveCapacity(count)
        for _ in 0..<count { units.append(try read(UInt16.self)) }
        // Drop the terminating NUL (and anything after a premature NUL, as some devices pad).
        if let nul = units.firstIndex(of: 0) { units.removeSubrange(nul...) }
        return String(decoding: units, as: UTF16.self)
    }

    public mutating func readArray<T: FixedWidthInteger>(_: T.Type = T.self) throws -> [T] {
        let count = Int(try read(UInt32.self))
        guard count <= remaining / max(1, MemoryLayout<T>.size) else {
            throw MTPError.malformed("array count \(count) exceeds remaining \(remaining) bytes")
        }
        var out: [T] = []
        out.reserveCapacity(count)
        for _ in 0..<count { out.append(try read(T.self)) }
        return out
    }

    public mutating func readCodes<C: MTPCode>(_: C.Type = C.self) throws -> [C] {
        try readArray(UInt16.self).map(C.init(rawValue:))
    }
}
