import AppKit
import Foundation
import MTPKit
import Observation

/// A device shown in the sidebar.
struct DeviceEntry: Identifiable, Hashable {
    enum Source: Hashable {
        case usb(MTPDeviceDescriptor)
        case virtual
    }

    let id: String
    let title: String
    let subtitle: String
    let source: Source

    static let demo = DeviceEntry(id: "virtual", title: "Virtual Pixel", subtitle: "Simulated Android phone", source: .virtual)
}

enum SidebarItem: Hashable {
    case device(String)
    case storage(UInt32)
}

/// Lock-protected progress shared between the transfer (running on the device actor's
/// queue) and the UI, which samples it with a TimelineView.
final class ProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _name = ""
    private var _done: UInt64 = 0
    private var _total: UInt64 = 0

    func set(_ name: String, _ done: UInt64, _ total: UInt64) {
        lock.withLock { _name = name; _done = done; _total = total }
    }

    var snapshot: (name: String, done: UInt64, total: UInt64) { lock.withLock { (_name, _done, _total) } }
}

struct Transfer {
    let title: String
    let task: Task<Void, Never>
}

@MainActor
@Observable
final class BrowserModel {
    // Devices
    /// USB devices as they're detected; the simulated phone only with `--demo`.
    private(set) var devices: [DeviceEntry] = []
    private(set) var connectedEntry: DeviceEntry?
    private(set) var device: MTPDevice?
    private(set) var deviceInfo: DeviceInfo?
    private(set) var isConnecting = false

    // Navigation
    var sidebarSelection: SidebarItem? {
        didSet { sidebarSelectionChanged(from: oldValue) }
    }
    private(set) var storages: [MTPStorage] = []
    private(set) var storage: MTPStorage?
    private(set) var folderStack: [MTPObject] = []
    private(set) var items: [MTPObject] = []
    private(set) var isLoading = false
    var selection: Set<MTPObject.ID> = []
    var sortOrder: [KeyPathComparator<MTPObject>] = [KeyPathComparator(\.name, comparator: .localizedStandard)]

    // Transfers & errors
    private(set) var transfer: Transfer?
    let progress = ProgressBox()
    var errorMessage: String?

    @ObservationIgnored private let locator = USBDeviceLocator()
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    /// Closing of the previous session; a new connection waits for it so the USB interface is
    /// released before it's opened again.
    @ObservationIgnored private var closingTask: Task<Void, Never>?

    init() {
        // `--no-usb` ignores attached phones (for demos and screenshots that shouldn't show them).
        if !CommandLine.arguments.contains("--no-usb") {
            locator.startMonitoring { [weak self] change in
                Task { @MainActor in self?.apply(change) }
            }
        }
        // `--demo` adds the simulated phone and connects to it (handy for screenshots/demos).
        if CommandLine.arguments.contains("--demo") {
            devices = [.demo]
            sidebarSelection = .device(DeviceEntry.demo.id)
        }
    }

    var currentFolderHandle: UInt32 { folderStack.last?.handle ?? MTPObject.rootHandle }

    var sortedItems: [MTPObject] {
        let folders = items.filter(\.isFolder).sorted(using: sortOrder)
        let files = items.filter { !$0.isFolder }.sorted(using: sortOrder)
        return folders + files
    }

    var selectedObjects: [MTPObject] { items.filter { selection.contains($0.id) } }

    var pathDescription: String {
        guard let storage else { return "" }
        return ([storage.name] + folderStack.map(\.name)).joined(separator: " › ")
    }

    // MARK: Device list

    private func apply(_ change: USBDeviceLocator.Change) {
        switch change {
        case .attached(let d):
            let entry = DeviceEntry(
                id: "usb-\(d.id)", title: d.product ?? d.displayName,
                subtitle: [d.manufacturer, d.serialNumber].compactMap { $0 }.joined(separator: " · "),
                source: .usb(d))
            devices.removeAll { $0.id == entry.id }
            // Keep the simulated phone, if present, at the end of the list.
            devices.insert(entry, at: devices.firstIndex(of: .demo) ?? devices.endIndex)
            if connectedEntry == nil, sidebarSelection == nil { sidebarSelection = .device(entry.id) }
        case .detached(let id):
            let entryID = "usb-\(id)"
            devices.removeAll { $0.id == entryID }
            if connectedEntry?.id == entryID {
                disconnect()
                errorMessage = "The device was disconnected."
            } else if sidebarSelection == .device(entryID) {
                sidebarSelection = nil
            }
        }
    }

    private func sidebarSelectionChanged(from old: SidebarItem?) {
        guard sidebarSelection != old else { return }
        switch sidebarSelection {
        case .device(let id):
            if connectedEntry?.id != id, let entry = devices.first(where: { $0.id == id }) {
                Task { await connect(entry) }
            }
        case .storage(let id):
            if let s = storages.first(where: { $0.id == id }) { open(storage: s) }
        case nil:
            break
        }
    }

    /// Connects to a listed device, even if it's already selected in the sidebar (used by the
    /// Connect buttons after a Disconnect).
    func connect(entryID: String) {
        guard let entry = devices.first(where: { $0.id == entryID }), connectedEntry != entry else { return }
        if sidebarSelection == .device(entryID) {
            Task { await connect(entry) }
        } else {
            sidebarSelection = .device(entryID)  // didSet connects
        }
    }

    func connect(_ entry: DeviceEntry) async {
        tearDown()
        isConnecting = true
        connectedEntry = entry
        defer { if connectedEntry == entry || connectedEntry == nil { isConnecting = false } }
        // Let the previous session release the USB interface first.
        await closingTask?.value
        guard connectedEntry == entry else { return }
        do {
            let device: MTPDevice
            switch entry.source {
            case .virtual:
                let transport = VirtualTransport(responder: .samplePhone())
                transport.delayPerChunk = 0.004
                device = MTPDevice(transport: transport)
                try await device.openSession()
            case .usb(let descriptor):
                device = try await Self.openUSB(descriptor)
            }
            guard connectedEntry == entry else {
                await device.close()
                return
            }
            self.device = device
            deviceInfo = await device.deviceInfo
            storages = try await device.storages()
            startEventListener(device)
            if let path = Self.launchPath, await openPath(path, on: device) { return }
            if let first = storages.first {
                sidebarSelection = .storage(first.id)
            }
        } catch {
            connectedEntry = nil
            report(error)
        }
    }

    /// `--open <path>` on the command line: folder to show after connecting.
    private static var launchPath: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--open"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// Navigates to a device path like `/Internal shared storage/DCIM/Camera`.
    private func openPath(_ path: String, on device: MTPDevice) async -> Bool {
        guard let target = try? await device.resolve(path), let storage = target.storage else { return false }
        // Rebuild the breadcrumb stack by resolving each prefix of the path.
        var stack: [MTPObject] = []
        let parts = mtpPathComponents(path)
        for n in parts.indices {
            if case .object(_, let o)? = try? await device.resolve("/" + parts[...n].joined(separator: "/")), o.isFolder {
                stack.append(o)
            }
        }
        sidebarSelection = .storage(storage.id)  // resets the stack via didSet, so set it first
        self.storage = storage
        folderStack = stack
        await reload()
        return true
    }

    /// Opens a USB device, retrying briefly when it's busy: right after we release a phone,
    /// macOS's ptpcamerad may grab it for a moment.
    private static func openUSB(_ descriptor: MTPDeviceDescriptor) async throws -> MTPDevice {
        var attempt = 0
        while true {
            do {
                return try await Task.detached { try await MTPDevice.connect(descriptor) }.value
            } catch MTPError.deviceBusy where attempt < 3 {
                attempt += 1
                try await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// Disconnect chosen by the user: closes the session and clears the sidebar selection, so
    /// clicking the device again reconnects.
    func disconnect() {
        tearDown()
        sidebarSelection = nil
    }

    /// Closes the current session and resets the browser state.
    private func tearDown() {
        transfer?.task.cancel()
        transfer = nil
        eventTask?.cancel()
        eventTask = nil
        if let device {
            let previous = closingTask
            closingTask = Task {
                await previous?.value
                await device.close()
            }
        }
        device = nil
        deviceInfo = nil
        connectedEntry = nil
        storages = []
        storage = nil
        folderStack = []
        items = []
        selection = []
    }

    private func startEventListener(_ device: MTPDevice) {
        eventTask = Task { [weak self] in
            for await event in await device.events() {
                guard let self else { return }
                switch event.code {
                case .storeAdded, .storeRemoved, .storageInfoChanged:
                    self.storages = (try? await device.storages(refresh: true)) ?? self.storages
                    self.scheduleReload()
                case .objectAdded, .objectRemoved, .objectInfoChanged, .objectPropChanged:
                    self.scheduleReload()
                default:
                    break
                }
            }
        }
    }

    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, self?.transfer == nil else { return }
            await self?.reload()
        }
    }

    // MARK: Navigation

    func open(storage: MTPStorage) {
        self.storage = storage
        folderStack = []
        Task { await reload() }
    }

    func open(_ object: MTPObject) {
        if object.isFolder {
            folderStack.append(object)
            Task { await reload() }
        } else {
            download([object])
        }
    }

    func goUp() {
        guard !folderStack.isEmpty else { return }
        folderStack.removeLast()
        Task { await reload() }
    }

    /// Jump to breadcrumb `index` (-1 = storage root).
    func navigate(toDepth index: Int) {
        guard index < folderStack.count - 1 else { return }
        folderStack = Array(folderStack.prefix(index + 1))
        Task { await reload() }
    }

    func reload() async {
        guard let device, let storage else { return }
        isLoading = true
        defer { isLoading = false }
        let parent = currentFolderHandle
        do {
            await device.invalidateCaches()
            let children = try await device.children(of: parent, storage: storage.id)
            guard parent == currentFolderHandle, storage.id == self.storage?.id else { return }
            items = children
            selection = selection.filter { id in children.contains { $0.id == id } }
            if let s = try? await device.storages().first(where: { $0.id == storage.id }) {
                if let i = storages.firstIndex(where: { $0.id == s.id }) { storages[i] = s }
            }
        } catch {
            report(error)
        }
    }

    // MARK: Operations

    func download(_ objects: [MTPObject]) {
        guard let device, !objects.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Download Here"
        panel.message = "Choose where to save \(objects.count == 1 ? objects[0].name : "\(objects.count) items")"
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        let box = progress
        run("Downloading") {
            for object in objects {
                try await device.downloadTree(object, into: directory) { box.set($0, $1, $2) }
            }
            NSWorkspace.shared.activateFileViewerSelecting(objects.map { directory.appendingPathComponent($0.name) })
        }
    }

    func upload(_ urls: [URL]) {
        guard let device, let storage, !urls.isEmpty else { return }
        let parent = currentFolderHandle
        let box = progress
        run("Uploading") {
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                try await device.uploadTree(url, to: parent, storage: storage.id) { box.set($0, $1, $2) }
            }
        }
    }

    func createFolder(named name: String) {
        guard let device, let storage, !name.isEmpty else { return }
        let parent = currentFolderHandle
        run(nil) { try await device.createFolder(named: name, in: parent, storage: storage.id) }
    }

    func rename(_ object: MTPObject, to name: String) {
        guard let device, !name.isEmpty, name != object.name else { return }
        run(nil) { try await device.rename(object.handle, to: name) }
    }

    func delete(_ objects: [MTPObject]) {
        guard let device, !objects.isEmpty else { return }
        run(nil) {
            for object in objects { try await device.delete(object.handle) }
        }
    }

    func cancelTransfer() { transfer?.task.cancel() }

    /// Runs a device operation; `title` non-nil shows the transfer sheet.
    private func run(_ title: String?, _ work: @escaping @MainActor () async throws -> Void) {
        guard transfer == nil else { return }
        progress.set("", 0, 0)
        let task = Task { @MainActor [weak self] in
            do {
                try await work()
            } catch {
                if !(error is CancellationError), (error as? MTPError) != .cancelled { self?.report(error) }
            }
            self?.transfer = nil
            await self?.reload()
        }
        if let title { transfer = Transfer(title: title, task: task) }
    }

    private func report(_ error: Error) {
        errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

extension MTPObject {
    var modifiedSortKey: Date { modified ?? .distantPast }
    var kindDescription: String {
        if isFolder { return "Folder" }
        let ext = (name as NSString).pathExtension.uppercased()
        return ext.isEmpty ? (format.name ?? "Document") : "\(ext) file"
    }
    var symbolName: String {
        if isFolder { return "folder.fill" }
        switch format {
        case .exifJPEG, .png, .gif, .bmp, .tiff, .heif, .dng, .jfif: return "photo"
        case .mp4Container, .threeGPContainer, .avi, .mpeg, .wmv, .undefinedVideo: return "film"
        case .mp3, .wav, .aac, .ogg, .flac, .wma, .aiff, .undefinedAudio: return "music.note"
        case .text, .html, .xmlDocument: return "doc.text"
        default: return "doc"
        }
    }
}
