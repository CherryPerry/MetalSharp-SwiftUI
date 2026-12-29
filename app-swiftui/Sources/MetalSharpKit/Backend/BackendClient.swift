import Foundation

final class BackendClient: @unchecked Sendable {
    static let defaultTimeout: TimeInterval = 30
    static let launchTimeout: TimeInterval = 600

    let socketPath: String
    private let lock = NSLock()
    private var token: String?

    init(socketPath: String, token: String? = nil) {
        self.socketPath = socketPath
        self.token = token
    }

    func setToken(_ token: String?) {
        lock.lock()
        self.token = token
        lock.unlock()
    }

    func currentToken() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return token
    }

    /// Blocking request. A response with `ok:false` is returned so callers can surface its `error`.
    func request(
        method: String,
        path: String,
        body: [String: Any]? = nil,
        timeout: TimeInterval = defaultTimeout
    ) throws -> [String: Any] {
        guard path.hasPrefix("/"), !path.hasPrefix("//"), path.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw BackendError.invalidRoute
        }
        var headers: [String: String] = [:]
        if let token = currentToken() {
            headers["X-MetalSharp-Client-Token"] = token
        }
        var payload: Data?
        if method == "POST" {
            headers["Content-Type"] = "application/json"
            payload = JSON.data(from: body ?? [:])
        } else if method != "GET" {
            throw BackendError.transport("Unsupported method")
        }
        let response = try UnixHTTP.request(
            socketPath: socketPath,
            method: method,
            path: path,
            headers: headers,
            body: payload,
            timeout: timeout
        )
        var value = JSON.object(from: response.body)
        if !(200..<300).contains(response.status) && value["ok"] as? Bool != false {
            return ["ok": false, "error": "Backend returned HTTP \(response.status)"]
        }
        if value.isEmpty && response.body.isEmpty {
            value = [:]
        }
        return JSON.unwrap(value)
    }

    func getBytes(path: String, timeout: TimeInterval = defaultTimeout) -> Data? {
        guard path.hasPrefix("/"), !path.hasPrefix("//") else { return nil }
        var headers: [String: String] = [:]
        if let token = currentToken() {
            headers["X-MetalSharp-Client-Token"] = token
        }
        guard let response = try? UnixHTTP.request(
            socketPath: socketPath,
            method: "GET",
            path: path,
            headers: headers,
            body: nil,
            timeout: timeout
        ), response.status == 200, !response.body.isEmpty else {
            return nil
        }
        return response.body
    }

    func requireOK(_ value: [String: Any], fallback: String) throws -> [String: Any] {
        if JSON.isOK(value) { return value }
        throw BackendError.transport(JSON.errorText(value) ?? fallback)
    }
}
