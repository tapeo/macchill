import AppKit
import Darwin
import Foundation
import MacChillCore

let shadowFlag = CommandLine.arguments.contains("--shadow")

do {
    let config = try MacChillConfig.loadOrCreate(shadowIfMissing: shadowFlag)
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)

    let daemon = MacChillDaemon(config: config)
    try daemon.start()

    // Handle SIGTERM / SIGINT cleanly so assertions & disablesleep are always released.
    signal(SIGTERM, SIG_IGN)
    signal(SIGINT, SIG_IGN)

    let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    sigtermSource.setEventHandler {
        daemon.shutdown()
        exit(0)
    }
    sigtermSource.resume()

    let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    sigintSource.setEventHandler {
        daemon.shutdown()
        exit(0)
    }
    sigintSource.resume()

    RunLoop.main.run()
} catch {
    fputs("macchilld fatal error: \(error)\n", stderr)
    exit(1)
}
