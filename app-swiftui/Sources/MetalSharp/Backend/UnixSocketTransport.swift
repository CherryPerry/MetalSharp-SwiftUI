import Darwin
import Foundation

/// HTTP over the backend's Unix socket, one request per connection.
struct UnixSocketTransport: BackendTransport {
    private static let queue = DispatchQueue(label: "dev.metalsharp.swiftui.backend", attributes: .concurrent)
    let socketPath: String

    func send(_ request: BackendRequest) async throws -> BackendResponse {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                continuation.resume(with: Result { try exchange(request) })
            }
        }
    }

    /// Whether something listens on the socket.
    static func isListening(_ socketPath: String) -> Bool {
        guard let fd = try? connect(to: socketPath) else { return false }
        close(fd)
        return true
    }

    /// A connected socket the caller closes.
    private static func connect(to socketPath: String, timeout: TimeInterval? = nil) throws -> Int32 {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: addr.sun_path) else {
            throw BackendError.transport("MetalSharp home path is too long for the backend socket")
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: pathBytes) }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw BackendError.transport("Could not create Unix socket") }
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        if let timeout {
            var tv = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - floor(timeout)) * 1_000_000))
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        }
        let connected = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else {
            let error = BackendError.transport(String(cString: strerror(errno)))
            close(fd)
            throw error
        }
        return fd
    }

    private func exchange(_ request: BackendRequest) throws -> BackendResponse {
        let fd = try Self.connect(to: socketPath, timeout: request.timeout)
        defer { close(fd) }

        var head = "\(request.method) \(request.path) HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n"
        for (key, value) in request.headers {
            head += "\(key): \(value)\r\n"
        }
        if let body = request.body {
            head += "Content-Length: \(body.count)\r\n"
        }
        head += "\r\n"
        try Self.writeAll(fd: fd, data: Data(head.utf8) + (request.body ?? Data()))
        return try Self.parse(Self.readAll(fd: fd))
    }

    private static func writeAll(fd: Int32, data: Data) throws {
        try data.withUnsafeBytes { buffer in
            var sent = 0
            let total = buffer.count
            while sent < total {
                let n = Darwin.write(fd, buffer.baseAddress!.advanced(by: sent), total - sent)
                if n < 0 {
                    if errno == EINTR { continue }
                    if errno == EAGAIN || errno == EWOULDBLOCK { throw BackendError.timeout }
                    throw BackendError.transport(String(cString: strerror(errno)))
                }
                if n == 0 { throw BackendError.transport("Backend closed the connection") }
                sent += n
            }
        }
    }

    private static func readAll(fd: Int32) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = Darwin.read(fd, &buffer, buffer.count)
            if n < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { throw BackendError.timeout }
                // Peer closed after writing; remaining bytes already read.
                if errno == EINVAL { break }
                throw BackendError.transport(String(cString: strerror(errno)))
            }
            if n == 0 { break }
            data.append(buffer, count: n)
            if data.count > 64 * 1024 * 1024 {
                throw BackendError.transport("Backend response is too large")
            }
        }
        return data
    }

    /// The backend closes the connection after the body, so everything past the headers is the body.
    static func parse(_ raw: Data) throws -> BackendResponse {
        let malformed = BackendError.transport("Backend returned a malformed HTTP response")
        guard let separator = raw.range(of: Data("\r\n\r\n".utf8)) else { throw malformed }
        let head = String(decoding: raw[raw.startIndex..<separator.lowerBound], as: UTF8.self)
        let parts = head.prefix { !$0.isNewline }.split(separator: " ")
        guard parts.count >= 2, let status = Int(parts[1]) else { throw malformed }
        return BackendResponse(status: status, body: Data(raw[separator.upperBound...]))
    }
}
