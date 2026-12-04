/// Common shape of every 16-bit code space in PTP/MTP (operations, responses, events,
/// formats, properties, …). Code sets are *open*: values the library doesn't know
/// (vendor extensions) still round-trip and print as hex.
public protocol MTPCode: RawRepresentable, Hashable, Sendable, CustomStringConvertible,
    ExpressibleByIntegerLiteral where RawValue == UInt16
{
    init(rawValue: UInt16)
    /// Human readable names of the well-known codes in this space.
    static var names: [UInt16: String] { get }
}

extension MTPCode {
    public init(_ rawValue: UInt16) { self.init(rawValue: rawValue) }
    public init(integerLiteral value: UInt16) { self.init(rawValue: value) }

    /// The well-known name, or `nil` for unknown/vendor codes.
    public var name: String? { Self.names[rawValue] }

    public var hex: String { "0x" + String(rawValue, radix: 16, uppercase: true).leftPadded(to: 4) }

    public var description: String {
        if let name { return "\(name) (\(hex))" }
        return hex
    }
}

extension String {
    func leftPadded(to width: Int, with pad: Character = "0") -> String {
        count >= width ? self : String(repeating: pad, count: width - count) + self
    }
}
