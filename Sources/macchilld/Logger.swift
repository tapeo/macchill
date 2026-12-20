import Foundation
import MacChillCore

final class Logger: @unchecked Sendable {
    static let shared = Logger()
    private let queue = DispatchQueue(label: "dev.corami.macchill.logger")
    private let formatter: ISO8601DateFormatter

    private init() {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        self.formatter = f
    }

    func log(_ level: String, _ message: String) {
        let ts = formatter.string(from: Date())
        let line = "[\(ts)] [\(level)] \(message)\n"
        queue.async {
            if let data = line.data(using: .utf8) {
                let url = MacChillPaths.logFile
                if FileManager.default.fileExists(atPath: url.path) {
                    if let handle = try? FileHandle(forWritingTo: url) {
                        defer { try? handle.close() }
                        _ = try? handle.seekToEnd()
                        try? handle.write(contentsOf: data)
                    }
                } else {
                    try? FileManager.default.createDirectory(
                        at: url.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try? data.write(to: url)
                }
            }
            fputs(line, stderr)
        }
    }

    func info(_ message: String) { log("INFO", message) }
    func warn(_ message: String) { log("WARN", message) }
    func error(_ message: String) { log("ERROR", message) }
}
