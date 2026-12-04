import Foundation

public enum MTPError: Error, Sendable, Equatable, LocalizedError {
    /// A dataset or container could not be decoded.
    case malformed(String)
    /// The device completed the transaction with a non-OK response.
    case response(ResponseCode, operation: OperationCode)
    /// The device doesn't advertise the operation in DeviceInfo.
    case operationNotSupported(OperationCode)
    /// USB / transport failure. `status` is the IOReturn when available.
    case transport(String, status: Int32? = nil)
    /// Another process (typically macOS's `ptpcamerad`) owns the USB interface.
    case deviceBusy(String)
    case deviceNotFound(String)
    case disconnected
    case timeout(String)
    case cancelled
    case sessionNotOpen
    /// The responder violated the protocol (unexpected container type, tid mismatch, …).
    case protocolViolation(String)
    /// Path resolution failed.
    case notFound(String)
    case invalidArgument(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case .malformed(let s): "Malformed MTP data: \(s)"
        case .response(let code, let op): "\(op.name ?? op.hex) failed: \(code.name ?? code.hex)"
        case .operationNotSupported(let op): "The device does not support \(op)"
        case .transport(let s, let status):
            if let status { "USB error: \(s) (IOReturn 0x\(String(UInt32(bitPattern: status), radix: 16)))" } else { "USB error: \(s)" }
        case .deviceBusy(let s): s
        case .deviceNotFound(let s): "Device not found: \(s)"
        case .disconnected: "The device was disconnected"
        case .timeout(let s): "Timed out: \(s)"
        case .cancelled: "The operation was cancelled"
        case .sessionNotOpen: "No MTP session is open"
        case .protocolViolation(let s): "MTP protocol error: \(s)"
        case .notFound(let s): "No such file or folder: \(s)"
        case .invalidArgument(let s): s
        case .io(let s): s
        }
    }

    /// Response code if this error is a device response.
    public var responseCode: ResponseCode? {
        if case .response(let code, _) = self { return code }
        return nil
    }
}
