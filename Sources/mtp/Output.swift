import Foundation
import MTPKit

func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

func formatBytes(_ n: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: n), countStyle: .file)
}

let dateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f
}()

func formatDate(_ date: Date?) -> String {
    date.map { dateFormatter.string(from: $0) } ?? "                "
}

/// Single-line progress bar on stderr, throttled to ~10 updates/s.
final class ProgressBar: @unchecked Sendable {
    private let lock = NSLock()
    private var lastDraw = Date.distantPast
    private var currentName = ""
    private var start = Date()
    private let enabled = isatty(STDERR_FILENO) != 0

    func update(_ name: String, _ done: UInt64, _ total: UInt64) {
        guard enabled else { return }
        lock.withLock {
            if name != currentName {
                if !currentName.isEmpty { FileHandle.standardError.write(Data("\n".utf8)) }
                currentName = name
                start = Date()
                lastDraw = .distantPast
            }
            let now = Date()
            guard now.timeIntervalSince(lastDraw) > 0.1 || (total > 0 && done >= total) else { return }
            lastDraw = now
            let elapsed = max(now.timeIntervalSince(start), 0.001)
            let rate = formatBytes(UInt64(Double(done) / elapsed)) + "/s"
            let width = 30
            var line: String
            if total > 0 {
                let fraction = min(1, Double(done) / Double(total))
                let filled = Int(fraction * Double(width))
                let bar = String(repeating: "█", count: filled) + String(repeating: "░", count: width - filled)
                line = String(format: "%@ %3.0f%% %@ / %@  %@", bar, fraction * 100, formatBytes(done), formatBytes(total), rate)
            } else {
                line = "\(formatBytes(done))  \(rate)"
            }
            let label = name.count > 32 ? "…" + name.suffix(31) : name.padding(toLength: 32, withPad: " ", startingAt: 0)
            FileHandle.standardError.write(Data("\r\u{1B}[K\(label) \(line)".utf8))
        }
    }

    func finish() {
        guard enabled else { return }
        lock.withLock {
            if !currentName.isEmpty { FileHandle.standardError.write(Data("\n".utf8)) }
            currentName = ""
        }
    }
}
