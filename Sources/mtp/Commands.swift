import Foundation
import MTPKit

let usage = """
    mtp — Media Transfer Protocol client for macOS (pure Swift, IOUSBHost)

    USAGE: mtp [--device <index|serial>] [--virtual] <command> [arguments]

    Device
      devices                         List connected MTP/PTP devices
      info                            Device info, supported operations and extensions
      storages                        List storages with capacity

    Files (paths look like /<storage>/<folder>/<file>; the storage may be omitted
    when the device has only one)
      ls [-l] [-R] [path]             List a folder
      get <remote> [local]            Download a file or folder (recursive)
      put <local> [remote-folder]     Upload a file or folder (recursive)
      mkdir <remote>                  Create a folder (and missing parents)
      rm <remote>                     Delete a file or folder
      mv <remote> <remote-folder>     Move into another folder/storage
      cp <remote> <remote-folder>     Copy on the device
      rename <remote> <new-name>      Rename
      cat <remote> [--offset N] [--length N]
                                      Print (part of) a file; ranges use GetPartialObject(64)
      props <remote>                  Show all object properties

    Android extensions (0x95C1–0x95C5)
      android-write <remote> <local> [--offset N]
                                      Patch a file in place: BeginEditObject, SendPartialObject,
                                      EndEditObject (default offset: append)
      android-truncate <remote> <size>
                                      Resize a file: BeginEditObject, TruncateObject, EndEditObject

    Other
      watch                           Print device events until interrupted
      help                            Show this help

    OPTIONS
      --device <index|serial>         Pick a device from `mtp devices`
      --virtual                       Use an in-memory Android phone instead of USB
      --probe-msos                    Also detect devices via Microsoft OS descriptors
      -v, --verbose                   Print protocol details

    If the device is reported busy, macOS's ptpcamerad has claimed it: quit Image Capture
    and Photos, or run `killall ptpcamerad`. Unlock the phone and choose "File transfer".
    """

struct CLI {
    let args: Arguments
    let command: String
    let progress = ProgressBar()

    init(_ argv: [String]) throws {
        args = try Arguments(argv)
        command = args.positionals.first ?? "help"
    }

    /// Positional `i` after the command name.
    func arg(_ i: Int, _ what: String) throws -> String { try args.positional(i + 1, what) }
    func optionalArg(_ i: Int) -> String? { i + 1 < args.positionals.count ? args.positionals[i + 1] : nil }

    func run() async throws {
        switch command {
        case "help", "-h", "--help":
            print(usage)
        case "devices":
            listDevices()
        default:
            let device = try await connect()
            do {
                try await run(command, on: device)
            } catch {
                progress.finish()
                await device.close()
                throw error
            }
            progress.finish()
            await device.close()
        }
    }

    // MARK: Connection

    func connect() async throws -> MTPDevice {
        if args.flag("virtual") {
            return try await MTPDevice.virtual()
        }
        let devices = USBDeviceLocator.devices(probeMicrosoftOSDescriptors: args.flag("probe-msos"))
        guard !devices.isEmpty else {
            throw CLIError.failed("""
                No MTP device found. Connect the phone, unlock it and choose "File transfer" \
                in the USB notification. (Use --virtual to try a simulated phone.)
                """)
        }
        let chosen: MTPDeviceDescriptor
        if let selector = args.option("device") {
            if let index = Int(selector), devices.indices.contains(index) {
                chosen = devices[index]
            } else if let match = devices.first(where: { $0.serialNumber?.localizedCaseInsensitiveContains(selector) == true }) {
                chosen = match
            } else {
                throw CLIError.failed("no device matches \"\(selector)\" — see `mtp devices`")
            }
        } else {
            chosen = devices[0]
            if devices.count > 1 { printError("Using device 0 of \(devices.count) (pick one with --device).") }
        }
        if args.flag("v", "verbose") { printError("Connecting to \(chosen)") }
        return try await MTPDevice.connect(chosen)
    }

    func listDevices() {
        let devices = USBDeviceLocator.devices(probeMicrosoftOSDescriptors: args.flag("probe-msos"))
        if devices.isEmpty {
            print("No MTP/PTP devices connected.")
            return
        }
        for (i, d) in devices.enumerated() {
            print("[\(i)] \(d.displayName)")
            print("    vendor:product  \(String(format: "%04x:%04x", d.vendorID, d.productID))")
            print("    serial          \(d.serialNumber ?? "-")")
            print("    location        \(String(format: "0x%08x", d.locationID)), interface \(d.interfaceNumber)"
                  + " (class \(String(format: "0x%02x/0x%02x/0x%02x", d.interfaceClass, d.interfaceSubClass, d.interfaceProtocol)))")
            print("    detected by     \(d.detection.rawValue)")
        }
    }

    // MARK: Commands

    func run(_ command: String, on device: MTPDevice) async throws {
        switch command {
        case "info": try await info(device)
        case "storages": try await storages(device)
        case "ls", "list", "tree": try await ls(device, recursive: command == "tree" || args.flag("R"))
        case "get": try await get(device)
        case "put": try await put(device)
        case "mkdir": try await mkdir(device)
        case "rm", "delete": try await rm(device)
        case "mv", "move": try await mvcp(device, copy: false)
        case "cp", "copy": try await mvcp(device, copy: true)
        case "rename": try await rename(device)
        case "cat": try await cat(device)
        case "props": try await props(device)
        case "android-write": try await androidWrite(device)
        case "android-truncate": try await androidTruncate(device)
        case "watch": try await watch(device)
        default: throw CLIError.usage("unknown command \"\(command)\"")
        }
    }

    func info(_ device: MTPDevice) async throws {
        let info = await device.deviceInfo
        print("Manufacturer     \(info.manufacturer)")
        print("Model            \(info.model)")
        print("Version          \(info.deviceVersion)")
        print("Serial           \(info.serialNumber)")
        print("Standard         PTP \(Double(info.standardVersion) / 100)")
        print("Vendor ext.      id \(info.vendorExtensionID) v\(Double(info.vendorExtensionVersion) / 100): \(info.vendorExtensionDesc)")
        print("Android          \(info.isAndroid ? "yes" : "no")")
        print("Transport        \(device.transport.connectionDescription)")
        if let battery = try? await device.devicePropertyValue(.batteryLevel) { print("Battery          \(battery)%") }
        if let name = try? await device.devicePropertyValue(.deviceFriendlyName).stringValue { print("Friendly name    \(name)") }

        print("\nOperations (\(info.operationsSupported.count)):")
        for op in info.operationsSupported.sorted(by: { $0.rawValue < $1.rawValue }) {
            let android = AndroidOperation.all.contains(op) ? "  [Android extension]" : ""
            print("  \(op)\(android)")
        }
        print("\nEvents:")
        for e in info.eventsSupported { print("  \(e)") }
        print("\nDevice properties:")
        for p in info.devicePropertiesSupported { print("  \(p)") }
        print("\nPlayback formats:")
        print("  " + info.playbackFormats.map { $0.name ?? $0.hex }.joined(separator: ", "))
    }

    func storages(_ device: MTPDevice) async throws {
        for s in try await device.storages() {
            let i = s.info
            print(String(format: "0x%08X  %@", s.id, s.name))
            print("    \(i.type?.description ?? "?"), \(i.access?.description ?? "?"), "
                  + "\(formatBytes(i.freeSpaceInBytes)) free of \(formatBytes(i.maxCapacity))")
        }
    }

    func ls(_ device: MTPDevice, recursive: Bool) async throws {
        let path = optionalArg(0) ?? "/"
        let location = try await device.resolve(path)
        let long = args.flag("l") || recursive
        if case .root = location {
            for s in try await device.storages() {
                print(long ? "\(s.name)/  (\(formatBytes(s.info.freeSpaceInBytes)) free of \(formatBytes(s.info.maxCapacity)))" : s.name + "/")
            }
            if !recursive { return }
            for s in try await device.storages() {
                try await listTree(device, .storage(s), prefix: "/" + s.name, recursive: true, long: long)
            }
            return
        }
        guard location.isContainer else {
            printEntry(location.object!, long: long)
            return
        }
        try await listTree(device, location, prefix: nil, recursive: recursive, long: long)
    }

    func listTree(_ device: MTPDevice, _ location: MTPLocation, prefix: String?, recursive: Bool, long: Bool) async throws {
        let items = try await device.contents(of: location)
        if recursive, let prefix { print("\n\(prefix):") }
        for item in items { printEntry(item, long: long) }
        guard recursive, let storage = location.storage else { return }
        for item in items where item.isFolder {
            try await listTree(device, .object(storage, item), prefix: (prefix ?? "") + "/" + item.name,
                               recursive: true, long: long)
        }
    }

    func printEntry(_ o: MTPObject, long: Bool) {
        let name = o.isFolder ? o.name + "/" : o.name
        guard long else { print(name); return }
        let size = o.isFolder ? "-" : formatBytes(o.size)
        let kind = (o.isFolder ? "Folder" : o.format.name ?? o.format.hex).padding(toLength: 12, withPad: " ", startingAt: 0)
        print("\(kind) \(size.leftPad(10))  \(formatDate(o.modified))  \(name)")
    }

    func get(_ device: MTPDevice) async throws {
        let location = try await device.resolve(try arg(0, "remote path"))
        guard let object = location.object else { throw CLIError.failed("can only download files and folders") }
        var local = URL(fileURLWithPath: optionalArg(1) ?? FileManager.default.currentDirectoryPath)
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: local.path, isDirectory: &isDir)
        let bar = progress
        if object.isFolder {
            if exists, !isDir.boolValue { throw CLIError.failed("\(local.path) is not a folder") }
            try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
            try await device.downloadTree(object, into: local) { bar.update($0, $1, $2) }
            bar.finish()
            print("Downloaded \(object.name)/ to \(local.path)")
        } else {
            if exists, isDir.boolValue { local.appendPathComponent(object.name) }
            let name = object.name
            try await device.download(object.handle, to: local, expectedSize: object.size) { bar.update(name, $0, $1) }
            bar.finish()
            if let modified = object.modified {
                try? FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: local.path)
            }
            print("Downloaded \(formatBytes(object.size)) to \(local.path)")
        }
    }

    /// Resolves a remote folder; "/" maps to the only storage when there's one.
    func remoteFolder(_ device: MTPDevice, _ path: String) async throws -> (storage: MTPStorage, parent: UInt32) {
        var location = try await device.resolve(path)
        if case .root = location {
            let storages = try await device.storages()
            guard storages.count == 1 else { throw CLIError.failed("choose a storage, e.g. /\(storages.first?.name ?? "")") }
            location = .storage(storages[0])
        }
        guard location.isContainer, let storage = location.storage else {
            throw CLIError.failed("\(path) is not a folder")
        }
        return (storage, location.parentHandle)
    }

    func put(_ device: MTPDevice) async throws {
        let local = URL(fileURLWithPath: try arg(0, "local path"))
        let target = try await remoteFolder(device, optionalArg(1) ?? "/")
        let bar = progress
        let object = try await device.uploadTree(local, to: target.parent, storage: target.storage.id) { bar.update($0, $1, $2) }
        bar.finish()
        print("Uploaded \(object.name)\(object.isFolder ? "/" : "") (handle 0x\(String(object.handle, radix: 16)))")
    }

    func mkdir(_ device: MTPDevice) async throws {
        var parts = mtpPathComponents(try arg(0, "remote path"))
        guard !parts.isEmpty else { throw CLIError.usage("missing folder name") }
        // Find the deepest existing ancestor, then create the rest.
        var missing: [String] = []
        var location: MTPLocation?
        while !parts.isEmpty {
            if let l = try? await device.resolve("/" + parts.joined(separator: "/")) {
                location = l
                break
            }
            missing.insert(parts.removeLast(), at: 0)
        }
        guard !missing.isEmpty else { throw CLIError.failed("already exists") }
        var current = try await remoteFolder(device, location == nil ? "/" : "/" + parts.joined(separator: "/"))
        if location == nil, (try await device.storages()).count == 1,
            missing.first?.caseInsensitiveCompare(current.storage.name) == .orderedSame
        {
            missing.removeFirst()
        }
        for name in missing {
            let folder = try await device.createFolder(named: name, in: current.parent, storage: current.storage.id)
            current.parent = folder.handle
            print("Created \(name)/")
        }
    }

    func rm(_ device: MTPDevice) async throws {
        let path = try arg(0, "remote path")
        guard let object = try await device.resolve(path).object else { throw CLIError.failed("refusing to delete a storage") }
        try await device.delete(object.handle)
        print("Deleted \(object.name)\(object.isFolder ? "/" : "")")
    }

    func mvcp(_ device: MTPDevice, copy: Bool) async throws {
        guard let object = try await device.resolve(try arg(0, "source")).object else {
            throw CLIError.failed("source must be a file or folder")
        }
        let target = try await remoteFolder(device, try arg(1, "destination folder"))
        if copy {
            let handle = try await device.copy(object.handle, toStorage: target.storage.id, parent: target.parent)
            print("Copied \(object.name) (new handle 0x\(String(handle, radix: 16)))")
        } else {
            try await device.move(object.handle, toStorage: target.storage.id, parent: target.parent)
            print("Moved \(object.name)")
        }
    }

    func rename(_ device: MTPDevice) async throws {
        guard let object = try await device.resolve(try arg(0, "remote path")).object else {
            throw CLIError.failed("cannot rename a storage")
        }
        let name = try arg(1, "new name")
        try await device.rename(object.handle, to: name)
        print("Renamed \(object.name) → \(name)")
    }

    func cat(_ device: MTPDevice) async throws {
        guard let object = try await device.resolve(try arg(0, "remote path")).object, !object.isFolder else {
            throw CLIError.failed("not a file")
        }
        let offset = try args.integer("offset")
        let length = try args.integer("length")
        let data: Data
        if offset != nil || length != nil {
            let start = offset ?? 0
            let count = length ?? (object.size > start ? object.size - start : 0)
            guard count <= UInt64(UInt32.max) else { throw CLIError.usage("--length must be < 4 GiB") }
            data = try await device.read(object.handle, offset: start, length: UInt32(count))
        } else {
            data = try await device.downloadData(object.handle)
        }
        FileHandle.standardOutput.write(data)
    }

    func props(_ device: MTPDevice) async throws {
        guard let object = try await device.resolve(try arg(0, "remote path")).object else {
            throw CLIError.failed("not a file or folder")
        }
        print("Handle           0x\(String(object.handle, radix: 16))")
        if let list = try? await device.objectPropertyList(object.handle) {
            for e in list.elements {
                let name = (e.property.name ?? e.property.hex).padding(toLength: 34, withPad: " ", startingAt: 0)
                print("\(name) \(e.value.dataType.name ?? "?")  \(e.value)")
            }
        } else {
            let info = try await device.objectInfo(object.handle)
            print("Filename         \(info.filename)")
            print("Format           \(info.objectFormat)")
            print("Size             \(object.size)")
            print("Storage          0x\(String(info.storageID, radix: 16))")
            print("Parent           0x\(String(info.parentObject, radix: 16))")
            print("Modified         \(info.modificationDate)")
            print("Captured         \(info.captureDate)")
            if info.imagePixWidth > 0 { print("Image            \(info.imagePixWidth)×\(info.imagePixHeight)") }
        }
    }

    func androidWrite(_ device: MTPDevice) async throws {
        guard await device.deviceInfo.supportsAndroid(AndroidOperation.sendPartialObject) else {
            throw CLIError.failed("this device does not implement Android's SendPartialObject (0x95C2)")
        }
        guard let object = try await device.resolve(try arg(0, "remote path")).object, !object.isFolder else {
            throw CLIError.failed("not a file")
        }
        let local = URL(fileURLWithPath: try arg(1, "local file"))
        let data = try Data(contentsOf: local)
        let offset = try args.integer("offset") ?? object.size
        let bar = progress
        let name = object.name
        try await device.withEditing(object.handle) { device in
            let chunk = 16 << 20
            var written = 0
            repeat {
                let end = min(data.count, written + chunk)
                try device.writePartial(object.handle, at: offset + UInt64(written), data: data.subdata(in: written..<end))
                written = end
                bar.update(name, UInt64(written), UInt64(data.count))
            } while written < data.count
        }
        bar.finish()
        print("Wrote \(formatBytes(UInt64(data.count))) at offset \(offset) of \(object.name)")
    }

    func androidTruncate(_ device: MTPDevice) async throws {
        guard await device.deviceInfo.supportsAndroid(AndroidOperation.truncateObject) else {
            throw CLIError.failed("this device does not implement Android's TruncateObject (0x95C3)")
        }
        guard let object = try await device.resolve(try arg(0, "remote path")).object, !object.isFolder else {
            throw CLIError.failed("not a file")
        }
        guard let size = parseSize(try arg(1, "size")) else { throw CLIError.usage("invalid size") }
        try await device.withEditing(object.handle) { try $0.truncate(object.handle, to: size) }
        print("Truncated \(object.name) to \(size) bytes")
    }

    func watch(_ device: MTPDevice) async throws {
        print("Watching \(await device.deviceInfo.model) for events (Ctrl-C to stop)…")
        let formatter = ISO8601DateFormatter()
        for await event in await device.events() {
            var line = "\(formatter.string(from: Date()))  \(event)"
            if let handle = event.parameters.first,
                [.objectAdded, .objectInfoChanged].contains(event.code),
                let object = try? await device.object(handle)
            {
                line += "  \(object.name)"
            }
            print(line)
        }
        print("Device disconnected.")
    }
}

extension String {
    func leftPad(_ width: Int) -> String { count >= width ? self : String(repeating: " ", count: width - count) + self }
}
