import Darwin
import Foundation

enum UnixHTTP {
    struct Response {
        var status: Int
        var headers: [String: String]
        var body: Data
    }

    static func request(
        socketPath: String,
        method: String,
        path: String,
        headers: [String: String],
        body: Data?,
        timeout: TimeInterval
    ) throws -> Response {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw BackendError.transport("Could not create Unix socket") }
        defer { close(fd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: addr.sun_path) else {
            throw BackendError.transport("MetalSharp home path is too long for the backend socket")
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { buffer in
            buffer.initializeMemory(as: UInt8.self, repeating: 0)
            for (index, byte) in pathBytes.enumerated() {
                buffer[index] = byte
            }
        }

        var tv = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - floor(timeout)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let connected = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else {
            throw BackendError.transport(String(cString: strerror(errno)))
        }

        var request = "\(method) \(path) HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n"
        for (key, value) in headers {
            request += "\(key): \(value)\r\n"
        }
        if let body {
            request += "Content-Length: \(body.count)\r\n"
        }
        request += "\r\n"
        var payload = Data(request.utf8)
        if let body { payload.append(body) }
        try writeAll(fd: fd, data: payload)

        let raw = try readAll(fd: fd)
        return try parse(raw)
    }

    private static func writeAll(fd: Int32, data: Data) throws {
        try data.withUnsafeBytes { buffer in
            var sent = 0
            let total = buffer.count
            while sent < total {
                let n = Darwin.write(fd, buffer.baseAddress!.advanced(by: sent), total - sent)
                if n < 0 {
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

    static func parse(_ raw: Data) throws -> Response {
        guard let separator = raw.range(of: Data("\r\n\r\n".utf8)) else {
            throw BackendError.transport("Backend returned a malformed HTTP response")
        }
        let headerData = raw.subdata(in: raw.startIndex..<separator.lowerBound)
        let body = raw.subdata(in: separator.upperBound..<raw.endIndex)
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            throw BackendError.transport("Backend returned a malformed HTTP response")
        }
        let lines = headerText.split(separator: "\r\n", omittingEmptySubsequences: false)
        guard let statusLine = lines.first else {
            throw BackendError.transport("Backend returned a malformed HTTP response")
        }
        let parts = statusLine.split(separator: " ")
        guard parts.count >= 2, let status = Int(parts[1]) else {
            throw BackendError.transport("Backend returned a malformed HTTP response")
        }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        var payload = body
        if let lengthText = headers["content-length"], let length = Int(lengthText), payload.count > length {
            payload = payload.prefix(length)
        }
        return Response(status: status, headers: headers, body: Data(payload))
    }
}
