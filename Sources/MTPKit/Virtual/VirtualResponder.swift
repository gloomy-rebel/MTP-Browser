import Foundation

/// An in-memory MTP *responder* that behaves like Android's `MtpServer` (including the
/// Android vendor extensions). It backs `VirtualTransport`, which lets the whole initiator
/// stack — sessions, datasets, data phases, events, cancellation — be exercised without
/// hardware, from tests, `mtp --virtual`, or MTP Browser's demo device.
public final class VirtualResponder: @unchecked Sendable {
    public struct Profile: Sendable {
        public var android: Bool
        public var supportsObjectPropList: Bool
        public var supportsSendObjectPropList: Bool
        public var manufacturer: String
        public var model: String
        public var serialNumber: String

        public static let android = Profile(
            android: true, supportsObjectPropList: true, supportsSendObjectPropList: false,
            manufacturer: "Google", model: "Virtual Pixel", serialNumber: "VIRTUAL0001")

        /// A generic MTP 1.1 player: no Android extensions, has SendObjectPropList.
        public static let genericMTP = Profile(
            android: false, supportsObjectPropList: true, supportsSendObjectPropList: true,
            manufacturer: "Acme", model: "Virtual Player", serialNumber: "VIRTUAL0002")

        /// A bare PTP camera-like device: no MTP property operations at all.
        public static let plainPTP = Profile(
            android: false, supportsObjectPropList: false, supportsSendObjectPropList: false,
            manufacturer: "Acme", model: "Virtual Camera", serialNumber: "VIRTUAL0003")
    }

    struct Node {
        var handle: UInt32
        var storage: UInt32
        var parent: UInt32  // 0 = storage root
        var name: String
        var format: ObjectFormat
        var data: Data
        var modified: Date
        var isFolder: Bool { format == .association }
    }

    struct Storage {
        var id: UInt32
        var description: String
        var capacity: UInt64
        var readOnly: Bool
    }

    public let profile: Profile
    private let lock = NSLock()
    private var storages: [Storage] = []
    private var nodes: [UInt32: Node] = [:]
    private var nextHandle: UInt32 = 1
    private var sessionID: UInt32?
    private var expectedTransactionID: UInt32 = 1
    private var pendingSendObject: (handle: UInt32, size: UInt64)?
    private var editing: Set<UInt32> = []
    private var friendlyName = "Virtual Pixel"
    var onEvent: (@Sendable (Container) -> Void)?

    /// Every operation the responder has executed, in order (for tests).
    public private(set) var log: [OperationCode] = []

    public init(profile: Profile = .android, sessionAlreadyOpen: Bool = false) {
        self.profile = profile
        if sessionAlreadyOpen { sessionID = 1 }
        friendlyName = profile.model
    }

    // MARK: Content setup

    @discardableResult
    public func addStorage(id: UInt32, description: String, capacity: UInt64 = 64 << 30,
                           readOnly: Bool = false) -> UInt32 {
        lock.withLock { storages.append(Storage(id: id, description: description, capacity: capacity, readOnly: readOnly)) }
        return id
    }

    /// Adds a file or folder (`data == nil`) under `path` (e.g. "DCIM/Camera") and returns its handle.
    @discardableResult
    public func add(_ name: String, in path: String = "", storage: UInt32? = nil, data: Data? = nil,
                    modified: Date = Date()) -> UInt32 {
        lock.withLock {
            let storageID = storage ?? storages.first?.id ?? 0
            var parent: UInt32 = 0
            for component in path.split(separator: "/") {
                if let existing = nodes.values.first(where: {
                    $0.storage == storageID && $0.parent == parent && $0.name == component && $0.isFolder
                }) {
                    parent = existing.handle
                } else {
                    parent = insert(Node(handle: 0, storage: storageID, parent: parent, name: String(component),
                                         format: .association, data: Data(), modified: modified))
                }
            }
            let format: ObjectFormat = data == nil ? .association : .forFileExtension((name as NSString).pathExtension)
            return insert(Node(handle: 0, storage: storageID, parent: parent, name: name, format: format,
                               data: data ?? Data(), modified: modified))
        }
    }

    private func insert(_ node: Node) -> UInt32 {
        var node = node
        node.handle = nextHandle
        nextHandle += 1
        nodes[node.handle] = node
        return node.handle
    }

    /// Content of a file (for tests).
    public func contents(of handle: UInt32) -> Data? { lock.withLock { nodes[handle]?.data } }

    public func handle(named name: String) -> UInt32? { lock.withLock { nodes.values.first { $0.name == name }?.handle } }

    public var objectCount: Int { lock.withLock { nodes.count } }

    /// Emits an event as if something changed on the device.
    public func emit(_ code: EventCode, _ params: [UInt32] = []) {
        onEvent?(Container(type: .event, code: code.rawValue, transactionID: 0, parameters: params))
    }

    /// A phone with one storage and some typical folders.
    public static func samplePhone(profile: Profile = .android) -> VirtualResponder {
        let r = VirtualResponder(profile: profile)
        let storage = r.addStorage(id: 0x0001_0001, description: "Internal shared storage")
        let day: TimeInterval = 86_400
        let now = Date()
        r.add("Alarms", storage: storage)
        r.add("Android", storage: storage)
        r.add("Documents", storage: storage)
        r.add("Movies", storage: storage)
        r.add("Music", storage: storage)
        r.add("Pictures", storage: storage)
        for i in 1...12 {
            r.add(String(format: "PXL_20261128_%04d.jpg", i), in: "DCIM/Camera",
                  data: Data(repeating: UInt8(i), count: 150_000 + i * 7_919), modified: now - Double(i) * day)
        }
        r.add("VID_20261127_0001.mp4", in: "DCIM/Camera", data: Data(repeating: 0x42, count: 2_400_000),
              modified: now - 3 * day)
        r.add("Screenshot_20261129.png", in: "Pictures/Screenshots", data: Data(repeating: 0x89, count: 412_345))
        r.add("readme.txt", in: "Download", data: Data("Hello from the virtual MTP device.\n".utf8))
        r.add("report.pdf", in: "Download", data: Data(repeating: 0x25, count: 1_234_567), modified: now - 10 * day)
        r.add("Ringtone.ogg", in: "Ringtones", data: Data(repeating: 0x4F, count: 88_000))
        return r
    }

    // MARK: Protocol

    struct Result {
        var data: Data?
        var response: Container
    }

    func reset() {
        lock.withLock {
            sessionID = nil
            pendingSendObject = nil
            editing.removeAll()
        }
    }

    func cancelled() {
        lock.withLock { pendingSendObject = nil }
    }

    func process(_ command: Container, data: Data?) -> Result {
        lock.lock()
        let op = OperationCode(command.code)
        log.append(op)
        var events: [Container] = []
        let tid = command.transactionID
        func respond(_ code: ResponseCode, _ params: [UInt32] = [], data: Data? = nil) -> Result {
            Result(data: data, response: Container(type: .response, code: code.rawValue, transactionID: tid, parameters: params))
        }
        let result: Result = {
            guard supportedOperations.contains(op) else { return respond(.operationNotSupported) }
            if op == .getDeviceInfo { return respond(.ok, data: Data(deviceInfo.encodedBytes)) }
            if op == .openSession {
                if let open = sessionID { return respond(.sessionAlreadyOpen, [open]) }
                guard command.parameters.first ?? 0 != 0 else { return respond(.invalidParameter) }
                sessionID = command.parameters[0]
                expectedTransactionID = 1
                return respond(.ok)
            }
            guard sessionID != nil else { return respond(.sessionNotOpen) }
            guard tid == expectedTransactionID else { return respond(.invalidTransactionID) }
            expectedTransactionID = tid >= 0xFFFF_FFFE ? 1 : tid + 1
            return execute(op, command.parameters, data: data, respond: respond, events: &events)
        }()
        lock.unlock()
        for e in events { onEvent?(e) }
        return result
    }

    var supportedOperations: [OperationCode] {
        var ops: [OperationCode] = [
            .getDeviceInfo, .openSession, .closeSession, .getStorageIDs, .getStorageInfo,
            .getNumObjects, .getObjectHandles, .getObjectInfo, .getObject, .getThumb, .deleteObject,
            .sendObjectInfo, .sendObject, .getDevicePropDesc, .getDevicePropValue,
            .setDevicePropValue, .getPartialObject, .moveObject, .copyObject,
        ]
        if profile.supportsObjectPropList {
            ops += [.getObjectPropsSupported, .getObjectPropDesc, .getObjectPropValue,
                    .setObjectPropValue, .getObjectPropList, .getObjectReferences, .setObjectReferences]
        }
        if profile.supportsSendObjectPropList { ops.append(.sendObjectPropList) }
        if profile.android { ops += AndroidOperation.all }
        return ops
    }

    var deviceInfo: DeviceInfo {
        var info = DeviceInfo()
        info.vendorExtensionDesc = profile.android ? "microsoft.com: 1.0; android.com: 1.0;" : "microsoft.com: 1.0;"
        info.operationsSupported = supportedOperations
        info.eventsSupported = [.objectAdded, .objectRemoved, .storeAdded, .storeRemoved,
                                .devicePropChanged, .objectInfoChanged]
        info.devicePropertiesSupported = [.batteryLevel, .synchronizationPartner, .deviceFriendlyName]
        info.playbackFormats = [.undefined, .association, .text, .html, .wav, .mp3, .mpeg, .exifJPEG,
                                .gif, .png, .bmp, .heif, .dng, .ogg, .aac, .flac, .mp4Container,
                                .threeGPContainer, .m3uPlaylist, .plsPlaylist, .wplPlaylist]
        info.captureFormats = []
        info.manufacturer = profile.manufacturer
        info.model = profile.model
        info.deviceVersion = "1.0"
        info.serialNumber = profile.serialNumber
        return info
    }

    private static let supportedObjectProperties: [ObjectPropertyCode] = [
        .storageID, .objectFormat, .protectionStatus, .objectSize, .objectFileName,
        .dateModified, .parentObject, .persistentUniqueObjectIdentifier, .name, .dateAdded,
    ]

    private func propertyValue(_ node: Node, _ prop: ObjectPropertyCode) -> MTPValue? {
        switch prop {
        case .storageID: .uint32(node.storage)
        case .objectFormat: .uint16(node.format.rawValue)
        case .protectionStatus: .uint16(0)
        case .objectSize: .uint64(UInt64(node.data.count))
        case .objectFileName: .string(node.name)
        case .dateModified, .dateAdded: .string(MTPDateTime.format(node.modified))
        case .parentObject: .uint32(node.parent)
        case .persistentUniqueObjectIdentifier: .uint128(UInt128(node.handle))
        case .name: .string(node.name)
        default: nil
        }
    }

    private func objectInfo(_ node: Node) -> ObjectInfo {
        var info = ObjectInfo(filename: node.name, format: node.format, size: UInt64(node.data.count),
                              parent: node.parent, storageID: node.storage, modified: node.modified)
        info.associationType = node.isFolder ? AssociationType.genericFolder.rawValue : 0
        return info
    }

    private func descendants(of handle: UInt32) -> [UInt32] {
        var out: [UInt32] = []
        for n in nodes.values where n.parent == handle {
            out.append(n.handle)
            if n.isFolder { out += descendants(of: n.handle) }
        }
        return out
    }

    private func storageInfo(_ s: Storage) -> StorageInfo {
        let used = nodes.values.filter { $0.storage == s.id }.reduce(UInt64(0)) { $0 + UInt64($1.data.count) }
        var info = StorageInfo()
        info.storageType = StorageType.fixedRAM.rawValue
        info.filesystemType = FilesystemType.genericHierarchical.rawValue
        info.accessCapability = s.readOnly ? AccessCapability.readOnlyWithoutDeletion.rawValue : AccessCapability.readWrite.rawValue
        info.maxCapacity = s.capacity
        info.freeSpaceInBytes = s.capacity - min(s.capacity, used)
        info.storageDescription = s.description
        info.volumeIdentifier = String(format: "%08x", s.id)
        return info
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func execute(_ op: OperationCode, _ p: [UInt32], data: Data?,
                         respond: (ResponseCode, [UInt32], Data?) -> Result,
                         events: inout [Container]) -> Result {
        func param(_ i: Int) -> UInt32 { i < p.count ? p[i] : 0 }
        func ok(_ params: [UInt32] = [], data: Data? = nil) -> Result { respond(.ok, params, data) }
        func fail(_ code: ResponseCode) -> Result { respond(code, [], nil) }
        func event(_ code: EventCode, _ h: UInt32) {
            events.append(Container(type: .event, code: code.rawValue, transactionID: 0, parameters: [h]))
        }
        func dataset(_ d: some MTPDataset) -> Data { Data(d.encodedBytes) }
        func u32Array(_ a: [UInt32]) -> Data {
            var w = ByteWriter()
            w.write(array: a)
            return w.data
        }
        func storage(_ id: UInt32) -> Storage? { storages.first { $0.id == id } }
        func writable(_ id: UInt32) -> Bool { !(storage(id)?.readOnly ?? true) }
        func slice(_ node: Node, offset: UInt64, max: UInt32) -> Data {
            let start = Int(min(offset, UInt64(node.data.count)))
            let end = min(node.data.count, start + Int(max))
            return node.data.subdata(in: start..<end)
        }

        switch op {
        case .closeSession:
            sessionID = nil
            return ok()

        case .getStorageIDs:
            return ok(data: u32Array(storages.map(\.id)))

        case .getStorageInfo:
            guard let s = storage(param(0)) else { return fail(.invalidStorageID) }
            return ok(data: dataset(storageInfo(s)))

        case .getNumObjects, .getObjectHandles:
            let storageID = param(0), format = param(1), parent = param(2)
            if storageID != 0xFFFF_FFFF, storage(storageID) == nil { return fail(.invalidStorageID) }
            if parent != 0, parent != 0xFFFF_FFFF, nodes[parent]?.isFolder != true { return fail(.invalidParentObject) }
            let handles = nodes.values.filter { n in
                (storageID == 0xFFFF_FFFF || n.storage == storageID)
                    && (format == 0 || n.format.rawValue == format)
                    && (parent == 0 || n.parent == (parent == 0xFFFF_FFFF ? 0 : parent))
            }.map(\.handle).sorted()
            return op == .getNumObjects ? ok([UInt32(handles.count)]) : ok(data: u32Array(handles))

        case .getObjectInfo:
            guard let n = nodes[param(0)] else { return fail(.invalidObjectHandle) }
            return ok(data: dataset(objectInfo(n)))

        case .getObject:
            guard let n = nodes[param(0)] else { return fail(.invalidObjectHandle) }
            guard !n.isFolder else { return fail(.invalidObjectHandle) }
            return ok(data: n.data)

        case .getThumb:
            guard nodes[param(0)] != nil else { return fail(.invalidObjectHandle) }
            return fail(.noThumbnailPresent)

        case .getPartialObject:
            guard let n = nodes[param(0)], !n.isFolder else { return fail(.invalidObjectHandle) }
            let d = slice(n, offset: UInt64(param(1)), max: param(2))
            return ok([UInt32(d.count)], data: d)

        case AndroidOperation.getPartialObject64:
            guard let n = nodes[param(0)], !n.isFolder else { return fail(.invalidObjectHandle) }
            let d = slice(n, offset: UInt64(param(1)) | UInt64(param(2)) << 32, max: param(3))
            return ok([UInt32(d.count)], data: d)

        case .deleteObject:
            let h = param(0)
            if h == 0xFFFF_FFFF {
                let all = Array(nodes.keys)
                nodes.removeAll()
                all.forEach { event(.objectRemoved, $0) }
                return ok()
            }
            guard let n = nodes[h] else { return fail(.invalidObjectHandle) }
            guard writable(n.storage) else { return fail(.storeReadOnly) }
            for d in descendants(of: h) + [h] {
                nodes[d] = nil
                event(.objectRemoved, d)
            }
            return ok()

        case .sendObjectInfo:
            guard let data else { return fail(.invalidDataset) }
            guard let info = try? ObjectInfo(bytes: [UInt8](data)) else { return fail(.invalidDataset) }
            var storageID = param(0)
            if storageID == 0 { storageID = storages.first?.id ?? 0 }
            guard storage(storageID) != nil else { return fail(.invalidStorageID) }
            guard writable(storageID) else { return fail(.storeReadOnly) }
            var parent = param(1)
            if parent == 0xFFFF_FFFF { parent = 0 }
            if parent != 0 {
                guard let pn = nodes[parent], pn.isFolder, pn.storage == storageID else { return fail(.invalidParentObject) }
            }
            guard !info.filename.isEmpty else { return fail(.invalidDataset) }
            let handle = insert(Node(handle: 0, storage: storageID, parent: parent, name: info.filename,
                                     format: info.objectFormat, data: Data(),
                                     modified: info.modified ?? Date()))
            if !info.isFolder { pendingSendObject = (handle, UInt64(info.compressedSize)) }
            event(.objectAdded, handle)
            return ok([storageID, param(1), handle])

        case .sendObjectPropList:
            guard let data, let list = try? ObjectPropList(bytes: [UInt8](data)) else { return fail(.invalidDataset) }
            let storageID = param(0) == 0 ? storages.first?.id ?? 0 : param(0)
            guard storage(storageID) != nil else { return fail(.invalidStorageID) }
            let parent = param(1) == 0xFFFF_FFFF ? 0 : param(1)
            let format = ObjectFormat(UInt16(truncatingIfNeeded: param(2)))
            let size = UInt64(param(3)) << 32 | UInt64(param(4))
            guard let name = list.elements.first(where: { $0.property == .objectFileName })?.value.stringValue
            else { return fail(.invalidDataset) }
            let handle = insert(Node(handle: 0, storage: storageID, parent: parent, name: name,
                                     format: format, data: Data(), modified: Date()))
            if format != .association { pendingSendObject = (handle, size) }
            event(.objectAdded, handle)
            return ok([storageID, param(1), handle])

        case .sendObject:
            guard let pending = pendingSendObject, nodes[pending.handle] != nil else { return fail(.noValidObjectInfo) }
            nodes[pending.handle]!.data = data ?? Data()
            pendingSendObject = nil
            return ok()

        case .moveObject:
            guard var n = nodes[param(0)] else { return fail(.invalidObjectHandle) }
            guard storage(param(1)) != nil else { return fail(.invalidStorageID) }
            let parent = param(2) == 0xFFFF_FFFF ? 0 : param(2)
            if parent != 0, nodes[parent]?.isFolder != true { return fail(.invalidParentObject) }
            if parent == n.handle || descendants(of: n.handle).contains(parent) { return fail(.invalidParentObject) }
            n.storage = param(1)
            n.parent = parent
            nodes[n.handle] = n
            for d in descendants(of: n.handle) { nodes[d]?.storage = param(1) }
            event(.objectInfoChanged, n.handle)
            return ok()

        case .copyObject:
            guard let n = nodes[param(0)] else { return fail(.invalidObjectHandle) }
            guard storage(param(1)) != nil else { return fail(.invalidStorageID) }
            let parent = param(2) == 0xFFFF_FFFF ? 0 : param(2)
            if parent != 0, nodes[parent]?.isFolder != true { return fail(.invalidParentObject) }
            func copyTree(_ src: Node, to parent: UInt32) -> UInt32 {
                var c = src
                c.parent = parent
                c.storage = param(1)
                let h = insert(c)
                event(.objectAdded, h)
                for child in nodes.values.filter({ $0.parent == src.handle }).sorted(by: { $0.handle < $1.handle }) {
                    _ = copyTree(child, to: h)
                }
                return h
            }
            return ok([copyTree(n, to: parent)])

        case .getObjectPropsSupported:
            var w = ByteWriter()
            w.write(codes: Self.supportedObjectProperties)
            return ok(data: w.data)

        case .getObjectPropDesc:
            let prop = ObjectPropertyCode(UInt16(truncatingIfNeeded: param(0)))
            guard Self.supportedObjectProperties.contains(prop),
                let sample = propertyValue(Node(handle: 0, storage: 0, parent: 0, name: "", format: .undefined,
                                                data: Data(), modified: Date()), prop)
            else { return fail(.invalidObjectPropCode) }
            let form: PropertyForm = prop == .dateModified ? .dateTime : .none
            let desc = ObjectPropDesc(code: prop, dataType: sample.dataType, writable: prop == .objectFileName,
                                      defaultValue: sample.dataType == .string ? .string("") : sample, form: form)
            return ok(data: dataset(desc))

        case .getObjectPropValue:
            guard let n = nodes[param(0)] else { return fail(.invalidObjectHandle) }
            guard let v = propertyValue(n, ObjectPropertyCode(UInt16(truncatingIfNeeded: param(1)))) else {
                return fail(.objectPropNotSupported)
            }
            var w = ByteWriter()
            v.write(to: &w)
            return ok(data: w.data)

        case .setObjectPropValue:
            guard var n = nodes[param(0)] else { return fail(.invalidObjectHandle) }
            guard ObjectPropertyCode(UInt16(truncatingIfNeeded: param(1))) == .objectFileName else {
                return fail(.accessDenied)
            }
            var r = ByteReader([UInt8](data ?? Data()))
            guard let name = try? r.readString(), !name.isEmpty else { return fail(.invalidObjectPropValue) }
            n.name = name
            nodes[n.handle] = n
            event(.objectInfoChanged, n.handle)
            return ok()

        case .getObjectPropList:
            // Mirrors android.mtp.MtpDatabase.getObjectPropertyList.
            var handle = param(0)
            let format = param(1), property = param(2), group = param(3)
            var depth = param(4)
            if property == 0 { return fail(group == 0 ? .parameterNotSupported : .specificationByGroupUnsupported) }
            if depth == 0xFFFF_FFFF, handle == 0 || handle == 0xFFFF_FFFF { handle = 0xFFFF_FFFF; depth = 0 }
            guard depth == 0 || depth == 1 else { return fail(.specificationByDepthUnsupported) }
            var objects: [Node] = []
            if handle == 0xFFFF_FFFF {
                objects = Array(nodes.values)
            } else if handle != 0 {
                guard let n = nodes[handle] else { return fail(.invalidObjectHandle) }
                if format == 0 || n.format.rawValue == format { objects.append(n) }
            }
            if handle == 0 || depth == 1 {
                let parent = handle == 0xFFFF_FFFF ? 0 : handle
                objects += nodes.values.filter { $0.parent == parent && (format == 0 || $0.format.rawValue == format) }
            }
            let props = property == 0xFFFF_FFFF ? Self.supportedObjectProperties : [ObjectPropertyCode(UInt16(truncatingIfNeeded: property))]
            var list = ObjectPropList()
            for n in objects.sorted(by: { $0.handle < $1.handle }) {
                for prop in props {
                    if let v = propertyValue(n, prop) { list.elements.append(.init(handle: n.handle, property: prop, value: v)) }
                }
            }
            return ok(data: dataset(list))

        case .getObjectReferences:
            guard nodes[param(0)] != nil else { return fail(.invalidObjectHandle) }
            return ok(data: u32Array([]))

        case .setObjectReferences:
            return nodes[param(0)] != nil ? ok() : fail(.invalidObjectHandle)

        case .getDevicePropDesc, .getDevicePropValue:
            let code = DevicePropertyCode(UInt16(truncatingIfNeeded: param(0)))
            let desc: DevicePropDesc
            switch code {
            case .batteryLevel:
                desc = DevicePropDesc(code: code, dataType: .uint8, writable: false, factoryDefault: .uint8(0),
                                      currentValue: .uint8(87), form: .range(min: .uint8(0), max: .uint8(100), step: .uint8(1)))
            case .deviceFriendlyName:
                desc = DevicePropDesc(code: code, dataType: .string, writable: true, factoryDefault: .string(profile.model),
                                      currentValue: .string(friendlyName))
            case .synchronizationPartner:
                desc = DevicePropDesc(code: code, dataType: .string, writable: true, factoryDefault: .string(""),
                                      currentValue: .string(""))
            default:
                return fail(.devicePropNotSupported)
            }
            if op == .getDevicePropValue {
                var w = ByteWriter()
                desc.currentValue.write(to: &w)
                return ok(data: w.data)
            }
            return ok(data: dataset(desc))

        case .setDevicePropValue:
            guard DevicePropertyCode(UInt16(truncatingIfNeeded: param(0))) == .deviceFriendlyName else {
                return fail(.accessDenied)
            }
            var r = ByteReader([UInt8](data ?? Data()))
            friendlyName = (try? r.readString()) ?? friendlyName
            return ok()

        case AndroidOperation.beginEditObject:
            guard let n = nodes[param(0)], !n.isFolder else { return fail(.invalidObjectHandle) }
            editing.insert(n.handle)
            return ok()

        case AndroidOperation.sendPartialObject:
            let h = param(0)
            guard nodes[h] != nil else { return fail(.invalidObjectHandle) }
            guard editing.contains(h) else { return fail(.generalError) }
            let offset = Int(UInt64(param(1)) | UInt64(param(2)) << 32)
            let bytes = data ?? Data()
            guard bytes.count == Int(param(3)) else { return fail(.incompleteTransfer) }
            var content = nodes[h]!.data
            if content.count < offset + bytes.count { content.append(Data(count: offset + bytes.count - content.count)) }
            content.replaceSubrange(offset..<offset + bytes.count, with: bytes)
            nodes[h]!.data = content
            nodes[h]!.modified = Date()
            return ok()

        case AndroidOperation.truncateObject:
            let h = param(0)
            guard nodes[h] != nil else { return fail(.invalidObjectHandle) }
            guard editing.contains(h) else { return fail(.generalError) }
            let size = Int(UInt64(param(1)) | UInt64(param(2)) << 32)
            var content = nodes[h]!.data
            if size < content.count { content = content.prefix(size) } else { content.append(Data(count: size - content.count)) }
            nodes[h]!.data = content
            return ok()

        case AndroidOperation.endEditObject:
            let h = param(0)
            guard editing.remove(h) != nil else { return fail(.generalError) }
            event(.objectInfoChanged, h)
            return ok()

        default:
            return fail(.operationNotSupported)
        }
    }
}
