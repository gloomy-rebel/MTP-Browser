import Foundation

/// An MTP session with one device.
///
/// The actor runs on its own serial dispatch queue, so the transport's blocking USB I/O never
/// occupies Swift's cooperative thread pool, and transactions are naturally serialized.
public actor MTPDevice {
    public nonisolated let transport: any MTPTransport
    public nonisolated let sessionID: UInt32

    private let executorQueue: DispatchSerialQueue
    public nonisolated var unownedExecutor: UnownedSerialExecutor { executorQueue.asUnownedSerialExecutor() }

    /// DeviceInfo fetched when the session was opened.
    public private(set) var deviceInfo = DeviceInfo()
    public private(set) var isSessionOpen = false

    /// List folders with one GetObjectPropList round-trip when the device supports it.
    public var prefersObjectPropListForListing = true

    private var nextTransactionID: UInt32 = 1
    private var subscribers: [UUID: AsyncStream<MTPEvent>.Continuation] = [:]
    private var eventPump: Task<Void, Never>?
    private var propListListingFailed = false
    var childrenCache: [ChildrenKey: [MTPObject]] = [:]
    var storageCache: [MTPStorage]?

    struct ChildrenKey: Hashable {
        let storage: UInt32
        let parent: UInt32
    }

    public init(transport: any MTPTransport, sessionID: UInt32 = 1) {
        self.transport = transport
        self.sessionID = sessionID
        self.executorQueue = DispatchSerialQueue(label: "rebel.gloomy.MTPKit.MTPDevice")
    }

    /// Opens the USB interface of `descriptor` and starts an MTP session.
    public static func connect(_ descriptor: MTPDeviceDescriptor) async throws -> MTPDevice {
        let device = MTPDevice(transport: try USBTransport(device: descriptor))
        do {
            try await device.openSession()
        } catch {
            device.transport.close()
            throw error
        }
        return device
    }

    // MARK: - Session

    /// GetDeviceInfo + OpenSession (recovering from a session left open by a previous client).
    public func openSession() throws {
        deviceInfo = try getDeviceInfo()
        do {
            try transact(.openSession, [sessionID])
        } catch MTPError.response(.sessionAlreadyOpen, _) {
            isSessionOpen = true
            _ = try? transact(.closeSession)
            isSessionOpen = false
            try transact(.openSession, [sessionID])
        }
        isSessionOpen = true
        nextTransactionID = 1
        startEventPump()
    }

    /// CloseSession and release the transport.
    public func close() {
        if isSessionOpen { _ = try? transact(.closeSession) }
        isSessionOpen = false
        eventPump?.cancel()
        eventPump = nil
        transport.close()
        for c in subscribers.values { c.finish() }
        subscribers.removeAll()
    }

    // MARK: - Transactions

    private func allocateTransactionID(for op: OperationCode) -> UInt32 {
        // OpenSession and anything outside a session use transaction ID 0.
        if op == .openSession || !isSessionOpen { return 0 }
        let tid = nextTransactionID
        nextTransactionID = nextTransactionID >= 0xFFFF_FFFE ? 1 : nextTransactionID + 1
        return tid
    }

    /// Runs one transaction: command → optional data phase → response. Throws
    /// `MTPError.response` for non-OK responses.
    @discardableResult
    public func transact(
        _ op: OperationCode, _ params: [UInt32] = [],
        send: (source: any MTPDataSource, length: UInt64)? = nil,
        receive sink: (any MTPDataSink)? = nil,
        control: TransferControl = .none
    ) throws -> MTPResponse {
        let tid = allocateTransactionID(for: op)
        do {
            try transport.send(command: .command(op, transactionID: tid, params))
            var early: Container?
            if let send {
                try transport.sendData(
                    code: op.rawValue, transactionID: tid, length: send.length, from: send.source,
                    control: control)
            } else if let sink {
                if case .response(let c) = try transport.receiveData(into: sink, control: control) {
                    early = c
                }
            }
            var container = try early ?? transport.receiveResponse()
            // Discard stale responses (e.g. from a transaction that timed out earlier).
            var discarded = 0
            while container.transactionID != tid, early == nil, discarded < 4 {
                container = try transport.receiveResponse()
                discarded += 1
            }
            let response = MTPResponse(container)
            guard response.code == .ok else { throw MTPError.response(response.code, operation: op) }
            return response
        } catch MTPError.disconnected {
            isSessionOpen = false
            throw MTPError.disconnected
        }
    }

    /// Runs a transaction with a device → host data phase and returns the bytes.
    public func transactData(_ op: OperationCode, _ params: [UInt32] = []) throws -> ([UInt8], MTPResponse) {
        let sink = DataSink()
        let response = try transact(op, params, receive: sink)
        return ([UInt8](sink.data), response)
    }

    /// Runs a transaction with a small host → device data phase.
    @discardableResult
    public func transact(_ op: OperationCode, _ params: [UInt32] = [], sending bytes: [UInt8]) throws -> MTPResponse {
        try transact(op, params, send: (DataSource(Data(bytes)), UInt64(bytes.count)))
    }

    public func supports(_ op: OperationCode) -> Bool {
        // Some devices send an empty list; in that case just try.
        deviceInfo.operationsSupported.isEmpty || deviceInfo.supports(op)
    }

    func require(_ op: OperationCode) throws {
        guard supports(op) else { throw MTPError.operationNotSupported(op) }
    }

    func requireAndroid(_ op: OperationCode) throws {
        guard deviceInfo.supportsAndroid(op) else { throw MTPError.operationNotSupported(op) }
    }

    // MARK: - Device

    public func getDeviceInfo() throws -> DeviceInfo {
        let (bytes, _) = try transactData(.getDeviceInfo)
        return try DeviceInfo(bytes: bytes)
    }

    public func devicePropertyDescription(_ code: DevicePropertyCode) throws -> DevicePropDesc {
        try require(.getDevicePropDesc)
        let (bytes, _) = try transactData(.getDevicePropDesc, [UInt32(code.rawValue)])
        return try DevicePropDesc(bytes: bytes)
    }

    public func devicePropertyValue(_ code: DevicePropertyCode) throws -> MTPValue {
        try devicePropertyDescription(code).currentValue
    }

    public func setDevicePropertyValue(_ code: DevicePropertyCode, _ value: MTPValue) throws {
        try require(.setDevicePropValue)
        var w = ByteWriter()
        value.write(to: &w)
        try transact(.setDevicePropValue, [UInt32(code.rawValue)], sending: w.bytes)
    }

    // MARK: - Storage

    public func storageIDs() throws -> [UInt32] {
        let (bytes, _) = try transactData(.getStorageIDs)
        var r = ByteReader(bytes)
        return try r.readArray(UInt32.self)
    }

    public func storageInfo(_ storageID: UInt32) throws -> StorageInfo {
        let (bytes, _) = try transactData(.getStorageInfo, [storageID])
        return try StorageInfo(bytes: bytes)
    }

    /// All storages with unique names (cached until a store event arrives).
    public func storages(refresh: Bool = false) throws -> [MTPStorage] {
        if !refresh, let storageCache { return storageCache }
        var result: [MTPStorage] = []
        var used: Set<String> = []
        for id in try storageIDs() {
            // Android reports logical IDs with the low 16 bits 0 for unavailable stores.
            guard let info = try? storageInfo(id) else { continue }
            var base = info.storageDescription.trimmingCharacters(in: .whitespaces)
            if base.isEmpty { base = info.volumeIdentifier.trimmingCharacters(in: .whitespaces) }
            if base.isEmpty { base = String(format: "Storage %08X", id) }
            base = base.replacingOccurrences(of: "/", with: "-")
            var name = base
            var n = 2
            while used.contains(name.lowercased()) {
                name = "\(base) (\(n))"
                n += 1
            }
            used.insert(name.lowercased())
            result.append(MTPStorage(id: id, info: info, name: name))
        }
        storageCache = result
        return result
    }

    // MARK: - Objects

    /// GetObjectHandles. `parent` = `MTPObject.rootHandle` lists the root of `storage`.
    public func objectHandles(storage: UInt32 = 0xFFFF_FFFF, format: ObjectFormat? = nil,
                              parent: UInt32 = MTPObject.rootHandle) throws -> [UInt32] {
        let (bytes, _) = try transactData(
            .getObjectHandles, [storage, UInt32(format?.rawValue ?? 0), parent])
        var r = ByteReader(bytes)
        return try r.readArray(UInt32.self)
    }

    public func objectInfo(_ handle: UInt32) throws -> ObjectInfo {
        let (bytes, _) = try transactData(.getObjectInfo, [handle])
        return try ObjectInfo(bytes: bytes)
    }

    /// ObjectInfo as an `MTPObject`, with the 64-bit size fetched when it exceeds 4 GiB.
    public func object(_ handle: UInt32) throws -> MTPObject {
        let info = try objectInfo(handle)
        var size: UInt64?
        if info.sizeIsTruncated { size = try? objectSize(handle) }
        return MTPObject(handle: handle, info: info, size: size)
    }

    /// 64-bit ObjectSize property.
    public func objectSize(_ handle: UInt32) throws -> UInt64 {
        let value = try objectPropertyValue(handle, .objectSize, type: .uint64)
        guard let size = value.integerValue else { throw MTPError.malformed("ObjectSize is \(value)") }
        return size
    }

    /// Children of a folder (or of the storage root). Cached until an event or a change made
    /// through this session invalidates them.
    public func children(of parent: UInt32 = MTPObject.rootHandle, storage: UInt32) throws -> [MTPObject] {
        let key = ChildrenKey(storage: storage, parent: parent)
        if let cached = childrenCache[key] { return cached }
        var result: [MTPObject]?
        if prefersObjectPropListForListing, !propListListingFailed, deviceInfo.supports(.getObjectPropList) {
            do {
                result = try childrenViaObjectPropList(of: parent, storage: storage)
            } catch MTPError.disconnected {
                throw MTPError.disconnected
            } catch {
                propListListingFailed = true
            }
        }
        if result == nil {
            result = try objectHandles(storage: storage, parent: parent).map { try object($0) }
        }
        let sorted = result!.sorted {
            $0.isFolder != $1.isFolder ? $0.isFolder : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        childrenCache[key] = sorted
        return sorted
    }

    /// One round-trip listing: GetObjectPropList(handle: parent, all properties, depth 1).
    /// Android returns the folder itself plus its children (and, for the root, children of
    /// every storage), so results are filtered on ParentObject and StorageID.
    private func childrenViaObjectPropList(of parent: UInt32, storage: UInt32) throws -> [MTPObject] {
        let isRoot = parent == MTPObject.rootHandle || parent == 0
        let list = try objectPropertyList(isRoot ? 0 : parent, property: nil, depth: 1)
        var out: [MTPObject] = []
        for (handle, props) in list.byHandle {
            guard let object = MTPObject(handle: handle, properties: props) else {
                throw MTPError.malformed("ObjectPropList without ObjectFileName")
            }
            let parentMatches = isRoot ? object.parent == MTPObject.rootHandle : object.parent == parent
            if parentMatches, object.storageID == storage, handle != parent { out.append(object) }
        }
        return out
    }

    // MARK: - Object properties

    public func objectPropertiesSupported(format: ObjectFormat) throws -> [ObjectPropertyCode] {
        try require(.getObjectPropsSupported)
        let (bytes, _) = try transactData(.getObjectPropsSupported, [UInt32(format.rawValue)])
        var r = ByteReader(bytes)
        return try r.readCodes()
    }

    public func objectPropertyDescription(_ property: ObjectPropertyCode, format: ObjectFormat) throws -> ObjectPropDesc {
        try require(.getObjectPropDesc)
        let (bytes, _) = try transactData(.getObjectPropDesc, [UInt32(property.rawValue), UInt32(format.rawValue)])
        return try ObjectPropDesc(bytes: bytes)
    }

    /// GetObjectPropValue. The wire format carries no type, so the caller supplies it (see
    /// `objectPropertyDescription`).
    public func objectPropertyValue(_ handle: UInt32, _ property: ObjectPropertyCode, type: DataType) throws -> MTPValue {
        try require(.getObjectPropValue)
        let (bytes, _) = try transactData(.getObjectPropValue, [handle, UInt32(property.rawValue)])
        var r = ByteReader(bytes)
        return try MTPValue.read(type, from: &r)
    }

    public func setObjectPropertyValue(_ handle: UInt32, _ property: ObjectPropertyCode, _ value: MTPValue) throws {
        try require(.setObjectPropValue)
        var w = ByteWriter()
        value.write(to: &w)
        try transact(.setObjectPropValue, [handle, UInt32(property.rawValue)], sending: w.bytes)
        invalidateCaches()
    }

    /// GetObjectPropList. `property: nil` requests all properties; `depth` 0 is the object
    /// itself, 1 its direct children.
    public func objectPropertyList(_ handle: UInt32, format: ObjectFormat? = nil,
                                   property: ObjectPropertyCode? = nil, depth: UInt32 = 0) throws -> ObjectPropList {
        try require(.getObjectPropList)
        let (bytes, _) = try transactData(
            .getObjectPropList,
            [handle, UInt32(format?.rawValue ?? 0), property.map { UInt32($0.rawValue) } ?? 0xFFFF_FFFF, 0, depth])
        return try ObjectPropList(bytes: bytes)
    }

    // MARK: - Reading

    /// Downloads an object to a local file (streamed; works for objects larger than 4 GiB).
    public func download(_ handle: UInt32, to url: URL, expectedSize: UInt64 = 0,
                         progress: MTPProgressHandler? = nil) throws {
        let sink = try FileSink(url: url)
        do {
            try transact(.getObject, [handle], receive: sink,
                         control: TransferControl(progress: progress, expectedTotal: expectedSize))
            try sink.close()
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    public func downloadData(_ handle: UInt32, progress: MTPProgressHandler? = nil) throws -> Data {
        let sink = DataSink()
        try transact(.getObject, [handle], receive: sink, control: TransferControl(progress: progress))
        return sink.data
    }

    public func thumbnail(_ handle: UInt32) throws -> Data {
        let sink = DataSink()
        try transact(.getThumb, [handle], receive: sink)
        return sink.data
    }

    /// Reads a byte range. Uses Android's GetPartialObject64 when available (64-bit offsets),
    /// otherwise PTP GetPartialObject (32-bit offsets).
    public func read(_ handle: UInt32, offset: UInt64, length: UInt32) throws -> Data {
        let sink = DataSink()
        if deviceInfo.supportsAndroid(AndroidOperation.getPartialObject64) {
            try transact(AndroidOperation.getPartialObject64,
                         [handle, UInt32(truncatingIfNeeded: offset), UInt32(truncatingIfNeeded: offset >> 32), length],
                         receive: sink)
        } else {
            try require(.getPartialObject)
            guard offset <= UInt64(UInt32.max) else {
                throw MTPError.invalidArgument("offset beyond 4 GiB needs GetPartialObject64 (Android)")
            }
            try transact(.getPartialObject, [handle, UInt32(offset), length], receive: sink)
        }
        return sink.data
    }

    // MARK: - Writing

    /// Uploads a local file into `parent` (a folder handle or `MTPObject.rootHandle`).
    @discardableResult
    public func upload(from url: URL, name: String? = nil, to parent: UInt32 = MTPObject.rootHandle,
                       storage: UInt32, progress: MTPProgressHandler? = nil) throws -> MTPObject {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        let modified = attributes[.modificationDate] as? Date
        return try upload(source: try FileSource(url: url), size: size, name: name ?? url.lastPathComponent,
                          to: parent, storage: storage, modified: modified, progress: progress)
    }

    @discardableResult
    public func upload(data: Data, name: String, to parent: UInt32 = MTPObject.rootHandle,
                       storage: UInt32, progress: MTPProgressHandler? = nil) throws -> MTPObject {
        try upload(source: DataSource(data), size: UInt64(data.count), name: name, to: parent,
                   storage: storage, modified: Date(), progress: progress)
    }

    /// Two-step upload: object metadata (SendObjectPropList when supported, else
    /// SendObjectInfo), then the bytes (SendObject).
    public func upload(source: any MTPDataSource, size: UInt64, name: String, to parent: UInt32,
                       storage: UInt32, modified: Date?, progress: MTPProgressHandler?) throws -> MTPObject {
        let format = ObjectFormat.forFileExtension((name as NSString).pathExtension)
        let handle = try createObject(name: name, format: format, size: size, parent: parent,
                                      storage: storage, modified: modified)
        defer { invalidateCaches() }
        do {
            try transact(.sendObject, send: (source, size), control: TransferControl(progress: progress, expectedTotal: size))
        } catch {
            // Don't leave a zero-length placeholder behind.
            if error as? MTPError != .disconnected { _ = try? transact(.deleteObject, [handle, 0]) }
            throw error
        }
        return MTPObject(handle: handle, storageID: storage, parent: parent, name: name, format: format,
                         size: size, modified: modified)
    }

    /// Creates a folder and returns it.
    @discardableResult
    public func createFolder(named name: String, in parent: UInt32 = MTPObject.rootHandle,
                             storage: UInt32) throws -> MTPObject {
        let handle = try createObject(name: name, format: .association, size: 0, parent: parent,
                                      storage: storage, modified: Date())
        invalidateCaches()
        return MTPObject(handle: handle, storageID: storage, parent: parent, name: name,
                         format: .association, size: 0, modified: Date())
    }

    private func createObject(name: String, format: ObjectFormat, size: UInt64, parent: UInt32,
                              storage: UInt32, modified: Date?) throws -> UInt32 {
        guard !name.isEmpty, !name.contains("/") else { throw MTPError.invalidArgument("invalid name \"\(name)\"") }
        // Android implements SendObjectInfo only; prefer SendObjectPropList elsewhere since it
        // carries a 64-bit size.
        if !deviceInfo.isAndroid, deviceInfo.supports(.sendObjectPropList) {
            var elements = [ObjectPropListElement(handle: 0, property: .objectFileName, value: .string(name))]
            if let modified {
                elements.append(.init(handle: 0, property: .dateModified, value: .string(MTPDateTime.format(modified))))
            }
            if format == .association {
                elements.append(.init(handle: 0, property: .associationType, value: .uint16(AssociationType.genericFolder.rawValue)))
            }
            let response = try transact(
                .sendObjectPropList,
                [storage, parent, UInt32(format.rawValue), UInt32(truncatingIfNeeded: size >> 32), UInt32(truncatingIfNeeded: size)],
                sending: ObjectPropList(elements).encodedBytes)
            return response[2]
        }
        let info = ObjectInfo(filename: name, format: format, size: size, parent: parent == MTPObject.rootHandle ? 0 : parent,
                              storageID: storage, modified: modified)
        let response = try transact(.sendObjectInfo, [storage, parent], sending: info.encodedBytes)
        return response[2]
    }

    public func delete(_ handle: UInt32) throws {
        defer { invalidateCaches() }
        try transact(.deleteObject, [handle, 0])
    }

    public func move(_ handle: UInt32, toStorage storage: UInt32, parent: UInt32 = MTPObject.rootHandle) throws {
        try require(.moveObject)
        defer { invalidateCaches() }
        try transact(.moveObject, [handle, storage, parent])
    }

    @discardableResult
    public func copy(_ handle: UInt32, toStorage storage: UInt32, parent: UInt32 = MTPObject.rootHandle) throws -> UInt32 {
        try require(.copyObject)
        defer { invalidateCaches() }
        return try transact(.copyObject, [handle, storage, parent])[0]
    }

    public func rename(_ handle: UInt32, to name: String) throws {
        guard !name.isEmpty, !name.contains("/") else { throw MTPError.invalidArgument("invalid name \"\(name)\"") }
        try setObjectPropertyValue(handle, .objectFileName, .string(name))
    }

    // MARK: - Android edit extensions

    public func beginEdit(_ handle: UInt32) throws {
        try requireAndroid(AndroidOperation.beginEditObject)
        try transact(AndroidOperation.beginEditObject, [handle])
    }

    public func endEdit(_ handle: UInt32) throws {
        try requireAndroid(AndroidOperation.endEditObject)
        defer { invalidateCaches() }
        try transact(AndroidOperation.endEditObject, [handle])
    }

    /// SendPartialObject: writes `length` bytes from `source` at `offset`. Must be inside
    /// `beginEdit` / `endEdit`.
    public func writePartial(_ handle: UInt32, at offset: UInt64, from source: any MTPDataSource,
                             length: UInt32, progress: MTPProgressHandler? = nil) throws {
        try requireAndroid(AndroidOperation.sendPartialObject)
        try transact(AndroidOperation.sendPartialObject,
                     [handle, UInt32(truncatingIfNeeded: offset), UInt32(truncatingIfNeeded: offset >> 32), length],
                     send: (source, UInt64(length)),
                     control: TransferControl(progress: progress, expectedTotal: UInt64(length)))
    }

    public func writePartial(_ handle: UInt32, at offset: UInt64, data: Data) throws {
        guard data.count <= Int(UInt32.max) else { throw MTPError.invalidArgument("chunk too large") }
        try writePartial(handle, at: offset, from: DataSource(data), length: UInt32(data.count))
    }

    /// TruncateObject: sets the object size. Must be inside `beginEdit` / `endEdit`.
    public func truncate(_ handle: UInt32, to size: UInt64) throws {
        try requireAndroid(AndroidOperation.truncateObject)
        try transact(AndroidOperation.truncateObject,
                     [handle, UInt32(truncatingIfNeeded: size), UInt32(truncatingIfNeeded: size >> 32)])
    }

    /// Runs `body` between BeginEditObject and EndEditObject; EndEditObject is sent even if
    /// `body` throws.
    public func withEditing<T: Sendable>(_ handle: UInt32, _ body: @Sendable (isolated MTPDevice) throws -> T) throws -> T {
        try beginEdit(handle)
        let result: T
        do {
            result = try body(self)
        } catch {
            try? endEdit(handle)
            throw error
        }
        try endEdit(handle)
        return result
    }

    // MARK: - Events

    /// A new stream of device events. Any number of subscribers may listen.
    public func events() -> AsyncStream<MTPEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: MTPEvent.self, bufferingPolicy: .bufferingNewest(256))
        let id = UUID()
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSubscriber(id) }
        }
        return stream
    }

    private func removeSubscriber(_ id: UUID) { subscribers[id] = nil }

    private func startEventPump() {
        guard eventPump == nil else { return }
        let stream = transport.events
        eventPump = Task { [weak self] in
            for await container in stream {
                await self?.dispatch(MTPEvent(container))
            }
            await self?.eventStreamEnded()
        }
    }

    private func dispatch(_ event: MTPEvent) {
        switch event.code {
        case .storeAdded, .storeRemoved, .storageInfoChanged:
            storageCache = nil
            childrenCache.removeAll()
        case .objectAdded, .objectRemoved, .objectInfoChanged, .objectPropChanged, .deviceReset:
            childrenCache.removeAll()
        default:
            break
        }
        for c in subscribers.values { c.yield(event) }
    }

    private func eventStreamEnded() {
        for c in subscribers.values { c.finish() }
        subscribers.removeAll()
    }

    /// Drops cached listings (call after changing the device through another session).
    public func invalidateCaches() {
        childrenCache.removeAll()
        storageCache = nil
    }
}
