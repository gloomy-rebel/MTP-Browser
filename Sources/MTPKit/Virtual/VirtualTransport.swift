import Foundation

/// An `MTPTransport` connected to an in-memory `VirtualResponder`. Data phases are streamed
/// in chunks with the same progress/cancellation behavior as the USB transport.
public final class VirtualTransport: MTPTransport, @unchecked Sendable {
    public let responder: VirtualResponder
    public let events: AsyncStream<Container>
    private let continuation: AsyncStream<Container>.Continuation

    /// Chunk size for simulated data phases.
    public var chunkSize = 64 * 1024
    /// Optional artificial delay per chunk, to make progress visible in demos.
    public var delayPerChunk: TimeInterval = 0

    private let lock = NSLock()
    private var pendingCommand: Container?
    private var pendingData: Data?
    private var pendingResponse: Container?
    private var closed = false

    /// Every container exchanged, for protocol-level assertions in tests.
    public private(set) var trace: [Container] = []

    public var connectionDescription: String { "virtual \(responder.profile.model)" }

    public init(responder: VirtualResponder) {
        self.responder = responder
        (events, continuation) = AsyncStream.makeStream(of: Container.self, bufferingPolicy: .bufferingNewest(256))
        let continuation = continuation
        responder.onEvent = { continuation.yield($0) }
    }

    public func send(command: Container) throws {
        try lock.withLock {
            guard !closed else { throw MTPError.transport("transport is closed") }
            guard command.type == .command else { throw MTPError.protocolViolation("not a command: \(command)") }
            trace.append(command)
            pendingData = nil
            pendingResponse = nil
            if OperationCode(command.code).hasHostToDeviceData {
                pendingCommand = command
            } else {
                let result = responder.process(command, data: nil)
                pendingData = result.data
                pendingResponse = result.response
            }
        }
    }

    public func sendData(code: UInt16, transactionID: UInt32, length: UInt64,
                         from source: any MTPDataSource, control: TransferControl) throws {
        guard let command = lock.withLock({ pendingCommand }) else {
            throw MTPError.protocolViolation("data phase without a pending command")
        }
        guard command.code == code, command.transactionID == transactionID else {
            throw MTPError.protocolViolation("data header does not match command")
        }
        lock.withLock { trace.append(.dataHeader(code: code, transactionID: transactionID, payloadLength: length)) }
        var payload = Data()
        while UInt64(payload.count) < length {
            if control.isCancelled() {
                try cancel(transactionID: transactionID)
                throw MTPError.cancelled
            }
            let chunk = try source.read(maxLength: Int(min(UInt64(chunkSize), length - UInt64(payload.count))))
            if chunk.isEmpty { throw MTPError.io("source ended early") }
            payload.append(chunk)
            control.progress?(UInt64(payload.count), length)
            if delayPerChunk > 0 { Thread.sleep(forTimeInterval: delayPerChunk) }
        }
        if length == 0 { control.progress?(0, 0) }
        lock.withLock {
            let result = responder.process(command, data: payload)
            pendingCommand = nil
            pendingResponse = result.response
        }
    }

    public func receiveData(into sink: any MTPDataSink, control: TransferControl) throws -> DataPhaseResult {
        let (data, response) = lock.withLock { (pendingData, pendingResponse) }
        guard let data else {
            guard let response else { throw MTPError.protocolViolation("nothing to receive") }
            lock.withLock { pendingResponse = nil; trace.append(response) }
            return .response(response)
        }
        let header = Container.dataHeader(code: response?.code ?? 0, transactionID: response?.transactionID ?? 0,
                                          payloadLength: UInt64(data.count))
        lock.withLock { trace.append(header) }
        var offset = 0
        repeat {
            if control.isCancelled() {
                try cancel(transactionID: header.transactionID)
                throw MTPError.cancelled
            }
            let end = min(data.count, offset + chunkSize)
            try data[offset..<end].withUnsafeBytes { try sink.write($0) }
            offset = end
            control.progress?(UInt64(offset), UInt64(data.count))
            if delayPerChunk > 0 { Thread.sleep(forTimeInterval: delayPerChunk) }
        } while offset < data.count
        lock.withLock { pendingData = nil }
        return .data(header: header, byteCount: UInt64(data.count))
    }

    public func receiveResponse() throws -> Container {
        try lock.withLock {
            guard let response = pendingResponse else { throw MTPError.protocolViolation("no response pending") }
            pendingResponse = nil
            trace.append(response)
            return response
        }
    }

    public func cancel(transactionID: UInt32) throws {
        lock.withLock {
            pendingCommand = nil
            pendingData = nil
            pendingResponse = nil
        }
        responder.cancelled()
    }

    public func reset() throws {
        try cancel(transactionID: 0)
        responder.reset()
    }

    public func close() {
        lock.withLock { closed = true }
        continuation.finish()
    }

    /// Simulates unplugging the device.
    public func disconnect() { close() }
}

extension MTPDevice {
    /// A session with an in-memory Android phone (see `VirtualResponder.samplePhone()`).
    public static func virtual(_ responder: VirtualResponder = .samplePhone()) async throws -> MTPDevice {
        let device = MTPDevice(transport: VirtualTransport(responder: responder))
        try await device.openSession()
        return device
    }
}
