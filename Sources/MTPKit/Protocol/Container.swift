import Foundation

/// USB Still Image "generic container": the framing unit for commands, data, responses and
/// events.
///
/// ```
/// offset size field
///  0     4    ContainerLength  (header + payload; 0xFFFFFFFF = data phase > 4 GiB)
///  4     2    ContainerType    (1 command, 2 data, 3 response, 4 event)
///  6     2    Code             (operation / response / event code)
///  8     4    TransactionID
/// 12     …    Payload: up to 5 UInt32 parameters, or dataset bytes
/// ```
public struct Container: Sendable, Equatable, CustomStringConvertible {
    public static let headerSize = 12
    public static let maxParameters = 5
    /// Length value used when the data phase does not fit in 32 bits.
    public static let unknownLength: UInt32 = 0xFFFF_FFFF

    public var length: UInt32
    public var type: ContainerType
    public var code: UInt16
    public var transactionID: UInt32
    public var parameters: [UInt32]

    public init(type: ContainerType, code: UInt16, transactionID: UInt32, parameters: [UInt32] = []) {
        precondition(parameters.count <= Self.maxParameters, "at most 5 parameters")
        self.type = type
        self.code = code
        self.transactionID = transactionID
        self.parameters = parameters
        self.length = UInt32(Self.headerSize + 4 * parameters.count)
    }

    /// A data-phase header announcing `payloadLength` bytes of payload.
    public static func dataHeader(code: UInt16, transactionID: UInt32, payloadLength: UInt64) -> Container {
        var c = Container(type: .data, code: code, transactionID: transactionID)
        let total = payloadLength + UInt64(headerSize)
        c.length = total >= UInt64(unknownLength) ? unknownLength : UInt32(total)
        return c
    }

    public static func command(_ op: OperationCode, transactionID: UInt32, _ params: [UInt32] = []) -> Container {
        Container(type: .command, code: op.rawValue, transactionID: transactionID, parameters: params)
    }

    /// Payload length announced by a data header, or nil if unknown (> 4 GiB).
    public var payloadLength: UInt64? {
        length == Self.unknownLength ? nil : UInt64(length) - UInt64(min(length, UInt32(Self.headerSize)))
    }

    /// Serializes header + parameters (data containers: header only; payload is streamed).
    public func encoded() -> Data {
        var w = ByteWriter(capacity: 32)
        w.write(length)
        w.write(type.rawValue)
        w.write(code)
        w.write(transactionID)
        if type != .data {
            for p in parameters { w.write(p) }
        }
        return w.data
    }

    /// Parses a command/response/event container, or the header of a data container.
    public init(decoding bytes: some Collection<UInt8>) throws {
        var r = ByteReader(Array(bytes))
        guard r.remaining >= Self.headerSize else {
            throw MTPError.malformed("container shorter than header (\(r.remaining) bytes)")
        }
        length = try r.read()
        let rawType: UInt16 = try r.read()
        guard let type = ContainerType(rawValue: rawType) else {
            throw MTPError.malformed("unknown container type \(rawType)")
        }
        self.type = type
        code = try r.read()
        transactionID = try r.read()
        parameters = []
        if type != .data {
            guard length >= UInt32(Self.headerSize) else {
                throw MTPError.malformed("container length \(length) shorter than header")
            }
            let declared = min(Int(length), r.bytes.count) - Self.headerSize
            for _ in 0..<min(Self.maxParameters, declared / 4) { parameters.append(try r.read()) }
        }
    }

    public var description: String {
        let codeName: String =
            switch type {
            case .command, .data: OperationCode(code).description
            case .response: ResponseCode(code).description
            case .event: EventCode(code).description
            case .undefined: "0x" + String(code, radix: 16)
            }
        let params = parameters.map { "0x" + String($0, radix: 16) }.joined(separator: ", ")
        return "\(type) \(codeName) tid=\(transactionID) len=\(length) [\(params)]"
    }
}

/// The response phase of a completed transaction.
public struct MTPResponse: Sendable, Equatable {
    public var code: ResponseCode
    public var transactionID: UInt32
    public var parameters: [UInt32]

    public init(code: ResponseCode, transactionID: UInt32, parameters: [UInt32] = []) {
        self.code = code
        self.transactionID = transactionID
        self.parameters = parameters
    }

    public init(_ container: Container) {
        self.init(
            code: ResponseCode(container.code), transactionID: container.transactionID,
            parameters: container.parameters)
    }

    public subscript(_ i: Int) -> UInt32 { i < parameters.count ? parameters[i] : 0 }
}
