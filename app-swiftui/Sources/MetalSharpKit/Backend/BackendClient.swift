import Foundation

struct BackendRequest: Sendable {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data?
    var timeout: TimeInterval
}

struct BackendResponse: Sendable {
    var status: Int
    var body: Data
}

/// Carries one request to the backend. Implementations must not block the caller.
protocol BackendTransport: Sendable {
    func send(_ request: BackendRequest) async throws -> BackendResponse
}

struct UnixSocketTransport: BackendTransport {
    private static let queue = DispatchQueue(label: "dev.metalsharp.swiftui.backend", attributes: .concurrent)
    let socketPath: String

    func send(_ request: BackendRequest) async throws -> BackendResponse {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                continuation.resume(with: Result {
                    let response = try UnixHTTP.request(
                        socketPath: socketPath,
                        method: request.method,
                        path: request.path,
                        headers: request.headers,
                        body: request.body,
                        timeout: request.timeout
                    )
                    return BackendResponse(status: response.status, body: response.body)
                })
            }
        }
    }
}

/// The C backend's operations. Every failure is thrown as a `BackendError`.
struct BackendClient: Sendable {
    static let defaultTimeout: TimeInterval = 30
    static let launchTimeout: TimeInterval = 600
    /// `/setup/state` waits up to 180 seconds while the backend refreshes the Wine runtime.
    static let setupTimeout: TimeInterval = 200

    private let transport: BackendTransport
    private let token: String?

    init(transport: BackendTransport, token: String? = nil) {
        self.transport = transport
        self.token = token
    }

    init(socketPath: String, token: String? = nil) {
        self.init(transport: UnixSocketTransport(socketPath: socketPath), token: token)
    }

    fileprivate func get(_ path: String, timeout: TimeInterval = defaultTimeout) async throws -> [String: Any] {
        try Self.decode(await perform("GET", path, body: nil, timeout: timeout))
    }

    @discardableResult
    fileprivate func post(_ path: String, _ body: [String: Any] = [:], timeout: TimeInterval = defaultTimeout) async throws -> [String: Any] {
        try Self.decode(await perform("POST", path, body: JSON.data(from: body), timeout: timeout))
    }

    fileprivate func bytes(_ path: String) async -> Data? {
        guard let response = try? await perform("GET", path, body: nil, timeout: Self.defaultTimeout),
              response.status == 200, !response.body.isEmpty
        else { return nil }
        return response.body
    }

    private func perform(_ method: String, _ path: String, body: Data?, timeout: TimeInterval) async throws -> BackendResponse {
        guard path.hasPrefix("/"), !path.hasPrefix("//"),
              path.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
        else { throw BackendError.invalidRoute }
        var headers: [String: String] = [:]
        if let token { headers["X-MetalSharp-Client-Token"] = token }
        if body != nil { headers["Content-Type"] = "application/json" }
        do {
            return try await transport.send(BackendRequest(method: method, path: path, headers: headers, body: body, timeout: timeout))
        } catch let error as BackendError {
            throw error
        } catch {
            throw BackendError.transport(error.localizedDescription)
        }
    }

    static func decode(_ response: BackendResponse) throws -> [String: Any] {
        let value = JSON.object(from: response.body)
        if value["ok"] as? Bool == false {
            throw BackendError.rejected(JSON.errorText(value))
        }
        guard (200..<300).contains(response.status) else {
            throw BackendError.http(response.status, JSON.errorText(value) ?? "")
        }
        guard JSON.isOK(value) || value["data"] is [String: Any] else {
            throw BackendError.malformedReply
        }
        return JSON.unwrap(value)
    }
}

private let windowsProvider = "windows"

// MARK: Setup

extension BackendClient {
    func status(timeout: TimeInterval) async throws -> BackendStatus {
        BackendStatus(try await get("/status", timeout: timeout))
    }

    func setupState() async throws -> SetupState {
        SetupState(try await get("/setup/state", timeout: Self.setupTimeout))
    }
}

// MARK: Library

extension BackendClient {
    func programs() async throws -> [SharpApp] {
        JSON.array(try await get("/sharp-library"), "apps").compactMap(SharpApp.from)
    }

    func bottles() async throws -> [Bottle] {
        JSON.array(try await get("/bottles"), "bottles").compactMap(Bottle.from)
    }

    func runningPrograms() async throws -> [String: Int] {
        var running: [String: Int] = [:]
        for entry in JSON.array(try await get("/sharp-library/running"), "running") {
            let id = JSON.string(entry, "id")
            if !id.isEmpty { running[id] = JSON.int(entry, "pid") }
        }
        return running
    }

    func cover(of id: String) async -> Data? {
        await bytes("/sharp-library/cover?id=\(JSON.queryEscape(id))")
    }

    func install(_ file: URL) async throws -> InstallOutcome {
        let reply = try await post("/sharp-library/install", ["srcPath": file.path])
        if let app = (reply["app"] as? [String: Any]).flatMap(SharpApp.from) { return .added(app) }
        if JSON.bool(reply, "installing") { return .installing(message: JSON.string(reply, "message")) }
        throw BackendError.malformedReply
    }

    func uninstall(_ id: String) async throws {
        try await post("/sharp-library/uninstall", ["id": id])
    }

    func rename(_ id: String, to name: String) async throws {
        try await post("/sharp-library/rename", ["id": id, "name": name])
    }

    func setEngine(_ engine: String, for id: String) async throws {
        try await post("/sharp-library/set-engine", ["id": id, "engine": engine])
    }

    func setCover(_ file: URL, for id: String) async throws {
        try await post("/sharp-library/set-cover", ["id": id, "coverPath": file.path])
    }

    func setCoverPosition(x: Double, y: Double, for id: String) async throws {
        try await post("/sharp-library/set-cover-position", ["id": id, "x": Int(x.rounded()), "y": Int(y.rounded())])
    }

    func setExecutable(_ file: URL, for id: String) async throws {
        try await post("/sharp-library/save-executable", ["id": id, "executablePath": file.path])
    }

    func setLaunchArgs(_ args: [String], for id: String) async throws {
        try await post("/sharp-library/set-launch-args", ["id": id, "args": args])
    }

    /// An empty value goes back to the shared choice.
    func setPreference(_ preference: LaunchPreference, to value: String, for id: String) async throws {
        try await post("/sharp-library/set-preferences", ["id": id, preference.rawValue: value.isEmpty ? NSNull() : value as Any])
    }
}

// MARK: Launch

extension BackendClient {
    func launch(_ app: SharpApp) async throws -> LaunchOutcome {
        let reply = try await post("/sharp-library/launch", ["id": app.id, "engine": app.engine])
        let pid = JSON.int(reply, "pid")
        guard pid > 0 else { throw BackendError.malformedReply }
        return LaunchOutcome(pid: pid, warnings: JSON.strings(reply, "warnings"), installingWebView2: JSON.bool(reply, "installing_webview2"))
    }

    func stop(_ id: String) async throws {
        try await post("/sharp-library/stop", ["id": id])
    }

    func doctor(_ app: SharpApp) async throws -> DoctorReport {
        let reply = try await post("/sharp-library/doctor", ["id": app.id, "engine": app.engine])
        guard let report = reply["report"] as? [String: Any] else { throw BackendError.malformedReply }
        return DoctorReport(report)
    }

    func isD3DMetalReady(_ bottle: Bottle) async throws -> Bool {
        let reply = try await post("/d3dmetal/bottles/status", ["appid": bottle.steamAppId, "bottleId": bottle.id])
        return JSON.bool(reply["state"] as? [String: Any] ?? [:], "play_ready")
    }

    func runD3DMetal(_ action: D3DMetalAction, bottle: Bottle, app: SharpApp) async throws {
        var body: [String: Any] = [
            "appid": bottle.steamAppId,
            "bottleId": bottle.id,
            "gameExe": app.exeAbsolute,
            "launchArgs": app.launchArgs + app.userLaunchArgs,
        ]
        if !bottle.gameInstallPath.isEmpty { body["gameDir"] = bottle.gameInstallPath }
        try await post("/d3dmetal/bottles/\(action.rawValue)", body, timeout: Self.launchTimeout)
    }
}

// MARK: Settings

extension BackendClient {
    func tuning(for id: String) async throws -> GameTuning {
        GameTuning.from(try await get("/game-tuning?provider=\(windowsProvider)&id=\(JSON.queryEscape(id))"))
    }

    /// Saves the fields that differ and returns everything the backend now keeps.
    func saveTuning(_ changes: GameTuning, from saved: GameTuning, for id: String) async throws -> GameTuning {
        var body = changes.fields(changedFrom: saved)
        body["provider"] = windowsProvider
        body["id"] = id
        return GameTuning.from(try await post("/game-tuning", body))
    }

    func runWineTool(_ tool: WineTool, program: URL? = nil, for id: String) async throws {
        var body: [String: Any] = ["provider": windowsProvider, "id": id, "tool": tool.rawValue]
        if let program { body["path"] = program.path }
        try await post("/game-tuning/tool", body)
    }

    func sharedConfig() async throws -> SharedConfig {
        SharedConfig(try await get("/config"))
    }

    func setShared(_ item: SharedSwitch, on: Bool) async throws -> SharedConfig {
        SharedConfig(try await post("/config", [item.rawValue: on]))
    }

    func metalFX() async throws -> MetalFXState {
        MetalFXState(try await get("/metalfx/state"))
    }

    func setMetalFX(_ state: MetalFXState) async throws {
        try await post("/metalfx/toggle", ["enabled": state.enabled, "factor": state.factor])
    }

    /// Mullion's frame rate limit; 0 is off.
    func frameRateLimit() async throws -> Int {
        JSON.int(try await get("/framerate"), "dxmt")
    }

    func setFrameRateLimit(_ fps: Int) async throws {
        try await post("/framerate", ["pipeline": "dxmt", "fps": fps])
    }
}

// MARK: Caches

extension BackendClient {
    func cacheLanes() async throws -> Set<String> {
        Set((try await get("/cache/size")["lanes"] as? [String: Any] ?? [:]).keys)
    }

    func clearCache(lane: String) async throws {
        try await post("/cache/clear", ["type": "lane", "lane": lane, "shared": false])
    }

    func cacheSizes(of app: SharpApp) async throws -> [String: Int] {
        let lanes = try await post("/cache/game-size", Self.cacheBody(app))["lanes"] as? [String: Any] ?? [:]
        return lanes.compactMapValues { ($0 as? [String: Any]).map { JSON.int($0, "bytes") } }
    }

    func clearCache(lane: String, of app: SharpApp) async throws {
        var body = Self.cacheBody(app)
        body["lane"] = lane
        try await post("/cache/game-clear", body, timeout: 60)
    }

    private static func cacheBody(_ app: SharpApp) -> [String: Any] {
        [
            "appid": 0,
            "gamejolt": false,
            "gameDir": app.installDir.hasPrefix("/") ? app.installDir : "",
            "executable": app.exeAbsolute.hasPrefix("/") ? app.exeAbsolute : "",
        ]
    }
}

// MARK: Packed apps

extension BackendClient {
    func packedAppPath(for id: String) async throws -> String? {
        let reply = try await post("/pack-app/status", ["kind": windowsProvider, "id": id])
        return JSON.bool(reply, "packed") ? JSON.string(reply, "path") : nil
    }

    func packApp(_ app: SharpApp) async throws -> String {
        let body = ["kind": windowsProvider, "id": app.id, "name": app.name, "executablePath": app.exeAbsolute]
        return JSON.string(try await post("/pack-app/create", body, timeout: 120), "path")
    }

    func removePackedApp(for id: String) async throws {
        try await post("/pack-app/remove", ["kind": windowsProvider, "id": id])
    }
}

// MARK: Logs

extension BackendClient {
    func logStream(after: Int) async throws -> LogStream {
        let reply = try await get("/logs/stream?after=\(after)")
        return LogStream(lines: JSON.strings(reply, "lines"), total: reply["total"] == nil ? nil : JSON.int(reply, "total"))
    }

    func logFiles() async throws -> [LogFile] {
        JSON.array(try await get("/logs"), "logs").map {
            LogFile(name: JSON.string($0, "name"), lines: JSON.strings($0, "lines"))
        }
    }

    func crashReports() async throws -> [CrashReport] {
        JSON.array(try await get("/logs/crash-reports"), "reports").map {
            CrashReport(
                name: JSON.string($0, "name"),
                pipeline: JSON.string($0, "pipeline"),
                source: JSON.string($0, "source"),
                timestamp: JSON.string($0, "timestamp"),
                sizeBytes: JSON.int($0, "size_bytes"),
                file: JSON.string($0, "file")
            )
        }
    }
}

// MARK: Force quit

extension BackendClient {
    func forceQuitPrograms() async throws {
        try await post("/games/force-quit")
    }

    func forceKillProcesses() async throws {
        try await post("/processes/force-kill", timeout: 15)
    }
}
