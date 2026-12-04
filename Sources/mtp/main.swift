import Foundation
import MTPKit

setvbuf(stdout, nil, _IOLBF, 0)
signal(SIGPIPE, SIG_IGN)

do {
    let cli = try CLI(Array(CommandLine.arguments.dropFirst()))
    try await cli.run()
    exit(0)
} catch {
    printError("mtp: \(error.localizedDescription)")
    exit(1)
}
