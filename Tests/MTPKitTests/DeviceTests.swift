import Foundation
import Testing
@testable import MTPKit

/// End-to-end tests of the initiator (MTPDevice) against the in-memory Android responder.
@Suite("MTPDevice ↔ virtual responder")
struct DeviceTests {
    let responder: VirtualResponder
    let transport: VirtualTransport
    let device: MTPDevice

    init() async throws {
        responder = .samplePhone()
        transport = VirtualTransport(responder: responder)
        device = MTPDevice(transport: transport)
        try await device.openSession()
    }

    static func make(_ profile: VirtualResponder.Profile) async throws -> (VirtualResponder, MTPDevice) {
        let r = VirtualResponder.samplePhone(profile: profile)
        let d = MTPDevice(transport: VirtualTransport(responder: r))
        try await d.openSession()
        return (r, d)
    }

    var storageID: UInt32 { 0x0001_0001 }

    // MARK: Session

    @Test func sessionAndDeviceInfo() async throws {
        let info = await device.deviceInfo
        #expect(info.isAndroid)
        #expect(info.model == "Virtual Pixel")
        #expect(await device.isSessionOpen)
        for op in AndroidOperation.all { #expect(info.supportsAndroid(op)) }
    }

    @Test func transactionIDsFollowTheSpec() async throws {
        _ = try await device.storageIDs()
        _ = try await device.storageIDs()
        let commands = transport.trace.filter { $0.type == .command }
        #expect(commands.map { OperationCode($0.code) } == [.getDeviceInfo, .openSession, .getStorageIDs, .getStorageIDs])
        #expect(commands.map(\.transactionID) == [0, 0, 1, 2])
        // Every response echoes its command's transaction ID.
        let responses = transport.trace.filter { $0.type == .response }
        #expect(responses.map(\.transactionID) == [0, 0, 1, 2])
    }

    @Test func recoversFromSessionAlreadyOpen() async throws {
        let r = VirtualResponder(sessionAlreadyOpen: true)
        r.addStorage(id: 1, description: "S")
        let d = MTPDevice(transport: VirtualTransport(responder: r))
        try await d.openSession()
        #expect(await d.isSessionOpen)
        #expect(r.log.contains(.closeSession))
        #expect(try await d.storageIDs() == [1])
    }

    @Test func deviceProperties() async throws {
        #expect(try await device.devicePropertyValue(.batteryLevel) == .uint8(87))
        try await device.setDevicePropertyValue(.deviceFriendlyName, .string("Raven's phone"))
        #expect(try await device.devicePropertyValue(.deviceFriendlyName).stringValue == "Raven's phone")
        await #expect(throws: MTPError.response(.devicePropNotSupported, operation: .getDevicePropDesc)) {
            try await device.devicePropertyDescription(.whiteBalance)
        }
    }

    // MARK: Listing & paths

    @Test func storages() async throws {
        let storages = try await device.storages()
        #expect(storages.map(\.name) == ["Internal shared storage"])
        #expect(storages[0].info.maxCapacity == 64 << 30)
    }

    @Test func listingViaPropListMatchesObjectInfoListing() async throws {
        let fast = try await device.children(of: MTPObject.rootHandle, storage: storageID)
        #expect(responder.log.contains(.getObjectPropList))
        #expect(fast.first?.name == "Alarms")
        #expect(fast.allSatisfy { $0.isFolder })

        await device.invalidateCaches()
        await device.setPrefersObjectPropList(false)
        let slow = try await device.children(of: MTPObject.rootHandle, storage: storageID)
        #expect(fast == slow)

        let dcim = try #require(fast.first { $0.name == "DCIM" })
        let camera = try await device.children(of: dcim.handle, storage: storageID)
        #expect(camera.map(\.name) == ["Camera"])
    }

    @Test func plainPTPDeviceListsWithObjectInfo() async throws {
        let (r, d) = try await Self.make(.plainPTP)
        let root = try await d.children(of: MTPObject.rootHandle, storage: 0x0001_0001)
        #expect(!root.isEmpty)
        #expect(!r.log.contains(.getObjectPropList))
        #expect(r.log.contains(.getObjectInfo))
    }

    @Test func resolvePaths() async throws {
        let file = try await device.resolve("/Internal shared storage/DCIM/Camera/PXL_20261128_0003.jpg")
        #expect(file.object?.name == "PXL_20261128_0003.jpg")
        #expect(file.storage?.id == storageID)
        // Storage name may be omitted on single-storage devices; matching is case-insensitive.
        let same = try await device.resolve("dcim/camera/pxl_20261128_0003.JPG")
        #expect(same.object?.handle == file.object?.handle)
        #expect(try await device.resolve("/").storage == nil)
        await #expect(throws: MTPError.notFound("/Internal shared storage/DCIM/Nope")) {
            try await device.resolve("/Internal shared storage/DCIM/Nope")
        }
        let object = try #require(file.object)
        #expect(try await device.path(of: object) == "/Internal shared storage/DCIM/Camera/PXL_20261128_0003.jpg")
    }

    // MARK: Transfers

    @Test func uploadAndDownloadData() async throws {
        let payload = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let progress = ProgressLog()
        let uploaded = try await device.upload(data: payload, name: "blob.bin", storage: storageID) { progress.add($0, $1) }
        #expect(responder.contents(of: uploaded.handle) == payload)
        let last = try #require(progress.last)
        #expect(last.0 == UInt64(payload.count) && last.1 == UInt64(payload.count))
        #expect(responder.log.suffix(2) == [.sendObjectInfo, .sendObject])

        let downloaded = try await device.downloadData(uploaded.handle)
        #expect(downloaded == payload)

        let listed = try await device.children(of: MTPObject.rootHandle, storage: storageID)
        #expect(listed.contains { $0.name == "blob.bin" && $0.size == UInt64(payload.count) })
    }

    @Test func emptyFileUpload() async throws {
        let o = try await device.upload(data: Data(), name: "empty.txt", storage: storageID)
        #expect(responder.contents(of: o.handle) == Data())
        #expect(try await device.downloadData(o.handle) == Data())
    }

    @Test func fileTreeRoundTrip() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mtpkit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let source = tmp.appendingPathComponent("Album")
        try FileManager.default.createDirectory(at: source.appendingPathComponent("Nested"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 100_000).write(to: source.appendingPathComponent("one.jpg"))
        try Data("two".utf8).write(to: source.appendingPathComponent("Nested/two.txt"))

        let folder = try await device.uploadTree(source, to: MTPObject.rootHandle, storage: storageID)
        #expect(folder.isFolder)
        let resolved = try await device.resolve("/Album/Nested/two.txt")
        #expect(resolved.object?.size == 3)

        let out = tmp.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try await device.downloadTree(folder, into: out)
        #expect(try Data(contentsOf: out.appendingPathComponent("Album/one.jpg")) == Data(repeating: 1, count: 100_000))
        #expect(try String(contentsOf: out.appendingPathComponent("Album/Nested/two.txt"), encoding: .utf8) == "two")
    }

    @Test func partialReadUsesAndroid64BitOperation() async throws {
        let file = try #require(try await device.resolve("/Download/readme.txt").object)
        let data = try await device.read(file.handle, offset: 6, length: 4)
        #expect(String(decoding: data, as: UTF8.self) == "from")
        #expect(responder.log.last == AndroidOperation.getPartialObject64)
    }

    @Test func partialReadFallsBackToPTP() async throws {
        let (r, d) = try await Self.make(.genericMTP)
        let file = try #require(try await d.resolve("/Download/readme.txt").object)
        let data = try await d.read(file.handle, offset: 0, length: 5)
        #expect(String(decoding: data, as: UTF8.self) == "Hello")
        #expect(r.log.last == .getPartialObject)
    }

    @Test func genericDeviceUploadsWithSendObjectPropList() async throws {
        let (r, d) = try await Self.make(.genericMTP)
        let o = try await d.upload(data: Data("x".utf8), name: "x.txt", storage: 0x0001_0001)
        #expect(r.log.suffix(2) == [.sendObjectPropList, .sendObject])
        #expect(r.contents(of: o.handle) == Data("x".utf8))
    }

    // MARK: Object management

    @Test func folderRenameMoveCopyDelete() async throws {
        let folder = try await device.createFolder(named: "Backup", storage: storageID)
        let file = try #require(try await device.resolve("/Download/readme.txt").object)

        try await device.rename(file.handle, to: "notes.txt")
        #expect(try await device.resolve("/Download/notes.txt").object?.handle == file.handle)

        let copy = try await device.copy(file.handle, toStorage: storageID, parent: folder.handle)
        #expect(responder.contents(of: copy) == responder.contents(of: file.handle))

        try await device.move(file.handle, toStorage: storageID, parent: folder.handle)
        let backup = try await device.children(of: folder.handle, storage: storageID)
        #expect(backup.map(\.name) == ["notes.txt", "notes.txt"])

        let before = responder.objectCount
        try await device.delete(folder.handle)
        #expect(responder.objectCount == before - 3)
        await #expect(throws: MTPError.self) { try await device.resolve("/Backup") }
    }

    @Test func invalidHandleReportsResponseCode() async throws {
        await #expect(throws: MTPError.response(.invalidObjectHandle, operation: .getObjectInfo)) {
            try await device.objectInfo(0xDEAD)
        }
        // The session is still usable afterwards.
        #expect(try await device.storageIDs() == [storageID])
    }

    @Test func objectProperties() async throws {
        let file = try #require(try await device.resolve("/Download/readme.txt").object)
        #expect(try await device.objectSize(file.handle) == 35)
        let supported = try await device.objectPropertiesSupported(format: .text)
        #expect(supported.contains(.objectFileName))
        let desc = try await device.objectPropertyDescription(.objectFileName, format: .text)
        #expect(desc.dataType == .string)
        #expect(desc.writable)
        let list = try await device.objectPropertyList(file.handle)
        #expect(list.byHandle.count == 1)
        #expect(list.byHandle[0].properties[.objectFileName] == .string("readme.txt"))
    }

    // MARK: Android edit extensions

    @Test func androidEditWriteAndTruncate() async throws {
        let file = try #require(try await device.resolve("/Download/readme.txt").object)
        let handle = file.handle
        try await device.withEditing(handle) { device in
            try device.writePartial(handle, at: 0, data: Data("HELLO".utf8))
            try device.writePartial(handle, at: 35, data: Data("+tail".utf8))  // append
        }
        #expect(String(decoding: responder.contents(of: handle)!, as: UTF8.self)
                == "HELLO from the virtual MTP device.\n+tail")

        try await device.withEditing(handle) { try $0.truncate(handle, to: 5) }
        #expect(responder.contents(of: handle) == Data("HELLO".utf8))
        #expect(responder.log.filter { AndroidOperation.all.contains($0) } == [
            AndroidOperation.beginEditObject, AndroidOperation.sendPartialObject, AndroidOperation.sendPartialObject,
            AndroidOperation.endEditObject, AndroidOperation.beginEditObject, AndroidOperation.truncateObject,
            AndroidOperation.endEditObject,
        ])
    }

    @Test func endEditIsSentWhenTheBodyFails() async throws {
        let file = try #require(try await device.resolve("/Download/readme.txt").object)
        let handle = file.handle
        await #expect(throws: MTPError.self) {
            try await device.withEditing(handle) { device in
                try device.writePartial(0xBAD, at: 0, data: Data("x".utf8))
            }
        }
        #expect(responder.log.last == AndroidOperation.endEditObject)
    }

    @Test func sendPartialOutsideEditIsRejected() async throws {
        let file = try #require(try await device.resolve("/Download/readme.txt").object)
        await #expect(throws: MTPError.response(.generalError, operation: AndroidOperation.sendPartialObject)) {
            try await device.writePartial(file.handle, at: 0, data: Data("x".utf8))
        }
    }

    @Test func androidOperationsAreGatedOnOtherDevices() async throws {
        let (r, d) = try await Self.make(.genericMTP)
        let file = try #require(try await d.resolve("/Download/readme.txt").object)
        await #expect(throws: MTPError.operationNotSupported(AndroidOperation.beginEditObject)) {
            try await d.beginEdit(file.handle)
        }
        #expect(!r.log.contains(AndroidOperation.beginEditObject))
    }

    // MARK: Cancellation & events

    @Test func cancelledDownloadLeavesSessionUsable() async throws {
        let video = try #require(try await device.resolve("/DCIM/Camera/VID_20261127_0001.mp4").object)
        let chunks = Counter()
        let sink = DataSink()
        await #expect(throws: MTPError.cancelled) {
            try await device.transact(.getObject, [video.handle], receive: sink,
                                      control: TransferControl(isCancelled: { chunks.increment() > 3 }))
        }
        #expect(sink.data.count < Int(video.size))
        // Next transaction works and transaction IDs stay in sync.
        #expect(try await device.downloadData(video.handle).count == Int(video.size))
    }

    @Test func cancelledUploadRemovesPlaceholder() async throws {
        let before = responder.objectCount
        let chunks = Counter()
        await #expect(throws: MTPError.cancelled) {
            try await device.transact(.sendObjectInfo, [storageID, MTPObject.rootHandle],
                                      sending: ObjectInfo(filename: "big.bin", format: .undefined, size: 1_000_000).encodedBytes)
            try await device.transact(.sendObject, send: (DataSource(Data(count: 1_000_000)), 1_000_000),
                                      control: TransferControl(isCancelled: { chunks.increment() > 2 }))
        }
        #expect(responder.objectCount == before + 1)  // raw transact leaves cleanup to the caller…
        let viaAPI = Task {
            try await device.upload(data: Data(count: 1_000_000), name: "big2.bin", storage: storageID)
        }
        viaAPI.cancel()
        _ = await viaAPI.result
        #expect(responder.handle(named: "big2.bin") == nil)  // …while upload() deletes it
    }

    @Test func eventsReachSubscribersAndInvalidateCaches() async throws {
        let root = try await device.children(of: MTPObject.rootHandle, storage: storageID)
        let events = await device.events()

        // Something changes on the phone itself.
        let handle = responder.add("NewFolder", storage: storageID)
        responder.emit(.objectAdded, [handle])

        var iterator = events.makeAsyncIterator()
        let event = await iterator.next()
        #expect(event?.code == .objectAdded)
        #expect(event?.parameters == [handle])

        let after = try await device.children(of: MTPObject.rootHandle, storage: storageID)
        #expect(after.count == root.count + 1)
    }

    @Test func multipleSubscribers() async throws {
        let a = await device.events()
        let b = await device.events()
        responder.emit(.storeAdded, [0x0002_0001])
        var ia = a.makeAsyncIterator()
        var ib = b.makeAsyncIterator()
        #expect(await ia.next()?.code == .storeAdded)
        #expect(await ib.next()?.code == .storeAdded)
    }

    @Test func closeEndsSession() async throws {
        await device.close()
        #expect(!(await device.isSessionOpen))
        #expect(responder.log.last == .closeSession)
    }
}

// MARK: - Helpers

extension MTPDevice {
    func setPrefersObjectPropList(_ value: Bool) { prefersObjectPropListForListing = value }
}

final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(UInt64, UInt64)] = []
    func add(_ done: UInt64, _ total: UInt64) { lock.withLock { entries.append((done, total)) } }
    var last: (UInt64, UInt64)? { lock.withLock { entries.last } }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func increment() -> Int { lock.withLock { value += 1; return value } }
}
