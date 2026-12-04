import AppKit
import MTPKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct MTPBrowserApp: App {
    @State private var model = BrowserModel()

    init() {
        // Running as a bare SwiftPM executable: become a regular foreground app.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.applicationIconImage = Logo.image
        DispatchQueue.main.async { NSApplication.shared.activate() }
    }

    var body: some Scene {
        WindowGroup("MTP Browser") {
            ContentView()
                .environment(model)
                .frame(minWidth: 820, minHeight: 480)
        }
        .defaultSize(width: 1180, height: 720)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About MTP Browser") { Logo.showAboutPanel() }
            }
            CommandGroup(after: .newItem) {
                Button("Refresh") { Task { await model.reload() } }
                    .keyboardShortcut("r")
                    .disabled(model.device == nil)
            }
        }
    }
}

struct ContentView: View {
    @Environment(BrowserModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 250)
        } detail: {
            FileBrowser()
        }
        .sheet(isPresented: .constant(model.transfer != nil)) {
            TransferSheet()
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @Environment(BrowserModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List(selection: $model.sidebarSelection) {
            Section("Devices") {
                ForEach(model.devices) { entry in
                    HStack {
                        Image(systemName: entry.source == .virtual ? "iphone.gen3.badge.play" : "iphone.gen3")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.title)
                            if !entry.subtitle.isEmpty {
                                Text(entry.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if model.isConnecting, model.connectedEntry == entry {
                            ProgressView().controlSize(.small)
                        } else if model.connectedEntry == entry {
                            Image(systemName: "bolt.horizontal.circle.fill").foregroundStyle(.green)
                                .help("Connected")
                        }
                    }
                    .tag(SidebarItem.device(entry.id))
                    .contextMenu {
                        if model.connectedEntry == entry {
                            Button("Disconnect") { model.disconnect() }
                        } else {
                            Button("Connect") { model.connect(entryID: entry.id) }
                        }
                    }
                }
            }
            if !model.storages.isEmpty {
                Section("Storage") {
                    ForEach(model.storages) { storage in
                        StorageRow(storage: storage).tag(SidebarItem.storage(storage.id))
                    }
                }
            }
            if let info = model.deviceInfo {
                Section("Device") {
                    LabeledContent("Model", value: info.model)
                    LabeledContent("Maker", value: info.manufacturer)
                    LabeledContent("Android", value: info.isAndroid ? "Yes" : "No")
                    LabeledContent("Operations", value: "\(info.operationsSupported.count)")
                }
                .font(.caption)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 8) {
                LogoView(size: 30)
                Text("MTP Browser").font(.headline)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
    }
}

struct StorageRow: View {
    let storage: MTPStorage

    var body: some View {
        let info = storage.info
        let used = info.maxCapacity > info.freeSpaceInBytes ? info.maxCapacity - info.freeSpaceInBytes : 0
        VStack(alignment: .leading, spacing: 3) {
            Label(storage.name, systemImage: info.type == .removableRAM ? "sdcard" : "internaldrive")
            if info.maxCapacity > 0 {
                ProgressView(value: Double(used), total: Double(info.maxCapacity))
                    .controlSize(.mini)
                Text("\(format(info.freeSpaceInBytes)) free of \(format(info.maxCapacity))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

func format(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
}

// MARK: - File browser

struct FileBrowser: View {
    @Environment(BrowserModel.self) private var model
    @State private var importing = false
    @State private var newFolderName = ""
    @State private var showingNewFolder = false
    @State private var renameTarget: MTPObject?
    @State private var renameText = ""
    @State private var pendingDelete: [MTPObject] = []
    @State private var dropTargeted = false

    var body: some View {
        @Bindable var model = model
        Group {
            if model.device == nil {
                WelcomeView()
            } else if model.storage == nil {
                ContentUnavailableView("Select a Storage", systemImage: "internaldrive")
            } else {
                VStack(spacing: 0) {
                    Breadcrumbs()
                    Divider()
                    table
                }
            }
        }
        .navigationTitle(model.connectedEntry?.title ?? "MTP Browser")
        .navigationSubtitle(model.pathDescription)
        .toolbar { toolbar }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.upload(urls) }
        }
        .alert("New Folder", isPresented: $showingNewFolder) {
            TextField("Name", text: $newFolderName)
            Button("Create") { model.createFolder(named: newFolderName) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") { if let t = renameTarget { model.rename(t, to: renameText) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            pendingDelete.count == 1 ? "Delete “\(pendingDelete[0].name)”?" : "Delete \(pendingDelete.count) items?",
            isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } })
        ) {
            Button("Delete", role: .destructive) { model.delete(pendingDelete) }
        } message: {
            Text("Items are deleted from the device immediately. This can't be undone.")
        }
    }

    private var table: some View {
        @Bindable var model = model
        return Table(model.sortedItems, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn("Name", value: \.name, comparator: .localizedStandard) { object in
                Label {
                    Text(object.name)
                } icon: {
                    Image(systemName: object.symbolName).foregroundStyle(object.isFolder ? Color.accentColor : .secondary)
                }
            }
            .width(min: 180, ideal: 260)
            TableColumn("Size", value: \.size) { object in
                Text(object.isFolder ? "—" : format(object.size)).foregroundStyle(.secondary).monospacedDigit()
            }
            .width(min: 70, ideal: 90)
            TableColumn("Kind", value: \.kindDescription) { object in
                Text(object.kindDescription).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 90)
            TableColumn("Date Modified", value: \.modifiedSortKey) { object in
                Text(object.modified.map { $0.formatted(date: .numeric, time: .shortened) } ?? "—")
                    .foregroundStyle(.secondary)
            }
            .width(min: 110, ideal: 140)
        }
        .contextMenu(forSelectionType: MTPObject.ID.self) { ids in
            let objects = model.items.filter { ids.contains($0.id) }
            if !objects.isEmpty {
                if objects.count == 1, objects[0].isFolder {
                    Button("Open") { model.open(objects[0]) }
                }
                Button("Download…") { model.download(objects) }
                if objects.count == 1 {
                    Button("Rename…") { startRename(objects[0]) }
                }
                Divider()
                Button("Delete…", role: .destructive) { pendingDelete = objects }
            } else {
                Button("New Folder…") { showingNewFolder = true; newFolderName = "" }
                Button("Upload…") { importing = true }
            }
        } primaryAction: { ids in
            let objects = model.items.filter { ids.contains($0.id) }
            if objects.count == 1 { model.open(objects[0]) } else { model.download(objects) }
        }
        .overlay {
            if model.items.isEmpty && !model.isLoading {
                ContentUnavailableView("Empty Folder", systemImage: "folder",
                                       description: Text("Drop files here to upload them."))
            } else if model.isLoading && model.items.isEmpty {
                ProgressView()
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 3).padding(4)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.upload(urls.filter(\.isFileURL))
            return true
        } isTargeted: { dropTargeted = $0 }
        .onKeyPress(.delete) {
            guard !model.selectedObjects.isEmpty else { return .ignored }
            pendingDelete = model.selectedObjects
            return .handled
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { model.goUp() } label: { Label("Up", systemImage: "chevron.left") }
                .disabled(model.folderStack.isEmpty)
                .keyboardShortcut(.upArrow, modifiers: .command)
        }
        ToolbarItemGroup {
            Button { showingNewFolder = true; newFolderName = "" } label: { Label("New Folder", systemImage: "folder.badge.plus") }
                .disabled(model.storage == nil)
            Button { importing = true } label: { Label("Upload", systemImage: "square.and.arrow.up") }
                .disabled(model.storage == nil)
            Button { model.download(model.selectedObjects) } label: { Label("Download", systemImage: "square.and.arrow.down") }
                .disabled(model.selectedObjects.isEmpty)
            Button { if let o = model.selectedObjects.first { startRename(o) } } label: { Label("Rename", systemImage: "pencil") }
                .disabled(model.selectedObjects.count != 1)
            Button(role: .destructive) { pendingDelete = model.selectedObjects } label: { Label("Delete", systemImage: "trash") }
                .disabled(model.selectedObjects.isEmpty)
            Button { Task { await model.reload() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .disabled(model.device == nil)
        }
    }

    private func startRename(_ object: MTPObject) {
        renameText = object.name
        renameTarget = object
    }
}

struct Breadcrumbs: View {
    @Environment(BrowserModel.self) private var model

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                crumb(model.storage?.name ?? "", systemImage: "internaldrive", depth: -1)
                ForEach(Array(model.folderStack.enumerated()), id: \.element.id) { index, folder in
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    crumb(folder.name, systemImage: "folder", depth: index)
                }
                if model.isLoading { ProgressView().controlSize(.mini).padding(.leading, 6) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    private func crumb(_ title: String, systemImage: String, depth: Int) -> some View {
        Button {
            if depth == -1, let s = model.storage { model.open(storage: s) } else { model.navigate(toDepth: depth) }
        } label: {
            Label(title, systemImage: systemImage).font(.callout)
        }
        .buttonStyle(.borderless)
    }
}

struct TransferSheet: View {
    @Environment(BrowserModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let p = model.progress.snapshot
            VStack(alignment: .leading, spacing: 12) {
                Text(model.transfer?.title ?? "Transferring").font(.headline)
                Text(p.name.isEmpty ? "Preparing…" : p.name).lineLimit(1).truncationMode(.middle)
                if p.total > 0 {
                    ProgressView(value: Double(min(p.done, p.total)), total: Double(p.total))
                    Text("\(format(p.done)) of \(format(p.total))").font(.caption).foregroundStyle(.secondary)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { model.cancelTransfer() }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(20)
            .frame(width: 380)
        }
    }
}
