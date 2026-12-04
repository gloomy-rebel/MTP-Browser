import Foundation
import IOKit
import IOUSBHost

/// PTP/MTP over USB bulk-only transport (USB Still Image Capture Device Definition), built
/// on IOUSBHost.framework.
///
/// * Commands, data and responses travel over the bulk OUT / bulk IN pipes.
/// * Events arrive on the interrupt IN pipe.
/// * Cancel / Get Device Status / Device Reset are class requests on the control pipe.
public final class USBTransport: MTPTransport, @unchecked Sendable {
    public let device: MTPDeviceDescriptor

    /// Size of individual bulk transfers. A multiple of every USB max packet size.
    public static let chunkSize = 1 << 20

    /// Timeout for command/response containers.
    public var commandTimeout: TimeInterval = 10
    /// Timeout for each chunk of a data phase and for responses to slow operations
    /// (Android can take a while to enumerate large folders or delete trees).
    public var dataTimeout: TimeInterval = 60

    public let events: AsyncStream<Container>
    private let eventContinuation: AsyncStream<Container>.Continuation

    private let interface: IOUSBHostInterface
    private let bulkIn: IOUSBHostPipe
    private let bulkOut: IOUSBHostPipe
    private let interruptIn: IOUSBHostPipe?
    private let maxPacketIn: Int
    private let maxPacketOut: Int
    private let maxPacketInterrupt: Int
    private let interfaceNumber: UInt16
    private let state: State

    /// Shared, lock-protected flags (also touched from IOUSBHost's callback queue).
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var _closed = false
        private var _terminated = false
        var closed: Bool { lock.withLock { _closed } }
        var terminated: Bool { lock.withLock { _terminated } }
        func close() -> Bool { lock.withLock { defer { _closed = true }; return !_closed } }
        func terminate() { lock.withLock { _terminated = true } }
    }

    public var connectionDescription: String { "USB \(device)" }

    /// Opens the MTP interface of `device`. If another client owns it, asks IOKit to seize it;
    /// if that fails too, throws `MTPError.deviceBusy`.
    public init(device: MTPDeviceDescriptor) throws {
        self.device = device
        guard let service = Registry.service(withEntryID: device.id) else {
            throw MTPError.deviceNotFound(device.displayName)
        }
        defer { IOObjectRelease(service) }

        let state = State()
        self.state = state
        let (stream, continuation) = AsyncStream<Container>.makeStream(bufferingPolicy: .bufferingNewest(256))
        self.events = stream
        self.eventContinuation = continuation

        let callbackQueue = DispatchQueue(label: "rebel.gloomy.MTPKit.USBTransport.callbacks")
        let interestHandler: IOUSBHostInterestHandler = { _, messageType, _ in
            if messageType == kIOMessageServiceIsTerminatedValue {
                state.terminate()
                continuation.finish()
            }
        }

        func open(_ options: IOUSBHostObjectInitOptions) throws -> IOUSBHostInterface {
            try IOUSBHostInterface(
                __ioService: service, options: options, queue: callbackQueue,
                interestHandler: interestHandler)
        }

        do {
            interface = try open([])
        } catch where IOReturnCode.of(error) == IOReturnCode.exclusiveAccess {
            do {
                interface = try open([.deviceSeize])
            } catch {
                throw MTPError.deviceBusy(Self.busyMessage(device))
            }
        } catch {
            throw MTPError.transport("cannot open USB interface: \(error.localizedDescription)", status: IOReturnCode.of(error))
        }

        interfaceNumber = UInt16(interface.interfaceDescriptor.pointee.bInterfaceNumber)

        // Walk the endpoint descriptors of this interface.
        var bulkInAddress: UInt8?
        var bulkOutAddress: UInt8?
        var interruptAddress: UInt8?
        let config = interface.configurationDescriptor
        let ifDesc = interface.interfaceDescriptor
        var cursor: UnsafePointer<IOUSBDescriptorHeader>? = nil
        while let ep = IOUSBGetNextEndpointDescriptor(config, ifDesc, cursor) {
            let address = ep.pointee.bEndpointAddress
            let isIn = address & 0x80 != 0
            switch ep.pointee.bmAttributes & 0x03 {
            case 2 where isIn: bulkInAddress = bulkInAddress ?? address
            case 2: bulkOutAddress = bulkOutAddress ?? address
            case 3 where isIn: interruptAddress = interruptAddress ?? address
            default: break
            }
            cursor = UnsafeRawPointer(ep).assumingMemoryBound(to: IOUSBDescriptorHeader.self)
        }
        guard let bulkInAddress, let bulkOutAddress else {
            interface.destroy()
            throw MTPError.transport("interface \(interfaceNumber) has no bulk IN/OUT endpoints")
        }

        do {
            bulkIn = try interface.copyPipe(withAddress: Int(bulkInAddress))
            bulkOut = try interface.copyPipe(withAddress: Int(bulkOutAddress))
            let iface = interface
            interruptIn = try interruptAddress.map { try iface.copyPipe(withAddress: Int($0)) }
        } catch {
            interface.destroy()
            throw MTPError.transport("cannot open pipes: \(error.localizedDescription)", status: IOReturnCode.of(error))
        }
        func mps(_ pipe: IOUSBHostPipe?) -> Int {
            guard let pipe else { return 64 }
            let v = Int(pipe.descriptors.pointee.descriptor.wMaxPacketSize & 0x07FF)
            return v > 0 ? v : 512
        }
        maxPacketIn = mps(bulkIn)
        maxPacketOut = mps(bulkOut)
        maxPacketInterrupt = mps(interruptIn)

        armInterruptPipe()
    }

    deinit { close() }

    static func busyMessage(_ device: MTPDeviceDescriptor) -> String {
        """
        \(device.displayName) is in use by another process. On macOS this is usually \
        ptpcamerad (Image Capture / Photos), which grabs PTP and MTP devices as soon as they \
        connect. Quit Image Capture, Photos and Android File Transfer, or run \
        `killall ptpcamerad`, then try again.
        """
    }

    // MARK: MTPTransport

    public func send(command: Container) throws {
        try writeBulk(command.encoded(), timeout: commandTimeout)
    }

    public func sendData(code: UInt16, transactionID: UInt32, length: UInt64,
                         from source: any MTPDataSource, control: TransferControl) throws {
        let header = Container.dataHeader(code: code, transactionID: transactionID, payloadLength: length)
        let total = UInt64(Container.headerSize) + length

        // First transfer: header plus the remainder of the first packet. This mirrors what
        // libgphoto2 does and what Android's MtpServer expects ("initial data").
        var first = header.encoded()
        let firstPayload = Int(min(UInt64(maxPacketOut - Container.headerSize), length))
        first.append(try Self.read(source, exactly: firstPayload))
        try writeBulk(first, timeout: dataTimeout)
        var sent = UInt64(firstPayload)
        control.progress?(sent, length)

        while sent < length {
            if control.isCancelled() {
                try? cancel(transactionID: transactionID)
                throw MTPError.cancelled
            }
            let n = Int(min(UInt64(Self.chunkSize), length - sent))
            let chunk = try Self.read(source, exactly: n)
            try writeBulk(chunk, timeout: dataTimeout)
            sent += UInt64(n)
            control.progress?(sent, length)
        }
        // A transfer that ends on a packet boundary must be terminated by a zero-length packet.
        if total % UInt64(maxPacketOut) == 0 {
            try writeBulk(Data(), timeout: commandTimeout)
        }
    }

    public func receiveData(into sink: any MTPDataSink, control: TransferControl) throws -> DataPhaseResult {
        var first = try readBulk(capacity: Self.chunkSize, timeout: dataTimeout)
        // Skip a stale zero-length packet left over from a previous phase.
        var attempts = 0
        while first.isEmpty, attempts < 2 {
            first = try readBulk(capacity: Self.chunkSize, timeout: dataTimeout)
            attempts += 1
        }
        let header = try Container(decoding: first.prefix(Container.headerSize))
        switch header.type {
        case .response: return .response(try Container(decoding: first))
        case .data: break
        default: throw MTPError.protocolViolation("expected data container, got \(header)")
        }

        let declared = header.payloadLength
        let total = declared ?? control.expectedTotal
        var received: UInt64 = 0
        var transferEnded = first.count < Self.chunkSize

        func deliver(_ bytes: Data, from offset: Int) throws {
            var slice = bytes[(bytes.startIndex + offset)...]
            if let declared, received + UInt64(slice.count) > declared {
                slice = slice.prefix(Int(declared - received))
            }
            try slice.withUnsafeBytes { try sink.write($0) }
            received += UInt64(slice.count)
            control.progress?(received, total)
        }
        try deliver(first, from: Container.headerSize)

        while true {
            if let declared {
                if received >= declared { break }
                if transferEnded {
                    throw MTPError.protocolViolation("data phase ended after \(received) of \(declared) bytes")
                }
            } else if transferEnded {
                break
            }
            if control.isCancelled() {
                try? cancel(transactionID: header.transactionID)
                throw MTPError.cancelled
            }
            // Never ask for more than what's left (rounded up to a packet) so we can't swallow
            // the response container of a device that omits the trailing ZLP.
            var capacity = Self.chunkSize
            if let declared {
                let left = Int(min(UInt64(Self.chunkSize), declared - received))
                capacity = (left + maxPacketIn - 1) / maxPacketIn * maxPacketIn
            }
            let next = try readBulk(capacity: capacity, timeout: dataTimeout)
            transferEnded = next.count < capacity
            try deliver(next, from: 0)
        }
        return .data(header: header, byteCount: received)
    }

    public func receiveResponse() throws -> Container {
        // Responses fit in one packet; zero-length packets that terminated a data phase are skipped.
        for _ in 0..<3 {
            let bytes = try readBulk(capacity: max(512, maxPacketIn), timeout: dataTimeout)
            if bytes.isEmpty { continue }
            let c = try Container(decoding: bytes)
            guard c.type == .response else {
                throw MTPError.protocolViolation("expected response, got \(c)")
            }
            return c
        }
        throw MTPError.protocolViolation("no response container")
    }

    public func cancel(transactionID: UInt32) throws {
        var payload = ByteWriter()
        payload.write(EventCode.cancelTransaction.rawValue)
        payload.write(transactionID)
        try controlRequest(type: 0x21, request: 0x64, data: payload.data)
        try? bulkIn.__abort(with: .synchronous)
        try? bulkOut.__abort(with: .synchronous)
        try waitUntilReady()
    }

    public func reset() throws {
        try controlRequest(type: 0x21, request: 0x66, data: nil as NSMutableData?)
        try waitUntilReady()
    }

    public func close() {
        guard state.close() else { return }
        try? interruptIn?.__abort(with: .synchronous)
        try? bulkIn.__abort(with: .synchronous)
        try? bulkOut.__abort(with: .synchronous)
        interface.destroy()
        eventContinuation.finish()
    }

    // MARK: Still Image class requests

    /// Get Device Status (0x67): response code plus endpoints that are halted.
    public func deviceStatus() throws -> (code: ResponseCode, stalledEndpoints: [UInt8]) {
        let data = NSMutableData(length: 32)!
        let n = try controlRequest(type: 0xA1, request: 0x67, data: data)
        var r = ByteReader([UInt8](data.prefix(n)))
        let length = Int(try r.read(UInt16.self))
        let code = ResponseCode(try r.read(UInt16.self))
        var endpoints: [UInt8] = []
        while r.remaining >= 4, endpoints.count * 4 + 4 < length {
            endpoints.append(UInt8(truncatingIfNeeded: try r.read(UInt32.self)))
        }
        return (code, endpoints)
    }

    /// Polls Get Device Status until the device reports OK, clearing stalled pipes.
    private func waitUntilReady() throws {
        for _ in 0..<50 {
            guard let status = try? deviceStatus() else {
                Thread.sleep(forTimeInterval: 0.05)
                continue
            }
            if !status.stalledEndpoints.isEmpty || status.code == .transactionCancelled {
                try? bulkIn.clearStall()
                try? bulkOut.clearStall()
            }
            if status.code == .ok { return }
            Thread.sleep(forTimeInterval: 0.05)
        }
        try? bulkIn.clearStall()
        try? bulkOut.clearStall()
    }

    @discardableResult
    private func controlRequest(type: UInt8, request: UInt8, data: Data?) throws -> Int {
        try controlRequest(type: type, request: request, data: data.map { NSMutableData(data: $0) })
    }

    @discardableResult
    private func controlRequest(type: UInt8, request: UInt8, data: NSMutableData?) throws -> Int {
        try ensureOpen()
        let setup = IOUSBDeviceRequest(
            bmRequestType: type, bRequest: request, wValue: 0, wIndex: interfaceNumber,
            wLength: UInt16(data?.length ?? 0))
        var transferred = 0
        do {
            try interface.__send(setup, data: data, bytesTransferred: &transferred, completionTimeout: commandTimeout)
        } catch {
            throw mapError(error, "control request 0x\(String(request, radix: 16))")
        }
        return transferred
    }

    // MARK: Bulk I/O

    private func writeBulk(_ data: Data, timeout: TimeInterval) throws {
        try ensureOpen()
        let buffer: NSMutableData? = data.isEmpty ? nil : NSMutableData(data: data)
        var transferred = 0
        do {
            try bulkOut.__sendIORequest(with: buffer, bytesTransferred: &transferred, completionTimeout: timeout)
        } catch {
            if IOReturnCode.of(error) == IOReturnCode.usbPipeStalled { try? bulkOut.clearStall() }
            throw mapError(error, "bulk OUT")
        }
        guard transferred == data.count else {
            throw MTPError.transport("short write: \(transferred) of \(data.count) bytes")
        }
    }

    private func readBulk(capacity: Int, timeout: TimeInterval) throws -> Data {
        try ensureOpen()
        let buffer = NSMutableData(length: capacity)!
        var transferred = 0
        do {
            try bulkIn.__sendIORequest(with: buffer, bytesTransferred: &transferred, completionTimeout: timeout)
        } catch {
            if IOReturnCode.of(error) == IOReturnCode.usbPipeStalled { try? bulkIn.clearStall() }
            throw mapError(error, "bulk IN")
        }
        return Data(bytes: buffer.bytes, count: transferred)
    }

    private func ensureOpen() throws {
        if state.terminated { throw MTPError.disconnected }
        if state.closed { throw MTPError.transport("transport is closed") }
    }

    private func mapError(_ error: Error, _ what: String) -> MTPError {
        let status = IOReturnCode.of(error)
        if state.terminated { return .disconnected }
        switch status {
        case IOReturnCode.timeout, IOReturnCode.usbTransactionTimeout:
            return .timeout(what)
        case IOReturnCode.noDevice, IOReturnCode.notResponding, IOReturnCode.offline:
            return .disconnected
        case IOReturnCode.aborted:
            return .cancelled
        default:
            return .transport("\(what) failed: \(error.localizedDescription)", status: status)
        }
    }

    private static func read(_ source: any MTPDataSource, exactly n: Int) throws -> Data {
        var out = Data()
        out.reserveCapacity(n)
        while out.count < n {
            let chunk = try source.read(maxLength: n - out.count)
            if chunk.isEmpty { throw MTPError.io("source ended \(n - out.count) bytes early") }
            out.append(chunk)
        }
        return out
    }

    // MARK: Events

    /// Wraps a non-Sendable buffer for the Sendable completion handler. The buffer is only
    /// touched by IOUSBHost until completion, then by the handler.
    private struct EventBuffer: @unchecked Sendable { let data: NSMutableData }

    private func armInterruptPipe() {
        guard let pipe = interruptIn, !state.closed, !state.terminated else { return }
        let size = max(64, (Container.headerSize + 12 + maxPacketInterrupt - 1) / maxPacketInterrupt * maxPacketInterrupt)
        let buffer = EventBuffer(data: NSMutableData(length: size)!)
        do {
            try pipe.enqueueIORequest(with: buffer.data, completionTimeout: 0) { [weak self] status, count in
                guard let self else { return }
                if status == IOReturnCode.success, count >= Container.headerSize,
                    let event = try? Container(decoding: [UInt8](buffer.data.prefix(count))),
                    event.type == .event
                {
                    self.eventContinuation.yield(event)
                }
                if status == IOReturnCode.aborted || self.state.closed || self.state.terminated {
                    return
                }
                if status == IOReturnCode.usbPipeStalled { try? self.interruptIn?.clearStall() }
                if status != IOReturnCode.success {
                    // Back off briefly so a persistent error can't spin.
                    Thread.sleep(forTimeInterval: 0.1)
                }
                self.armInterruptPipe()
            }
        } catch {
            // Events are optional; a device without a working interrupt pipe still works.
        }
    }
}
