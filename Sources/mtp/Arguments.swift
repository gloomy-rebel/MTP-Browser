import Foundation

/// Minimal argument parser: `--name value`, `--flag`, `-abc` short flags, and positionals.
struct Arguments {
    var positionals: [String] = []
    private var options: [String: String] = [:]
    private var flags: Set<String> = []

    static let valueOptions: Set<String> = ["device", "offset", "length"]

    init(_ argv: [String]) throws {
        var i = 0
        var onlyPositionals = false
        while i < argv.count {
            let arg = argv[i]
            i += 1
            if onlyPositionals || arg == "-" || !arg.hasPrefix("-") {
                positionals.append(arg)
            } else if arg == "--" {
                onlyPositionals = true
            } else if arg.hasPrefix("--") {
                var name = String(arg.dropFirst(2))
                var value: String?
                if let eq = name.firstIndex(of: "=") {
                    value = String(name[name.index(after: eq)...])
                    name = String(name[..<eq])
                }
                if Self.valueOptions.contains(name) {
                    if value == nil {
                        guard i < argv.count else { throw CLIError.usage("--\(name) needs a value") }
                        value = argv[i]
                        i += 1
                    }
                    options[name] = value
                } else {
                    flags.insert(name)
                }
            } else {
                for ch in arg.dropFirst() { flags.insert(String(ch)) }
            }
        }
    }

    func flag(_ names: String...) -> Bool { names.contains { flags.contains($0) } }
    func option(_ name: String) -> String? { options[name] }

    func integer(_ name: String) throws -> UInt64? {
        guard let s = options[name] else { return nil }
        guard let v = parseSize(s) else { throw CLIError.usage("--\(name): invalid number \"\(s)\"") }
        return v
    }

    func positional(_ i: Int, _ what: String) throws -> String {
        guard i < positionals.count else { throw CLIError.usage("missing \(what)") }
        return positionals[i]
    }
}

/// Parses "1234", "0x400", "16k", "4M", "2G".
func parseSize(_ s: String) -> UInt64? {
    let lower = s.lowercased()
    if lower.hasPrefix("0x") { return UInt64(lower.dropFirst(2), radix: 16) }
    let multipliers: [Character: UInt64] = ["k": 1 << 10, "m": 1 << 20, "g": 1 << 30]
    if let last = lower.last, let m = multipliers[last], let v = UInt64(lower.dropLast()) { return v * m }
    return UInt64(lower)
}

enum CLIError: Error, LocalizedError {
    case usage(String)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .usage(let s): "\(s)\nRun `mtp help` for usage."
        case .failed(let s): s
        }
    }
}
