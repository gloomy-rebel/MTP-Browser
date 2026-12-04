/// Allowed-values form of a property description.
public enum PropertyForm: Sendable, Equatable {
    case none
    case range(min: MTPValue, max: MTPValue, step: MTPValue)
    case enumeration([MTPValue])
    case dateTime
    case fixedLengthArray(UInt16)
    case regularExpression(String)
    case byteArray(maxLength: UInt32)
    case longString(maxLength: UInt32)

    static func read(flag: UInt8, type: DataType, from r: inout ByteReader) throws -> PropertyForm {
        switch flag {
        case 0x00: return .none
        case 0x01:
            return .range(
                min: try .read(type, from: &r), max: try .read(type, from: &r),
                step: try .read(type, from: &r))
        case 0x02:
            let n = Int(try r.read(UInt16.self))
            var values: [MTPValue] = []
            for _ in 0..<n { values.append(try .read(type, from: &r)) }
            return .enumeration(values)
        case 0x03: return .dateTime
        case 0x04: return .fixedLengthArray(try r.read())
        case 0x05:
            // A "long string" encoded as AUINT16.
            let v = try MTPValue.read(.array(of: .uint16), from: &r)
            return .regularExpression(v.stringValue ?? "")
        case 0x06: return .byteArray(maxLength: try r.read())
        case 0xFF: return .longString(maxLength: try r.read())
        default: throw MTPError.malformed("unknown property form flag 0x\(String(flag, radix: 16))")
        }
    }

    func write(to w: inout ByteWriter) {
        switch self {
        case .none: w.write(UInt8(0))
        case .range(let a, let b, let c):
            w.write(UInt8(1)); a.write(to: &w); b.write(to: &w); c.write(to: &w)
        case .enumeration(let values):
            w.write(UInt8(2)); w.write(UInt16(values.count)); values.forEach { $0.write(to: &w) }
        case .dateTime: w.write(UInt8(3))
        case .fixedLengthArray(let n): w.write(UInt8(4)); w.write(n)
        case .regularExpression(let s):
            w.write(UInt8(5))
            MTPValue.array(.uint16, (Array(s.utf16) + [0]).map { .uint16($0) }).write(to: &w)
        case .byteArray(let n): w.write(UInt8(6)); w.write(n)
        case .longString(let n): w.write(UInt8(0xFF)); w.write(n)
        }
    }
}

/// GetDevicePropDesc dataset (PTP 5.5.4).
public struct DevicePropDesc: Sendable, Equatable {
    public var code: DevicePropertyCode
    public var dataType: DataType
    public var writable: Bool
    public var factoryDefault: MTPValue
    public var currentValue: MTPValue
    public var form: PropertyForm

    public init(code: DevicePropertyCode, dataType: DataType, writable: Bool,
                factoryDefault: MTPValue, currentValue: MTPValue, form: PropertyForm = .none) {
        self.code = code
        self.dataType = dataType
        self.writable = writable
        self.factoryDefault = factoryDefault
        self.currentValue = currentValue
        self.form = form
    }

    public init(reader r: inout ByteReader) throws {
        code = DevicePropertyCode(try r.read(UInt16.self))
        dataType = DataType(try r.read(UInt16.self))
        writable = try r.read(UInt8.self) != 0
        factoryDefault = try .read(dataType, from: &r)
        currentValue = try .read(dataType, from: &r)
        form = try .read(flag: try r.read(), type: dataType, from: &r)
    }

    public func encode(into w: inout ByteWriter) {
        w.write(code.rawValue)
        w.write(dataType.rawValue)
        w.write(UInt8(writable ? 1 : 0))
        factoryDefault.write(to: &w)
        currentValue.write(to: &w)
        form.write(to: &w)
    }
}

/// GetObjectPropDesc dataset (MTP 1.1 §5.3.2.3).
public struct ObjectPropDesc: Sendable, Equatable {
    public var code: ObjectPropertyCode
    public var dataType: DataType
    public var writable: Bool
    public var defaultValue: MTPValue
    public var groupCode: UInt32
    public var form: PropertyForm

    public init(code: ObjectPropertyCode, dataType: DataType, writable: Bool,
                defaultValue: MTPValue, groupCode: UInt32 = 0, form: PropertyForm = .none) {
        self.code = code
        self.dataType = dataType
        self.writable = writable
        self.defaultValue = defaultValue
        self.groupCode = groupCode
        self.form = form
    }

    public init(reader r: inout ByteReader) throws {
        code = ObjectPropertyCode(try r.read(UInt16.self))
        dataType = DataType(try r.read(UInt16.self))
        writable = try r.read(UInt8.self) != 0
        defaultValue = try .read(dataType, from: &r)
        groupCode = try r.read()
        form = try .read(flag: try r.read(), type: dataType, from: &r)
    }

    public func encode(into w: inout ByteWriter) {
        w.write(code.rawValue)
        w.write(dataType.rawValue)
        w.write(UInt8(writable ? 1 : 0))
        defaultValue.write(to: &w)
        w.write(groupCode)
        form.write(to: &w)
    }
}

/// One element of an ObjectPropList.
public struct ObjectPropListElement: Sendable, Equatable {
    public var handle: UInt32
    public var property: ObjectPropertyCode
    public var value: MTPValue

    public init(handle: UInt32, property: ObjectPropertyCode, value: MTPValue) {
        self.handle = handle
        self.property = property
        self.value = value
    }
}

/// ObjectPropList dataset (MTP 1.1 §5.3.2.4 / Appendix E): used by GetObjectPropList,
/// SetObjectPropList and SendObjectPropList.
public struct ObjectPropList: Sendable, Equatable {
    public var elements: [ObjectPropListElement]

    public init(_ elements: [ObjectPropListElement] = []) { self.elements = elements }

    public init(reader r: inout ByteReader) throws {
        let count = Int(try r.read(UInt32.self))
        guard count <= r.remaining / 8 else {
            throw MTPError.malformed("ObjectPropList count \(count) exceeds dataset")
        }
        elements = []
        elements.reserveCapacity(count)
        for _ in 0..<count {
            let handle: UInt32 = try r.read()
            let prop = ObjectPropertyCode(try r.read(UInt16.self))
            let type = DataType(try r.read(UInt16.self))
            elements.append(.init(handle: handle, property: prop, value: try .read(type, from: &r)))
        }
    }

    public func encode(into w: inout ByteWriter) {
        w.write(UInt32(elements.count))
        for e in elements {
            w.write(e.handle)
            w.write(e.property.rawValue)
            w.write(e.value.dataType.rawValue)
            e.value.write(to: &w)
        }
    }

    /// Groups the elements by object handle, preserving first-seen order of handles.
    public var byHandle: [(handle: UInt32, properties: [ObjectPropertyCode: MTPValue])] {
        var order: [UInt32] = []
        var map: [UInt32: [ObjectPropertyCode: MTPValue]] = [:]
        for e in elements {
            if map[e.handle] == nil { order.append(e.handle); map[e.handle] = [:] }
            map[e.handle]![e.property] = e.value
        }
        return order.map { ($0, map[$0]!) }
    }
}

/// Convenience to decode a dataset from raw bytes.
public protocol MTPDataset {
    init(reader: inout ByteReader) throws
    func encode(into: inout ByteWriter)
}

extension DeviceInfo: MTPDataset {}
extension StorageInfo: MTPDataset {}
extension ObjectInfo: MTPDataset {}
extension DevicePropDesc: MTPDataset {}
extension ObjectPropDesc: MTPDataset {}
extension ObjectPropList: MTPDataset {}

extension MTPDataset {
    public init(bytes: [UInt8]) throws {
        var r = ByteReader(bytes)
        try self.init(reader: &r)
    }

    public var encodedBytes: [UInt8] {
        var w = ByteWriter()
        encode(into: &w)
        return w.bytes
    }
}
