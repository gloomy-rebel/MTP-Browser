import Foundation

/// A resolved path on the device: `/`, `/<storage>`, or `/<storage>/<path to object>`.
public enum MTPLocation: Sendable, Hashable {
    case root
    case storage(MTPStorage)
    case object(MTPStorage, MTPObject)

    public var storage: MTPStorage? {
        switch self {
        case .root: nil
        case .storage(let s), .object(let s, _): s
        }
    }

    public var object: MTPObject? {
        if case .object(_, let o) = self { return o }
        return nil
    }

    /// True for the root, storages and folders.
    public var isContainer: Bool { object?.isFolder ?? true }

    /// Handle to use as a parent when creating objects inside this location.
    public var parentHandle: UInt32 { object?.handle ?? MTPObject.rootHandle }
}

/// Splits and normalizes a device path ("." and ".." are honored).
public func mtpPathComponents(_ path: String) -> [String] {
    var out: [String] = []
    for part in path.split(separator: "/", omittingEmptySubsequences: true) {
        switch part {
        case ".": continue
        case "..": if !out.isEmpty { out.removeLast() }
        default: out.append(String(part))
        }
    }
    return out
}

extension MTPDevice {
    /// Resolves a path such as `/Internal shared storage/DCIM/Camera/IMG_1.jpg`. Storage names
    /// match case-insensitively and may also be given as a hex ID (`0x00010001`). If the
    /// device has a single storage, its name may be omitted.
    public func resolve(_ path: String) throws -> MTPLocation {
        let parts = mtpPathComponents(path)
        guard let first = parts.first else { return .root }
        let storages = try storages()
        var rest = parts.dropFirst()
        let storage: MTPStorage
        if let s = storages.first(where: { $0.name.caseInsensitiveCompare(first) == .orderedSame })
            ?? storages.first(where: { "0x" + String(format: "%08x", $0.id) == first.lowercased() })
        {
            storage = s
        } else if storages.count == 1 {
            storage = storages[0]
            rest = parts[...]
        } else {
            throw MTPError.notFound("/" + first)
        }

        var location = MTPLocation.storage(storage)
        var walked = "/" + storage.name
        for name in rest {
            guard location.isContainer else { throw MTPError.notFound(walked + "/" + name) }
            let children = try children(of: location.parentHandle, storage: storage.id)
            guard let child = children.first(where: { $0.name == name })
                ?? children.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
            else { throw MTPError.notFound(walked + "/" + name) }
            location = .object(storage, child)
            walked += "/" + child.name
        }
        return location
    }

    /// Contents of a container location; storages are presented as folders of the root.
    public func contents(of location: MTPLocation) throws -> [MTPObject] {
        switch location {
        case .root:
            return try storages().map {
                MTPObject(handle: MTPObject.rootHandle, storageID: $0.id, parent: MTPObject.rootHandle,
                          name: $0.name, format: .association, size: 0, modified: nil)
            }
        case .storage(let s):
            return try children(of: MTPObject.rootHandle, storage: s.id)
        case .object(let s, let o):
            guard o.isFolder else { return [o] }
            return try children(of: o.handle, storage: s.id)
        }
    }

    /// Recursively downloads a folder (or a single file) into `directory`.
    /// `progress` reports (file name, completed bytes, total bytes) per file.
    public func downloadTree(_ object: MTPObject, into directory: URL,
                             progress: (@Sendable (String, UInt64, UInt64) -> Void)? = nil) throws {
        try Task.checkCancellation()
        let target = directory.appendingPathComponent(object.name)
        if object.isFolder {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            for child in try children(of: object.handle, storage: object.storageID) {
                try downloadTree(child, into: target, progress: progress)
            }
        } else {
            try download(object.handle, to: target, expectedSize: object.size,
                         progress: Self.perFile(object.name, progress))
            if let modified = object.modified {
                try? FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: target.path)
            }
        }
    }

    /// Recursively uploads a local file or folder into `parent` on `storage`.
    @discardableResult
    public func uploadTree(_ url: URL, to parent: UInt32, storage: UInt32,
                           progress: (@Sendable (String, UInt64, UInt64) -> Void)? = nil) throws -> MTPObject {
        try Task.checkCancellation()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw MTPError.io("no such local file: \(url.path)")
        }
        let name = url.lastPathComponent
        if isDirectory.boolValue {
            let existing = try children(of: parent, storage: storage).first { $0.name == name && $0.isFolder }
            let folder = try existing ?? createFolder(named: name, in: parent, storage: storage)
            let entries = try FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                try uploadTree(entry, to: folder.handle, storage: storage, progress: progress)
            }
            return folder
        }
        return try upload(from: url, to: parent, storage: storage, progress: Self.perFile(name, progress))
    }

    private static func perFile(_ name: String, _ progress: (@Sendable (String, UInt64, UInt64) -> Void)?) -> MTPProgressHandler? {
        guard let progress else { return nil }
        return { done, total in progress(name, done, total) }
    }

    /// Absolute display path of an object (walks up the parent chain).
    public func path(of object: MTPObject) throws -> String {
        let storageName = try storages().first { $0.id == object.storageID }?.name ?? String(format: "0x%08x", object.storageID)
        var names = [object.name]
        var parent = object.parent
        var guardCount = 0
        while parent != MTPObject.rootHandle, parent != 0, guardCount < 256 {
            let p = try self.object(parent)
            names.append(p.name)
            parent = p.parent
            guardCount += 1
        }
        return "/" + ([storageName] + names.reversed()).joined(separator: "/")
    }
}
