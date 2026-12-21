import Darwin
import Foundation

public enum IPCClient {
    public static func send(_ request: IPCRequest, timeoutSeconds: TimeInterval = 5) throws -> IPCResponse {
        let socketPath = MacChillPaths.socketPath
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        defer { Darwin.close(fd) }

        let clampedTimeout = max(0.1, timeoutSeconds)
        var timeout = timeval(
            tv_sec: Int(clampedTimeout),
            tv_usec: Int32((clampedTimeout - floor(clampedTimeout)) * 1_000_000)
        )
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: addr.sun_path) else {
            throw NSError(
                domain: "MacChillIPC",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Socket path too long"]
            )
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { rawBuf in
            for (i, b) in pathBytes.enumerated() {
                rawBuf[i] = b
            }
            rawBuf[pathBytes.count] = 0
        }

        let connectRc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(fd, saPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectRc == 0 else {
            let err = errno
            throw NSError(
                domain: "MacChillIPC",
                code: Int(err),
                userInfo: [
                    NSLocalizedDescriptionKey: "Cannot connect to macchilld at \(socketPath) (errno=\(err)). Is the LaunchAgent running?"
                ]
            )
        }

        let encoder = JSONEncoder()
        var payload = try encoder.encode(request)
        payload.append(0x0A)
        try payload.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            var sent = 0
            while sent < payload.count {
                let n = Darwin.write(fd, base.advanced(by: sent), payload.count - sent)
                if n <= 0 {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
                sent += n
            }
        }

        var respData = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        var gotTerminator = false
        while true {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0 {
                let err = errno
                if err == EINTR { continue }
                if err == EAGAIN || err == EWOULDBLOCK {
                    throw NSError(
                        domain: "MacChillIPC",
                        code: Int(err),
                        userInfo: [
                            NSLocalizedDescriptionKey: "Timed out after \(Int(clampedTimeout))s waiting for macchilld"
                        ]
                    )
                }
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
            }
            if n == 0 { break }
            respData.append(contentsOf: chunk[0..<n])
            if respData.contains(0x0A) {
                gotTerminator = true
                break
            }
        }

        guard !respData.isEmpty else {
            throw NSError(
                domain: "MacChillIPC",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "macchilld closed the connection without a response"]
            )
        }
        guard gotTerminator else {
            throw NSError(
                domain: "MacChillIPC",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "macchilld closed the connection before completing the response"]
            )
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(IPCResponse.self, from: respData)
    }
}
