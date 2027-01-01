import Foundation
import Synchronization
import XCTest
@testable import MetalSharp

/// An in-memory backend. Routes without a handler answer `{"ok": true}`.
final class FakeBackend: BackendTransport, Sendable {
    struct Call {
        var method: String
        var path: String
        var headers: [String: String]
        var body: [String: Any]
        var timeout: TimeInterval

        var route: String { "\(method) \(path.split(separator: "?").first ?? "")" }
    }

    typealias Handler = (Call) throws -> [String: Any]

    private struct State: @unchecked Sendable {
        var handlers: [String: Handler] = [:]
        var recorded: [Call] = []
        var raw: [String: BackendResponse] = [:]
        var held: [String: [CheckedContinuation<Void, Never>]] = [:]
    }

    private let state = Mutex(State())

    var client: BackendClient { BackendClient(transport: self) }

    var calls: [Call] { state.withLock { $0.recorded } }

    func calls(_ route: String) -> [Call] { calls.filter { $0.route == route } }

    func on(_ route: String, _ handler: @escaping Handler) {
        state.withLock { $0.handlers[route] = handler }
    }

    func reply(_ route: String, _ fields: [String: Any] = [:]) {
        on(route) { _ in ["ok": true].merging(fields) { _, new in new } }
    }

    func reject(_ route: String, _ message: String? = nil) {
        on(route) { _ in message.map { ["ok": false, "error": $0] } ?? ["ok": false] }
    }

    func fail(_ route: String, _ error: BackendError = .timeout) {
        on(route) { _ in throw error }
    }

    func respond(_ route: String, status: Int, body: String) {
        respond(route, status: status, data: Data(body.utf8))
    }

    func respond(_ route: String, status: Int, data: Data) {
        state.withLock { $0.raw[route] = BackendResponse(status: status, body: data) }
    }

    /// Keeps requests to `route` waiting until `release`.
    func hold(_ route: String) { state.withLock { $0.held[route] = [] } }

    func release(_ route: String) {
        let waiting = state.withLock { $0.held.removeValue(forKey: route) } ?? []
        waiting.forEach { $0.resume() }
    }

    func send(_ request: BackendRequest) async throws -> BackendResponse {
        let call = Call(
            method: request.method,
            path: request.path,
            headers: request.headers,
            body: Self.object(request.body),
            timeout: request.timeout
        )
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let waiting = state.withLock { current in
                current.recorded.append(call)
                guard current.held[call.route] != nil else { return false }
                current.held[call.route]?.append(continuation)
                return true
            }
            if !waiting { continuation.resume() }
        }
        if let response = state.withLock({ $0.raw[call.route] }) { return response }
        let handler = state.withLock { $0.handlers[call.route] }
        let reply = try handler?(call) ?? ["ok": true]
        return BackendResponse(status: 200, body: try JSONSerialization.data(withJSONObject: reply))
    }

    private static func object(_ data: Data?) -> [String: Any] {
        guard let data, let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return value
    }

    /// Keeps tuning in memory and answers saves with the whole of it, as the backend does.
    func storeTuning(_ initial: [String: Any] = [:]) { store("/game-tuning", initial) }

    func storeConfig(_ initial: [String: Any] = [:]) { store("/config", initial) }

    private func store(_ path: String, _ initial: [String: Any]) {
        var stored = initial
        on("GET \(path)") { _ in ["ok": true].merging(stored) { _, new in new } }
        on("POST \(path)") { call in
            stored.merge(call.body) { _, new in new }
            return ["ok": true].merging(stored) { _, new in new }
        }
    }
}

func programJSON(_ id: String, _ fields: [String: Any] = [:]) -> [String: Any] {
    let base: [String: Any] = ["id": id, "name": id.capitalized, "exe_path": "/games/\(id)/\(id).exe", "install_dir": "/games/\(id)", "engine": "dxmt"]
    return base.merging(fields) { _, new in new }
}

func program(_ id: String, _ fields: [String: Any] = [:]) -> SharpApp {
    let data = try! JSONSerialization.data(withJSONObject: programJSON(id, fields))
    return try! JSONDecoder().decode(SharpApp.self, from: data)
}

@MainActor
func eventually(_ what: String = "condition", file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition() {
        if ContinuousClock.now > deadline {
            XCTFail("Timed out waiting for \(what)", file: file, line: line)
            return
        }
        try? await Task.sleep(for: .milliseconds(5))
    }
}

final class FakeHost: RunningBackend, Sendable {
    let client: BackendClient
    let variant: Variant
    private let stopped = Mutex(false)

    init(_ backend: FakeBackend, variant: Variant = Variant()) {
        client = backend.client
        self.variant = variant
    }

    var isRunning: Bool { stopped.withLock { !$0 } }
    func stop() { stopped.withLock { $0 = true } }
    func terminateDetached() { stop() }
}

/// A temp user home with a `.metalsharp` folder and fake backends started in it.
final class SessionFixture: Sendable {
    let backend = FakeBackend()
    let userHome = FileManager.default.temporaryDirectory.appending(path: "ms-session-\(UUID().uuidString)")
    var home: URL { userHome.appending(path: ".metalsharp") }

    private struct State: @unchecked Sendable {
        var validation = false
        var startError: Error?
        var variant = Variant()
        var started: [FakeHost] = []
        var wineStops = 0
    }

    private let state = Mutex(State())

    var validation: Bool {
        get { state.withLock { $0.validation } }
        set { state.withLock { $0.validation = newValue } }
    }

    var startError: Error? {
        get { state.withLock { $0.startError } }
        set { state.withLock { $0.startError = newValue } }
    }

    var variant: Variant {
        get { state.withLock { $0.variant } }
        set { state.withLock { $0.variant = newValue } }
    }

    var hosts: [FakeHost] { state.withLock { $0.started } }
    var wineStopped: Int { state.withLock { $0.wineStops } }

    init(setupDone: Bool = true) {
        try? FileManager.default.createDirectory(at: userHome, withIntermediateDirectories: true)
        if setupDone { completeSetup() }
        backend.reply("GET /setup/state", ["completed": setupDone, "savedCompleted": setupDone])
    }

    deinit { try? FileManager.default.removeItem(at: userHome) }

    func completeSetup() {
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try? #"{"completed":true}"#.write(to: home.appending(path: "setup.json"), atomically: true, encoding: .utf8)
    }

    @MainActor
    func session() -> BackendSession {
        BackendSession(dependencies: .init(
            configure: { HostConfig(home: self.home, binary: self.userHome, resources: self.userHome, validation: self.validation) },
            start: { _, _ in
                if let error = self.startError { throw error }
                let host = FakeHost(self.backend, variant: self.variant)
                self.state.withLock { $0.started.append(host) }
                return host
            },
            stopWine: { _ in self.state.withLock { $0.wineStops += 1 } }
        ))
    }
}
