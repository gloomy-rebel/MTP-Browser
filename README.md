<div align="center">

<img src="docs/images/logo.svg" alt="MTP Browser logo" width="160">

# MTP Browser

**Native Media Transfer Protocol for macOS: pure Swift, zero dependencies.**

Plug in an Android phone. Browse it. Copy your photos. That's how it should have worked all along.

![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-000000?logo=apple&logoColor=white)
![MTP 1.1](https://img.shields.io/badge/MTP-1.1-4B8BBE)
![Android extensions](https://img.shields.io/badge/Android-0x95C1%E2%80%930x95C5-3DDC84?logo=android&logoColor=white)
![Dependencies: none](https://img.shields.io/badge/dependencies-none-brightgreen)
![Tests: 54 passing](https://img.shields.io/badge/tests-54%20passing-brightgreen)
![License: MIT](https://img.shields.io/badge/license-MIT-blue)
![Native SwiftUI app](https://img.shields.io/badge/app-native%20SwiftUI-0A84FF?logo=apple&logoColor=white)
![Built with Claude](https://img.shields.io/badge/built%20with-Claude-D97757)

<img src="docs/images/browser-camera.png" alt="MTP Browser showing a phone's camera folder" width="900">

<sub><b>MTP Browser</b>: a native Mac app for your Android phone, built on MTPKit</sub>

**[🖥️ Meet the app](#meet-mtp-browser)** · **[⚡ Quick start](#quick-start)** · **[📚 Library guide](#library-guide)** · **[⌨️ CLI](#command-line-tool-mtp)**

</div>

---

## Table of contents

- [Why I built this](#why-i-built-this)
- [**Meet MTP Browser** 🖥️](#meet-mtp-browser)
- [Built with Claude](#built-with-claude)
- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Quick start](#quick-start)
- [Command-line tool: `mtp`](#command-line-tool-mtp)
- [Library guide](#library-guide)
- [Protocol coverage](#protocol-coverage)
- [Architecture](#architecture)
- [Testing](#testing)
- [Troubleshooting](#troubleshooting)
- [FAQ](#faq)
- [Known limitations and roadmap](#known-limitations-and-roadmap)
- [Contributing](#contributing)
- [License](#license)
- [Acknowledgements](#acknowledgements)

---

## Why I built this

I love my Mac. I've also carried an Android phone in my pocket for years. And every time I plugged
that phone into the computer I love, **nothing happened.**

No Finder sidebar entry. No "your phone is connected". Just a charging icon, and the quiet feeling of
being an outsider. Years of photos, videos and voice memos, moments I can never take again, were *right there*, a few centimetres of cable away, and the Mac acted as if they didn't
exist.

So I did what everyone does. I installed Android File Transfer, which crashed, then stopped
updating, then stopped existing in any useful form. I tried apps that wanted a subscription to copy
my own files. I tried ports of Linux libraries wrapped in layers of glue, kernel extensions macOS no
longer allows, and Wi-Fi workarounds that turned a 2 GB video into an afternoon of waiting. Every
attempt ended the same way: a spinner, a "device not found", or a half-copied folder I couldn't trust.

What hurt most was knowing the Mac *could* do it. The Media Transfer Protocol is an open, documented
USB standard. It's built on PTP, which macOS has spoken for decades so it can import photos from
cameras. Windows has understood MTP natively for well over a decade. Linux has had it for years. On the most
polished desktop operating system I know, the one built by the company that cares so much about how
things *just work*, there was still no native, modern, trustworthy way to talk to the most popular
phone platform on the planet.

I got tired of waiting for someone else to fix it.

**MTP Browser is the implementation I wished existed.** It's written from scratch, from the
specifications up: ISO 15740 (PTP), MTP 1.1, the USB Still Image class, and the behaviour of
Android's own `MtpServer`. It uses only Apple's frameworks: `IOUSBHost` for USB I/O, `IOKit` for
discovery, Swift concurrency for correctness, SwiftUI for the app. No libmtp, no libusb, no
kernel extensions, no third-party code at all. Just Swift, talking to your phone the way the spec
says it should.

I didn't want "good enough". I wanted something I'd trust with irreplaceable memories:
transfers that stream multi-gigabyte videos without loading them into RAM, cancellation that
actually leaves the device in a clean state, errors that tell you *what* went wrong and *how* to
fix it, and a test suite that runs without a phone at all.

If you've ever plugged your Android phone into your Mac and felt that little sting of *nothing*,
this project is for you. ❤️

---

## Meet MTP Browser

<div align="center">

<img src="docs/images/logo.svg" alt="MTP Browser app icon" width="96">

### Your Android phone, finally at home on your Mac.

**MTP Browser** is the heart of this project: a fast, native SwiftUI file browser built entirely on
MTPKit. Plug in your phone and it's just *there*, the way it always should have been.

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/browser-root.png" alt="MTP Browser at the root of the phone's storage"><br>
      <sub><b>Browse every storage</b>, with capacity at a glance</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/browser-camera.png" alt="MTP Browser showing the phone's camera folder"><br>
      <sub><b>Jump straight to your photos</b> and copy them in one drag</sub>
    </td>
  </tr>
  <tr>
    <td align="center" colspan="2">
      <img src="docs/images/welcome.png" alt="MTP Browser welcome screen with connection steps" width="80%"><br>
      <sub><b>A friendly welcome</b> that walks you through connecting your phone</sub>
    </td>
  </tr>
</table>

</div>

<table>
  <tr>
    <td width="33%" valign="top">
      <h4>🔌 Plug and play</h4>
      Phones appear in the sidebar the moment you connect them and disappear when you unplug
      them. No drivers, no helper apps, no kernel extensions.
    </td>
    <td width="33%" valign="top">
      <h4>🖱️ Feels like Finder</h4>
      A sortable table of name, size, kind and date, breadcrumbs, a back button, double-click to
      open folders, and context menus everywhere.
    </td>
    <td width="33%" valign="top">
      <h4>📥 Drag and drop</h4>
      Drop files or whole folders from Finder onto the window to upload them. Download any
      selection, recursively, with dates preserved.
    </td>
  </tr>
  <tr>
    <td width="33%" valign="top">
      <h4>📊 Honest progress</h4>
      A transfer sheet with real byte-level progress, and a <b>Cancel</b> button that truly cancels
      and leaves the phone in a clean state.
    </td>
    <td width="33%" valign="top">
      <h4>⚡ Live updates</h4>
      Take a photo on your phone and watch it appear. The browser listens to the device's own
      events and refreshes itself.
    </td>
    <td width="33%" valign="top">
      <h4>🧭 Knows what's wrong</h4>
      Phone locked, not in File transfer mode, or grabbed by Image Capture? MTP Browser tells you
      exactly what to do.
    </td>
  </tr>
  <tr>
    <td width="33%" valign="top">
      <h4>💾 Storage at a glance</h4>
      Every storage shows a capacity gauge with free and total space. The Device panel shows model,
      maker and Android support.
    </td>
    <td width="33%" valign="top">
      <h4>🗂️ Full file management</h4>
      New Folder, Rename, Delete and Upload from the toolbar or context menu. Every action runs on
      the phone itself.
    </td>
    <td width="33%" valign="top">
      <h4>🍎 Truly native</h4>
      Pure SwiftUI with no web views and no dependencies. Its own app icon, About window, dark
      mode, keyboard shortcuts and the look of a real Mac app.
    </td>
  </tr>
</table>

#### Keyboard shortcuts

| Shortcut | Action |
|---|---|
| <kbd>⌘</kbd> <kbd>R</kbd> | Refresh |
| <kbd>⌘</kbd> <kbd>↑</kbd> | Enclosing folder |
| <kbd>⌫</kbd> | Delete selection |
| <kbd>↩</kbd> / double-click | Open folder |
| <kbd>Esc</kbd> | Cancel transfer |

#### Try it in under a minute

```bash
./scripts/make-app.sh
open "MTP Browser.app"
```

**macOS says the app can't be opened?** MTP Browser isn't signed with an Apple Developer ID, so
macOS blocks it the first time. Either:

- Open **System Settings ▸ Privacy & Security**, scroll down to the message about MTP Browser,
  click **Open Anyway** and confirm with your password or Touch ID.
- Or remove the quarantine flag in Terminal:

```bash
xattr -dr com.apple.quarantine "MTP Browser.app"
```

No phone nearby? Demo mode adds a simulated Android phone, connects to it and opens a folder:

```bash
open "MTP Browser.app" --args --demo --open "/Internal shared storage/DCIM/Camera"
```

Add `--no-usb` to hide real phones, e.g. when recording a demo.

> 📸 Every screenshot in this README was taken in demo mode.

---

## Built with Claude

MTP Browser was built in close collaboration with **[Claude](https://www.anthropic.com/claude)**,
Anthropic's AI model, working inside [Claude Code](https://claude.com/claude-code).

I came with the frustration, the goals and the standards. Claude came with tireless attention to
detail. Together we:

- turned hundreds of pages of PTP/MTP specification into typed Swift code tables (operations,
  responses, events, formats, properties, datatypes);
- designed the IOUSBHost transport: bulk/interrupt pipe handling, zero-length packets, the 4 GiB
  length sentinel, and Still Image class cancel/reset/status requests;
- built an actor-based session layer that keeps blocking USB I/O off Swift's cooperative thread pool
  under Swift 6 strict concurrency;
- wrote an in-memory **virtual Android phone** so the whole stack can be tested without hardware;
- wrote the `mtp` CLI, the SwiftUI browser, and this README.

Every design decision was discussed, reviewed and steered by a human. It's a showcase of what a
person with a clear goal and an AI pair programmer can build: a protocol stack, a CLI and a native
app, without a single third-party dependency.

> **Honesty note:** MTP Browser is verified end-to-end against its virtual Android device and a 54-test
> suite. Real phones vary widely. If yours misbehaves, please [open an issue](https://github.com/gloomy-rebel/MTP-Browser/issues) with
> `mtp -v` output. That's how this gets better.

---

## Features

- 🖥️ **[MTP Browser](#meet-mtp-browser)**: a beautiful native Mac app for your phone, with drag-and-drop,
  live updates and real progress.
- 🧬 **Pure Swift 6, zero dependencies**: only Foundation, IOKit, IOUSBHost and SwiftUI.
- 🔌 **Native USB via IOUSBHost**: no kernel extensions, no libusb, works with System Integrity
  Protection on.
- 🔥 **Hot-plug detection** through IOKit matching notifications.
- 🤖 **All Android vendor extensions** (0x95C1–0x95C5): 64-bit partial reads, in-place editing,
  truncation.
- 🌊 **Streaming transfers**: 1 MiB chunks, so multi-GB files never sit in memory; supports objects
  larger than 4 GiB.
- 🛑 **Real cancellation**: cancel the Swift `Task` and MTPKit sends the USB *Cancel Request*,
  drains the pipes and waits until the device is ready again.
- ⚡ **Fast listings**: one `GetObjectPropList` round trip per folder when the device supports it.
- 📡 **Device events** (`ObjectAdded`, `ObjectRemoved`, `StoreFull`, …) as an `AsyncStream`.
- 🗂️ **Path-based API**: `resolve("/Internal shared storage/DCIM/Camera")`, recursive upload and
  download.
- 🧪 **Virtual Android phone** for tests, demos and CI: no hardware needed.
- 🧰 **`mtp` command-line tool** with progress bars.
- 💬 **Helpful errors**, e.g. it tells you when macOS's `ptpcamerad` has grabbed your phone and how
  to free it.

---

## Requirements

| | |
|---|---|
| macOS | 15 Sequoia or later (Apple silicon or Intel) |
| Toolchain | Swift 6.0+ (Xcode 16 or later) |
| Phone | Any Android device in **File transfer** mode, or any MTP/PTP device |
| Cable | A USB cable that carries data (not charge-only) |

---

## Installation

### Swift Package Manager

Add the MTPKit library to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/gloomy-rebel/MTP-Browser.git", branch: "main"),
],
targets: [
    .target(name: "MyApp", dependencies: [.product(name: "MTPKit", package: "MTP-Browser")]),
]
```

In Xcode: **File ▸ Add Package Dependencies…** and paste the repository URL.

### Build from source

```bash
git clone https://github.com/gloomy-rebel/MTP-Browser.git
cd MTP-Browser
swift build -c release          # library + mtp CLI + MTPBrowser
swift test                      # 54 tests, no hardware required
```

Install the CLI somewhere on your `PATH`:

```bash
cp .build/release/mtp /usr/local/bin/
```

Build the app bundle (universal for Apple silicon and Intel, ad-hoc signed; its icon is rendered from `Sources/MTPBrowser/Resources/logo.svg`):

```bash
./scripts/make-app.sh && open "MTP Browser.app"
```

---

## Quick start

1. **Connect** your phone with a USB cable and **unlock** it.
2. In the USB notification on the phone, choose **File transfer** (sometimes called "MTP").
3. Run:

```bash
mtp devices
mtp ls -l "/Internal shared storage/DCIM/Camera"
mtp get "/Internal shared storage/DCIM/Camera" ~/Pictures/Phone
```

No phone handy? Everything works against the built-in simulated Android phone:

```bash
mtp --virtual ls -l "/Internal shared storage"
```

> 💡 If you see **"device busy"**, macOS's photo daemon grabbed the phone first. See
> [Troubleshooting](#troubleshooting).

---

## Command-line tool: `mtp`

```
USAGE: mtp [--device <index|serial>] [--virtual] [--probe-msos] [-v] <command> [arguments]
```

Paths look like `/<storage>/<folder>/<file>`. The storage may be omitted when the device has only
one.

| Command | Description |
|---|---|
| `devices` | List connected MTP/PTP devices |
| `info` | Device info, supported operations and vendor extensions |
| `storages` | List storages with capacity and free space |
| `ls [-l] [-R] [path]` | List a folder (`-l` long format, `-R` recursive) |
| `tree [path]` | Recursive listing |
| `get <remote> [local]` | Download a file or folder (recursive) |
| `put <local> [remote-folder]` | Upload a file or folder (recursive) |
| `mkdir <remote>` | Create a folder (and missing parents) |
| `rm <remote>` | Delete a file or folder |
| `mv <remote> <remote-folder>` | Move into another folder or storage |
| `cp <remote> <remote-folder>` | Copy on the device (no round-trip through the Mac) |
| `rename <remote> <new-name>` | Rename |
| `cat <remote> [--offset N] [--length N]` | Print a file or a byte range of it |
| `props <remote>` | Show all MTP object properties |
| `android-write <remote> <local> [--offset N]` | Patch a file in place (Android) |
| `android-truncate <remote> <size>` | Resize a file in place (Android) |
| `watch` | Print device events until interrupted |

| Option | Description |
|---|---|
| `--device <index\|serial>` | Pick a device from `mtp devices` |
| `--virtual` | Use the in-memory Android phone instead of USB |
| `--probe-msos` | Also detect devices through Microsoft OS descriptors |
| `-v`, `--verbose` | Print protocol details |

### Examples

**Device information**

```console
$ mtp info
Manufacturer     Google
Model            Virtual Pixel
Version          1.0
Serial           VIRTUAL0001
Standard         PTP 1.0
Vendor ext.      id 6 v1.0: microsoft.com: 1.0; android.com: 1.0;
Android          yes
Battery          87%
Friendly name    Virtual Pixel

Operations (31):
  GetDeviceInfo (0x1001)
  OpenSession (0x1002)
  …
  GetPartialObject64 (0x95C1)  [Android extension]
  SendPartialObject (0x95C2)  [Android extension]
  TruncateObject (0x95C3)  [Android extension]
  BeginEditObject (0x95C4)  [Android extension]
  EndEditObject (0x95C5)  [Android extension]
  …
```

**Storages and listings**

```console
$ mtp storages
0x00010001  Internal shared storage
    Fixed RAM, read-write, 68.71 GB free of 68.72 GB

$ mtp ls -l "/Internal shared storage/DCIM/Camera"
EXIF/JPEG        158 KB  2026-12-01 20:56  PXL_20261128_0001.jpg
EXIF/JPEG        166 KB  2026-11-30 20:56  PXL_20261128_0002.jpg
EXIF/JPEG        174 KB  2026-11-29 20:56  PXL_20261128_0003.jpg
…
MP4              2.4 MB  2026-11-29 20:56  VID_20261127_0001.mp4
```

**Copying files both ways**

```bash
mtp get "/Internal shared storage/DCIM/Camera" ~/Pictures/Phone     # whole folder
mtp get "/Internal shared storage/Download/report.pdf"              # into the current directory
mtp put ~/Music/Album "/Internal shared storage/Music"              # recursive upload
```

**Organising files on the phone**

```bash
mtp mkdir "/Internal shared storage/Backups/2026"
mtp mv "/Internal shared storage/Download/report.pdf" "/Internal shared storage/Documents"
mtp cp "/Internal shared storage/Documents/report.pdf" "/Internal shared storage/Backups/2026"
mtp rename "/Internal shared storage/Documents/report.pdf" "Q4 report.pdf"
mtp rm "/Internal shared storage/Backups"
```

**Reading part of a file** (GetPartialObject64 on Android, 64-bit offsets)

```console
$ mtp cat "/Internal shared storage/Download/readme.txt" --length 60
Hello from the virtual MTP device.

$ mtp cat "/Internal shared storage/Movies/big.mkv" --offset 5000000000 --length 16 | xxd
```

**Object properties**

```console
$ mtp props "/Internal shared storage/DCIM/Camera/PXL_20261128_0001.jpg"
Handle           0x9
StorageID                          UINT32  65537
ObjectFormat                       UINT16  14337
ObjectSize                         UINT64  157919
ObjectFileName                     STR  "PXL_20261128_0001.jpg"
DateModified                       STR  "20261201T205603"
ParentObject                       UINT32  8
PersistentUniqueObjectIdentifier   UINT128  0x9
…
```

**Editing a file in place on Android** (no re-upload)

```bash
# Append a local file's contents to a log on the phone
mtp android-write "/Internal shared storage/Download/log.txt" ./more-lines.txt

# Overwrite bytes starting at offset 128
mtp android-write "/Internal shared storage/Download/data.bin" ./patch.bin --offset 128

# Shrink a file to 1 MB
mtp android-truncate "/Internal shared storage/Download/data.bin" 1000000
```

**Watching events**

```bash
mtp watch      # take a photo on the phone and watch ObjectAdded arrive
```

---

## Library guide

All device operations live on `MTPDevice`, an `actor`. Call them with `try await`.

### Finding devices

```swift
import MTPKit

// One-shot scan
for descriptor in USBDeviceLocator.devices() {
    print(descriptor.displayName, descriptor.serialNumber ?? "-")
}

// Hot-plug: called with .attached for devices already present, then for every change
let locator = USBDeviceLocator()
locator.startMonitoring { change in
    switch change {
    case .attached(let descriptor): print("📱 connected:", descriptor.displayName)
    case .detached(let id):         print("👋 disconnected:", id)
    }
}
```

### Connecting

```swift
guard let descriptor = USBDeviceLocator.devices().first else { fatalError("No phone") }
let device = try await MTPDevice.connect(descriptor)   // GetDeviceInfo + OpenSession

let info = await device.deviceInfo
print(info.manufacturer, info.model, info.serialNumber)
print("Android extensions:", info.isAndroid)

// Device properties
let battery = try await device.devicePropertyValue(.batteryLevel)
print("Battery:", battery)

await device.close()                                   // CloseSession + release USB
```

### Storages and free space

```swift
for storage in try await device.storages() {
    let free = ByteCountFormatter.string(fromByteCount: Int64(storage.info.freeSpaceInBytes), countStyle: .file)
    print(storage.name, "–", free, "free", storage.info.isReadOnly ? "(read-only)" : "")
}
```

### Listing folders and resolving paths

```swift
// By handle
let storage = try await device.storages()[0]
for item in try await device.children(storage: storage.id) {        // storage root
    print(item.isFolder ? "📁" : "📄", item.name, item.size)
}

// By path
let camera = try await device.resolve("/Internal shared storage/DCIM/Camera")
for photo in try await device.contents(of: camera) {
    print(photo.name, photo.modified ?? .distantPast)
}

// And back again
let path = try await device.path(of: camera.object!)              // "/Internal shared storage/DCIM/Camera"
```

### Downloading

```swift
let photo = try await device.resolve("/Internal shared storage/DCIM/Camera/PXL_0001.jpg").object!

// Streamed straight to disk, with progress
try await device.download(photo.handle, to: URL(filePath: "/tmp/photo.jpg"),
                          expectedSize: photo.size) { done, total in
    print("\(done * 100 / max(total, 1))%")
}

// Small files into memory
let data = try await device.downloadData(photo.handle)

// Thumbnail generated by the phone
let thumb = try await device.thumbnail(photo.handle)

// Whole folder trees, preserving modification dates
let dcim = try await device.resolve("/Internal shared storage/DCIM").object!
try await device.downloadTree(dcim, into: URL(filePath: "/Users/me/Pictures")) { file, done, total in
    print(file, done, total)
}
```

### Uploading

```swift
let music = try await device.resolve("/Internal shared storage/Music")

// A single file
let uploaded = try await device.upload(from: URL(filePath: "/Users/me/song.mp3"),
                                       to: music.parentHandle, storage: music.storage!.id) { done, total in
    print(done, "/", total)
}

// Bytes from memory
try await device.upload(data: Data("hello".utf8), name: "hello.txt",
                        to: music.parentHandle, storage: music.storage!.id)

// A whole folder, recursively (merges into existing folders)
try await device.uploadTree(URL(filePath: "/Users/me/Album"),
                            to: music.parentHandle, storage: music.storage!.id)
```

### Partial reads (64-bit on Android)

```swift
let video = try await device.resolve("/Internal shared storage/Movies/big.mkv").object!
let header = try await device.read(video.handle, offset: 0, length: 64)
let tail   = try await device.read(video.handle, offset: video.size - 1024, length: 1024)
```

Uses Android's `GetPartialObject64` (0x95C1) when available and falls back to PTP
`GetPartialObject` (32-bit offsets) elsewhere.

### Managing files

```swift
let docs = try await device.resolve("/Internal shared storage/Documents")
let sid = docs.storage!.id

let folder = try await device.createFolder(named: "Invoices", in: docs.parentHandle, storage: sid)
try await device.rename(uploaded.handle, to: "renamed.mp3")
try await device.move(uploaded.handle, toStorage: sid, parent: folder.handle)
let copyHandle = try await device.copy(uploaded.handle, toStorage: sid, parent: docs.parentHandle)
try await device.delete(copyHandle)
```

### Editing files in place (Android)

```swift
let log = try await device.resolve("/Internal shared storage/Download/log.txt").object!

// BeginEditObject … EndEditObject; EndEditObject is always sent, even if the body throws
try await device.withEditing(log.handle) { device in
    try device.writePartial(log.handle, at: log.size, data: Data("appended line\n".utf8))  // SendPartialObject
    try device.truncate(log.handle, to: log.size + 14)                                       // TruncateObject
}
```

On devices without the Android extensions these calls throw `MTPError.operationNotSupported`.

### Events

```swift
Task {
    for await event in await device.events() {
        switch event.code {
        case .objectAdded:   print("New object", event.parameters.first ?? 0)
        case .objectRemoved: print("Removed", event.parameters.first ?? 0)
        case .storeFull:     print("Phone is full!")
        default:             print(event)
        }
    }
}
```

Any number of subscribers can listen at once; cached listings are invalidated automatically.

### Cancellation

```swift
let transfer = Task {
    try await device.download(video.handle, to: URL(filePath: "/tmp/big.mkv"), expectedSize: video.size)
}

// Later…
transfer.cancel()   // sends the USB Cancel Request, waits for the device to be ready, removes the partial file
```

### Error handling

```swift
do {
    let device = try await MTPDevice.connect(descriptor)
    _ = try await device.resolve("/Internal shared storage/Nope")
} catch MTPError.deviceBusy(let advice) {
    print(advice)                             // explains ptpcamerad and how to free the phone
} catch MTPError.notFound(let path) {
    print("Missing:", path)
} catch MTPError.response(let code, let op) {
    print("\(op) failed with \(code)")        // e.g. "DeleteObject failed with AccessDenied"
} catch MTPError.disconnected {
    print("Cable unplugged")
} catch {
    print(error.localizedDescription)
}
```

### Testing with the virtual phone

```swift
import Testing
import MTPKit

@Test func uploadsAndReadsBack() async throws {
    let phone = VirtualResponder.samplePhone()              // Android profile, sample photos and folders
    phone.add("notes.txt", in: "Documents", data: Data("hi".utf8))

    let device = try await MTPDevice.virtual(phone)
    let notes = try await device.resolve("/Internal shared storage/Documents/notes.txt").object!
    #expect(try await device.downloadData(notes.handle) == Data("hi".utf8))
}
```

Profiles: `.android` (all extensions), `.genericMTP` (MTP without Android ops) and `.plainPTP`
(a camera-like PTP device): `VirtualResponder.samplePhone(profile: .plainPTP)`.

### Going low-level

Every PTP/MTP operation can be issued directly, and any transport can be plugged in:

```swift
// Raw transaction with a device → host data phase
let (bytes, response) = try await device.transactData(.getObjectHandles, [storageID, 0, MTPObject.rootHandle])
var reader = ByteReader(bytes)
let handles: [UInt32] = try reader.readArray()

// Custom transport (e.g. MTP over TCP/IP)
final class MyTransport: MTPTransport { /* send(command:), sendData, receiveData, … */ }
let custom = MTPDevice(transport: MyTransport())
try await custom.openSession()
```

---

## Protocol coverage

✅ high-level API in MTPKit · 🔧 defined and available through `transact(_:_:)` · — not applicable

### PTP operations (ISO 15740)

| Code | Operation | Status | MTPKit API |
|---|---|:-:|---|
| 0x1001 | GetDeviceInfo | ✅ | `getDeviceInfo()`, `deviceInfo` |
| 0x1002 | OpenSession | ✅ | `openSession()` (recovers from `SessionAlreadyOpen`) |
| 0x1003 | CloseSession | ✅ | `close()` |
| 0x1004 | GetStorageIDs | ✅ | `storageIDs()`, `storages()` |
| 0x1005 | GetStorageInfo | ✅ | `storageInfo(_:)` |
| 0x1006 | GetNumObjects | 🔧 | |
| 0x1007 | GetObjectHandles | ✅ | `objectHandles(storage:format:parent:)` |
| 0x1008 | GetObjectInfo | ✅ | `objectInfo(_:)`, `object(_:)` |
| 0x1009 | GetObject | ✅ | `download(_:to:)`, `downloadData(_:)` |
| 0x100A | GetThumb | ✅ | `thumbnail(_:)` |
| 0x100B | DeleteObject | ✅ | `delete(_:)` |
| 0x100C | SendObjectInfo | ✅ | `upload(…)`, `createFolder(…)` |
| 0x100D | SendObject | ✅ | `upload(…)` |
| 0x100E | InitiateCapture | 🔧 | |
| 0x100F | FormatStore | 🔧 | |
| 0x1010 | ResetDevice | 🔧 | |
| 0x1011 | SelfTest | 🔧 | |
| 0x1012 | SetObjectProtection | 🔧 | |
| 0x1013 | PowerDown | 🔧 | |
| 0x1014 | GetDevicePropDesc | ✅ | `devicePropertyDescription(_:)` |
| 0x1015 | GetDevicePropValue | ✅ | `devicePropertyValue(_:)` |
| 0x1016 | SetDevicePropValue | ✅ | `setDevicePropertyValue(_:_:)` |
| 0x1017 | ResetDevicePropValue | 🔧 | |
| 0x1018 | TerminateOpenCapture | 🔧 | |
| 0x1019 | MoveObject | ✅ | `move(_:toStorage:parent:)` |
| 0x101A | CopyObject | ✅ | `copy(_:toStorage:parent:)` |
| 0x101B | GetPartialObject | ✅ | `read(_:offset:length:)` (fallback) |
| 0x101C | InitiateOpenCapture | 🔧 | |

### MTP 1.1 operations

| Code | Operation | Status | MTPKit API |
|---|---|:-:|---|
| 0x9801 | GetObjectPropsSupported | ✅ | `objectPropertiesSupported(format:)` |
| 0x9802 | GetObjectPropDesc | ✅ | `objectPropertyDescription(_:format:)` |
| 0x9803 | GetObjectPropValue | ✅ | `objectPropertyValue(_:_:type:)` |
| 0x9804 | SetObjectPropValue | ✅ | `setObjectPropertyValue(_:_:_:)`, `rename(_:to:)` |
| 0x9805 | GetObjectPropList | ✅ | `objectPropertyList(_:…)`, fast `children(of:storage:)` |
| 0x9806 | SetObjectPropList | 🔧 | |
| 0x9807 | GetInterdependentPropDesc | 🔧 | |
| 0x9808 | SendObjectPropList | ✅ | `upload(…)` on non-Android devices (64-bit sizes) |
| 0x9810 | GetObjectReferences | 🔧 | |
| 0x9811 | SetObjectReferences | 🔧 | |
| 0x9820 | Skip | 🔧 | |

### Android vendor extensions

Enabled only when `DeviceInfo.vendorExtensionDesc` contains `android.com` **and** the opcode is
listed in `operationsSupported`. Otherwise the call throws `MTPError.operationNotSupported`.

| Code | Operation | Status | MTPKit API |
|---|---|:-:|---|
| 0x95C1 | GetPartialObject64 | ✅ | `read(_:offset:length:)` (64-bit offsets) |
| 0x95C2 | SendPartialObject | ✅ | `writePartial(_:at:data:)`, `writePartial(_:at:from:…)` |
| 0x95C3 | TruncateObject | ✅ | `truncate(_:to:)` |
| 0x95C4 | BeginEditObject | ✅ | `beginEdit(_:)`, `withEditing(_:_:)` |
| 0x95C5 | EndEditObject | ✅ | `endEdit(_:)`, `withEditing(_:_:)` (always sent, even on error) |

### Events

| Code | Event | | Code | Event |
|---|---|---|---|---|
| 0x4001 | CancelTransaction | | 0x4009 | RequestObjectTransfer |
| 0x4002 | ObjectAdded | | 0x400A | StoreFull |
| 0x4003 | ObjectRemoved | | 0x400B | DeviceReset |
| 0x4004 | StoreAdded | | 0x400C | StorageInfoChanged |
| 0x4005 | StoreRemoved | | 0x400D | CaptureComplete |
| 0x4006 | DevicePropChanged | | 0x400E | UnreportedStatus |
| 0x4007 | ObjectInfoChanged | | 0xC801 | ObjectPropChanged |
| 0x4008 | DeviceInfoChanged | | 0xC802 / 0xC803 | ObjectPropDescChanged / ObjectReferencesChanged |

All events are delivered through `events()`. Object and storage events also invalidate MTPKit's
listing caches.

### Datasets, codes and datatypes

| Area | Coverage |
|---|---|
| Datasets | ✅ DeviceInfo, StorageInfo, ObjectInfo, DevicePropDesc, ObjectPropDesc (range/enum forms), ObjectPropList: decode **and** encode |
| Datatypes | ✅ INT8…INT128, UINT8…UINT128, all array types, STR (UTF-16, ≤ 254 units, no split surrogates) |
| Date/time | ✅ `YYYYMMDDThhmmss[.s][Z\|±hhmm]` ↔ `Date` |
| Response codes | ✅ all PTP (0x2001–0x2020) and MTP (0xA801–0xA80C) with names |
| Object formats | ✅ 60+ formats (images, audio, video, documents, playlists), file-extension mapping |
| Properties | ✅ 100+ object (0xDCxx, 0xDDxx…) and device (0x50xx, 0xD4xx) property codes with names |

### USB transport

| Feature | Status |
|---|:-:|
| Generic container framing (command / data / response / event) | ✅ |
| Bulk IN/OUT data, interrupt IN events | ✅ |
| Streaming in 1 MiB chunks; first OUT transfer = header + first packet (Android `MtpServer` compatible) | ✅ |
| Zero-length packet when a transfer ends on a packet boundary | ✅ |
| Data phases > 4 GiB (`0xFFFFFFFF` length sentinel) | ✅ |
| Reads capped to the declared length (robust against devices that omit the ZLP) | ✅ |
| Still Image class requests: Cancel (0x64), Device Reset (0x66), Get Device Status (0x67) | ✅ |
| Stall recovery (clear halt) | ✅ |
| Detection: Still Image class 6/1/1, interface named "MTP", Microsoft OS descriptors ("MSFT100" + compat ID "MTP") | ✅ |
| Exclusive access with `ptpcamerad` seize fallback and a clear error | ✅ |
| Hot-plug (IOKit matching notifications) | ✅ |
| Transaction ID management, stale-response discarding | ✅ |

### Not implemented

- **Responder role**: MTPKit is a host (initiator). It doesn't make the Mac look like an MTP device.
- **MTP/IP** (MTP over Wi-Fi). The transport layer is pluggable, so this can be added.
- **MTPZ** (the DRM extension used by some Zune-era devices).
- **Playlists and object references** in the high-level API (available through `transact`).
- **Camera capture workflows** (InitiateCapture and friends) in the high-level API.

---

## Architecture

```
┌──────────────────────────────────────────────────────────────┐
│  mtp (CLI)                    MTP Browser (SwiftUI)          │
├──────────────────────────────────────────────────────────────┤
│  FileSystem   paths · resolve · downloadTree · uploadTree    │
│  Session      MTPDevice actor · transactions · events        │
├──────────────────────────────────────────────────────────────┤
│  Transport    MTPTransport protocol · data sources/sinks     │
│     ├─ USBTransport      IOUSBHost pipes, class requests     │
│     └─ VirtualTransport  in-memory Android responder         │
├──────────────────────────────────────────────────────────────┤
│  Protocol     codes · codec · containers · datasets          │
└──────────────────────────────────────────────────────────────┘
```

```
Sources/MTPKit/
  Protocol/Codes/      OperationCode, ResponseCode, EventCode, ObjectFormat, property codes,
                       DataType, AndroidExtensions (0x95C1–0x95C5)
  Protocol/Codec/      ByteWriter/ByteReader (LE ints incl. 128-bit, PTP strings & arrays),
                       MTPValue (all datatypes), MTPDateTime
  Protocol/Container   USB generic container framing (command/data/response/event)
  Protocol/Datasets/   DeviceInfo, StorageInfo, ObjectInfo, DevicePropDesc, ObjectPropDesc,
                       ObjectPropList
  Transport/           MTPTransport protocol, streaming data sources/sinks
  Transport/USB/       USBDeviceLocator (IORegistry matching + hot-plug), USBTransport
                       (IOUSBHost bulk/interrupt pipes, Still Image class requests),
                       Microsoft OS descriptor probing
  Session/             MTPDevice actor (transactions + high-level API), errors, models
  FileSystem/          Path resolution, recursive upload/download
  Virtual/             In-memory Android-style responder + transport (tests & demo)
Sources/mtp/           Command-line tool (hand-written argument parser)
Sources/MTPBrowser/    SwiftUI app
Tests/MTPKitTests/     Codec, protocol and end-to-end device tests
```

**Design notes**

- **Concurrency.** `MTPDevice` is an actor with a custom executor backed by its own serial dispatch
  queue, so blocking USB I/O never ties up Swift's cooperative thread pool, and transactions are
  serialized by construction. Everything compiles cleanly under Swift 6 strict concurrency.
- **Transactions.** IDs start at 0 for GetDeviceInfo/OpenSession, then count up and wrap safely.
  Stale responses from timed-out transactions are discarded. A session left open by a previous
  client (`SessionAlreadyOpen`) is closed and reopened.
- **Listing.** One `GetObjectPropList` (depth 1, all properties) per folder when supported, with
  Android's quirks handled (it also returns the folder itself and, at the root, children of every
  storage). Otherwise it falls back to `GetObjectHandles` + `GetObjectInfo`.
- **Uploads.** `SendObjectInfo` + `SendObject` on Android (which doesn't implement
  `SendObjectPropList`); `SendObjectPropList` elsewhere for 64-bit sizes. A failed upload deletes
  the zero-length placeholder it created.
- **Cancellation.** Cancelling the Swift `Task` sends the Still Image *Cancel Request* (0x64), aborts
  the pipes, then polls *Get Device Status* (0x67) until the device is ready, clearing stalls.

---

## Testing

```bash
swift test
```

54 tests run in seconds and need no hardware:

| Suite | What it covers |
|---|---|
| `CodecTests` | Integers incl. 128-bit, strings (empty, emoji, surrogate pairs, 254-unit limit), arrays, dates, `MTPValue` |
| `ProtocolTests` | Container framing, the 4 GiB sentinel, dataset round-trips, Microsoft OS descriptors, path parsing |
| `DeviceTests` | End-to-end against the virtual phone: sessions, listing, upload/download byte-exact, rename/move/copy/delete, partial reads, Android editing, events, cancellation, `SessionAlreadyOpen` recovery, unsupported-operation gating on `.genericMTP` and `.plainPTP` |

To try the tools without a phone, use `mtp --virtual …` or `open "MTP Browser.app" --args --demo`.

---

## Troubleshooting

<details>
<summary><b>The device is busy / <code>ptpcamerad</code></b></summary>

macOS's photo import daemon (`ptpcamerad`, used by Image Capture and Photos) claims PTP/MTP devices
as soon as they're plugged in. MTPKit asks IOKit to seize the interface. If macOS refuses, you'll
see `MTPError.deviceBusy` with instructions.

Fix:

1. Quit **Image Capture** and **Photos**.
2. Run `killall ptpcamerad` (it restarts on demand, which is harmless).
3. Unplug and replug the phone, then retry.

In Image Capture, setting *"Connecting this phone opens: No application"* also helps.
</details>

<details>
<summary><b>My phone doesn't show up in <code>mtp devices</code></b></summary>

- **Unlock the phone.** Android hides its storage while the screen is locked.
- Pull down the notification shade, tap the USB notification and choose **File transfer / Android
  Auto**. "Charging only" and "PTP" modes expose less or nothing.
- Try another cable. Many cables are charge-only. Avoid unpowered hubs.
- Run `mtp -v devices` to see what MTPKit finds.
- Some vendor devices only identify themselves through Microsoft OS descriptors. Try
  `mtp --probe-msos devices`.
- Check **System Information ▸ USB** to see whether macOS sees the phone at all.
</details>

<details>
<summary><b>The phone is listed but shows no storage or empty folders</b></summary>

The phone was probably locked when the session opened, or you haven't confirmed the "Allow access
to phone data?" prompt. Unlock it, accept the prompt, then refresh (⌘R in MTP Browser) or reconnect.
</details>

<details>
<summary><b>Transfers time out or stall</b></summary>

- Keep the screen awake during very large transfers. Some phones throttle USB when idle.
- Use a direct port rather than a hub or dock.
- Cancel and retry: cancellation resets the device's transaction state.
- If the device keeps answering with stale data, unplug it for a few seconds. MTPKit discards
  responses from timed-out transactions, but some firmware needs a full reset.
</details>

<details>
<summary><b><code>SessionAlreadyOpen</code> or the phone stops responding after another app used it</b></summary>

MTPKit recovers from `SessionAlreadyOpen` automatically. If another app (Android File Transfer,
OpenMTP, a camera importer) is *still* connected, quit it first: only one process can own the USB
interface at a time.
</details>

<details>
<summary><b>Large files (> 4 GiB)</b></summary>

Handled in both directions by design (verified with the virtual phone). Downloads use the `0xFFFFFFFF` length sentinel. On Android, uploads
go through `SendObjectInfo`, whose size field is 32-bit, so Android derives the size from the data
phase itself. Make sure the target storage is not formatted as FAT32 (e.g. some SD cards), which
can't hold files over 4 GiB.
</details>

<details>
<summary><b>Using MTPKit from a sandboxed app</b></summary>

Add the USB entitlement to your app:

```xml
<key>com.apple.security.device.usb</key>
<true/>
```

`MTP Browser` and `mtp` aren't sandboxed, so they don't need it.
</details>

<details>
<summary><b>Android editing operations throw <code>operationNotSupported</code></b></summary>

The device doesn't advertise `android.com` in its vendor extension string, or doesn't list the
opcode. Run `mtp info` and check the *Vendor ext.* line and the `[Android extension]` entries.
Cameras and some non-Android players only implement standard PTP/MTP.
</details>

<details>
<summary><b>Reporting a bug</b></summary>

Please include the output of:

```bash
mtp -v info
mtp -v ls -l /
sw_vers
```

plus the phone model and Android version.
</details>

---

## FAQ

**Does it need a kernel extension or System Extension?**
No. IOUSBHost is a user-space framework. Nothing gets installed.

**Does it work with iPhones?**
iPhones expose a PTP camera interface for photos, which MTPKit can read in principle, but iOS isn't
an MTP device. MTPKit targets Android phones and other MTP devices.

**Does it work with cameras, e-readers, media players?**
Anything that speaks PTP or MTP over USB should work. Android-only features are switched off
automatically.

**Can I use it in an App Store app?**
It uses only public Apple APIs. Sandboxed apps need the USB entitlement (see
[Troubleshooting](#troubleshooting)).

**Is it fast?**
Listings take one round trip per folder on Android, and data streams in 1 MiB USB transfers, so
throughput is limited by the phone's storage and USB link, not by MTPKit.

---

## Known limitations and roadmap

MTP Browser is young. Everything above is implemented and tested against the virtual phone, but **it
hasn't yet been tested on a wide range of real hardware**. Your reports are the most valuable
contribution right now.

- [ ] Hardware compatibility matrix (Pixel, Samsung, Xiaomi, OnePlus, Kindle, cameras…)
- [ ] Unit tests for USB edge cases using simulated endpoints
- [ ] MTP/IP transport (Wi-Fi)
- [ ] Playlist and object-reference helpers
- [ ] Finder integration via a File Provider extension
- [ ] Thumbnail grid view in MTP Browser
- [ ] Notarized binary releases and a Homebrew formula

---

## Contributing

Contributions are very welcome, whether that's code, documentation, or simply trying it with your
phone and telling us what happened.

1. Fork [the repository](https://github.com/gloomy-rebel/MTP-Browser) and create a branch.
2. `swift build && swift test`. All tests must pass with zero warnings.
3. For protocol changes, add a test against `VirtualResponder` (extend it if needed).
4. Open a pull request that describes the change and, for hardware fixes, the device you tested on.

Bug reports: [open an issue](https://github.com/gloomy-rebel/MTP-Browser/issues) (see [Reporting a bug](#troubleshooting) for what to include).

---

## License

MTP Browser is released under the [MIT License](LICENSE).

---

## Acknowledgements

- **ISO 15740** (PTP) and the **USB-IF MTP 1.1** and **Still Image Capture Device** class
  specifications, the foundation of everything here.
- The **Android Open Source Project**'s `MtpServer`, the behavioural reference for Android's
  vendor extensions and quirks.
- **[Claude](https://www.anthropic.com/claude)** by Anthropic, my pair programmer from the first
  opcode to the last line of this README.
- Everyone who has ever plugged an Android phone into a Mac and wished it just worked. This one's
  for you.

<div align="center">
<br>
<sub>Made with ❤️, Swift, and a lot of USB packets.</sub>
</div>
