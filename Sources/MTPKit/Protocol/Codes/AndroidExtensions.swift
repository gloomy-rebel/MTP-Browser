/// Android's MTP vendor extensions, implemented by `frameworks/av/media/mtp/MtpServer.cpp`
/// and advertised in `DeviceInfo.vendorExtensionDesc` as `android.com: 1.0`.
///
/// | Code   | Operation          | Params                                   | Data       | Response params |
/// |--------|--------------------|------------------------------------------|------------|-----------------|
/// | 0x95C1 | GetPartialObject64 | handle, offset lo, offset hi, max bytes  | R → I      | bytes sent      |
/// | 0x95C2 | SendPartialObject  | handle, offset lo, offset hi, length     | I → R      | –               |
/// | 0x95C3 | TruncateObject     | handle, length lo, length hi             | –          | –               |
/// | 0x95C4 | BeginEditObject    | handle                                   | –          | –               |
/// | 0x95C5 | EndEditObject      | handle                                   | –          | –               |
///
/// `SendPartialObject` and `TruncateObject` are only legal between `BeginEditObject` and
/// `EndEditObject` on the same handle. Android commits the edit (and re-scans media) on
/// `EndEditObject`.
public enum AndroidOperation {
    public static let getPartialObject64: OperationCode = 0x95C1
    public static let sendPartialObject: OperationCode = 0x95C2
    public static let truncateObject: OperationCode = 0x95C3
    public static let beginEditObject: OperationCode = 0x95C4
    public static let endEditObject: OperationCode = 0x95C5

    public static let all: [OperationCode] = [
        getPartialObject64, sendPartialObject, truncateObject, beginEditObject, endEditObject,
    ]

    /// Substring of `DeviceInfo.vendorExtensionDesc` that identifies Android's MTP stack.
    public static let vendorExtensionMarker = "android.com"
}

extension OperationCode {
    /// Namespace for Android vendor operations: `OperationCode.android.getPartialObject64`.
    public static var android: AndroidOperation.Type { AndroidOperation.self }
}
