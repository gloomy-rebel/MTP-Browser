import Foundation

/// Progress callback: bytes completed and total bytes (total is 0 when unknown).
public typealias MTPProgressHandler = @Sendable (_ completed: UInt64, _ total: UInt64) -> Void

/// Per-transfer hooks passed down to the transport for long data phases.
public struct TransferControl {
    public var progress: MTPProgressHandler?
    /// Polled between chunks; returning true aborts the transfer with a class Cancel request.
    public var isCancelled: () -> Bool
    /// Expected total, used for progress when the container length is the 4 GiB sentinel.
    public var expectedTotal: UInt64

    public init(progress: MTPProgressHandler? = nil, expectedTotal: UInt64 = 0,
                isCancelled: @escaping () -> Bool = { Task.isCancelled }) {
        self.progress = progress
        self.isCancelled = isCancelled
        self.expectedTotal = expectedTotal
    }

    public static var none: TransferControl { TransferControl() }
}

/// Result of reading the device → host data phase.
public enum DataPhaseResult: Sendable {
    /// The data phase completed; `header` is the data container header and `byteCount` the
    /// number of payload bytes delivered to the sink.
    case data(header: Container, byteCount: UInt64)
    /// The responder skipped the data phase and answered with a response container right
    /// away (usually an error).
    case response(Container)
}

/// A transport moves PTP/MTP containers between initiator and responder. Implementations:
/// `USBTransport` (IOUSBHost) and `VirtualTransport` (in-memory responder).
///
/// All methods are blocking and are only ever called from one transaction at a time
/// (`MTPDevice` serializes them on its own executor).
public protocol MTPTransport: AnyObject, Sendable {
    /// Sends a command container.
    func send(command: Container) throws

    /// Streams a host → device data phase: a data container header announcing `length` payload
    /// bytes followed by exactly `length` bytes read from `source`.
    func sendData(code: UInt16, transactionID: UInt32, length: UInt64,
                  from source: any MTPDataSource, control: TransferControl) throws

    /// Streams a device → host data phase into `sink`.
    func receiveData(into sink: any MTPDataSink, control: TransferControl) throws -> DataPhaseResult

    /// Reads the response container.
    func receiveResponse() throws -> Container

    /// Aborts the transaction in progress (USB: Still Image class "Cancel Request").
    func cancel(transactionID: UInt32) throws

    /// Resets the responder (USB: "Device Reset Request"), which closes the session.
    func reset() throws

    /// Asynchronous events from the responder (USB: interrupt endpoint).
    var events: AsyncStream<Container> { get }

    /// Human-readable description of the connection.
    var connectionDescription: String { get }

    func close()
}

// MARK: - Data sources and sinks

/// Produces the payload of a host → device data phase.
public protocol MTPDataSource: AnyObject {
    /// Returns up to `maxLength` bytes; an empty result means end of data.
    func read(maxLength: Int) throws -> Data
}

/// Consumes the payload of a device → host data phase.
public protocol MTPDataSink: AnyObject {
    func write(_ bytes: UnsafeRawBufferPointer) throws
}

/// In-memory source.
public final class DataSource: MTPDataSource {
    private let data: Data
    private var offset: Int

    public init(_ data: Data) {
        self.data = data
        self.offset = data.startIndex
    }

    public func read(maxLength: Int) throws -> Data {
        let end = min(data.endIndex, offset + maxLength)
        defer { offset = end }
        return data.subdata(in: offset..<end)
    }
}

/// In-memory sink. Thread-safe, so it can be inspected after (or during) a transfer.
public final class DataSink: MTPDataSink, @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    public init() {}
    public var data: Data { lock.withLock { buffer } }
    public func write(_ bytes: UnsafeRawBufferPointer) throws { lock.withLock { buffer.append(contentsOf: bytes) } }
}

/// Streams a local file into a data phase.
public final class FileSource: MTPDataSource {
    private let handle: FileHandle

    public init(url: URL, offset: UInt64 = 0) throws {
        do {
            handle = try FileHandle(forReadingFrom: url)
            if offset > 0 { try handle.seek(toOffset: offset) }
        } catch {
            throw MTPError.io("cannot read \(url.path): \(error.localizedDescription)")
        }
    }

    deinit { try? handle.close() }

    public func read(maxLength: Int) throws -> Data {
        do { return try handle.read(upToCount: maxLength) ?? Data() } catch {
            throw MTPError.io("read failed: \(error.localizedDescription)")
        }
    }
}

/// Streams a data phase into a local file (created/truncated).
public final class FileSink: MTPDataSink {
    private let handle: FileHandle
    public let url: URL

    public init(url: URL) throws {
        self.url = url
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw MTPError.io("cannot create \(url.path)")
        }
        do { handle = try FileHandle(forWritingTo: url) } catch {
            throw MTPError.io("cannot open \(url.path): \(error.localizedDescription)")
        }
    }

    deinit { try? handle.close() }

    public func write(_ bytes: UnsafeRawBufferPointer) throws {
        do { try handle.write(contentsOf: bytes) } catch {
            throw MTPError.io("write to \(url.path) failed: \(error.localizedDescription)")
        }
    }

    public func close() throws { try handle.close() }
}
