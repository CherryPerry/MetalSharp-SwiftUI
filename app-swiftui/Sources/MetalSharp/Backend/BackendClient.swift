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

    fileprivate func get<T: Decodable>(_ path: String, as type: T.Type = T.self, timeout: TimeInterval = defaultTimeout) async throws(BackendError) -> T {
        try Self.decode(await perform("GET", path, body: nil, timeout: timeout), as: type)
    }

    fileprivate func post<Body: Encodable, T: Decodable>(
        _ path: String,
        _ body: Body,
        as type: T.Type = T.self,
        timeout: TimeInterval = defaultTimeout
    ) async throws(BackendError) -> T {
        let encoded: Data
        do {
            encoded = try JSONEncoder().encode(body)
        } catch {
            throw .malformedReply
        }
        return try Self.decode(await perform("POST", path, body: encoded, timeout: timeout), as: type)
    }

    @discardableResult
    fileprivate func post(_ path: String, timeout: TimeInterval = defaultTimeout) async throws(BackendError) -> EmptyPayload {
        try await post(path, EmptyPayload(), as: EmptyPayload.self, timeout: timeout)
    }

    @discardableResult
    fileprivate func post<Body: Encodable>(_ path: String, _ body: Body, timeout: TimeInterval = defaultTimeout) async throws(BackendError) -> EmptyPayload {
        try await post(path, body, as: EmptyPayload.self, timeout: timeout)
    }

    fileprivate func bytes(_ path: String) async -> Data? {
        guard let response = try? await perform("GET", path, body: nil, timeout: Self.defaultTimeout),
              response.status == 200, !response.body.isEmpty
        else { return nil }
        return response.body
    }

    private func perform(_ method: String, _ path: String, body: Data?, timeout: TimeInterval) async throws(BackendError) -> BackendResponse {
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

    /// Builds a request path with a percent-encoded query. Spaces become `%20`.
    private static func path(_ path: String, query: [URLQueryItem]) -> String {
        var components = URLComponents()
        components.path = path
        components.queryItems = query
        let encodedQuery = components.percentEncodedQuery ?? ""
        return components.percentEncodedPath + (encodedQuery.isEmpty ? "" : "?\(encodedQuery)")
    }
}

private let windowsProvider = "windows"

// MARK: Setup

extension BackendClient {
    func status(timeout: TimeInterval) async throws(BackendError) -> BackendStatus {
        try await get("/status", timeout: timeout)
    }

    func setupState() async throws(BackendError) -> SetupState {
        try await get("/setup/state", timeout: Self.setupTimeout)
    }
}

// MARK: Library

extension BackendClient {
    func programs() async throws(BackendError) -> [SharpApp] {
        try await get("/sharp-library", as: LibraryReply.self).apps
    }

    func bottles() async throws(BackendError) -> [Bottle] {
        try await get("/bottles", as: BottlesReply.self).bottles
    }

    func runningPrograms() async throws(BackendError) -> [String: Int] {
        var running: [String: Int] = [:]
        for entry in try await get("/sharp-library/running", as: RunningReply.self).running {
            if !entry.id.isEmpty { running[entry.id] = entry.pid }
        }
        return running
    }

    func cover(of id: String) async -> Data? {
        await bytes(Self.path("/sharp-library/cover", query: [URLQueryItem(name: "id", value: id)]))
    }

    func install(_ file: URL) async throws(BackendError) -> SharpApp {
        let reply = try await post("/sharp-library/install", InstallRequest(srcPath: file.path), as: InstallReply.self)
        guard let app = reply.app else { throw BackendError.malformedReply }
        return app
    }

    func uninstall(_ id: String) async throws(BackendError) {
        try await post("/sharp-library/uninstall", IdRequest(id: id))
    }

    func rename(_ id: String, to name: String) async throws(BackendError) {
        try await post("/sharp-library/rename", RenameRequest(id: id, name: name))
    }

    func setEngine(_ lane: Lane, for id: String) async throws(BackendError) {
        try await post("/sharp-library/set-engine", SetEngineRequest(id: id, engine: lane.rawValue))
    }

    func setCover(_ file: URL, for id: String) async throws(BackendError) {
        try await post("/sharp-library/set-cover", SetCoverRequest(id: id, coverPath: file.path))
    }

    func setCoverPosition(x: Double, y: Double, for id: String) async throws(BackendError) {
        try await post("/sharp-library/set-cover-position", SetCoverPositionRequest(id: id, x: Int(x.rounded()), y: Int(y.rounded())))
    }

    func setExecutable(_ file: URL, for id: String) async throws(BackendError) {
        try await post("/sharp-library/save-executable", SetExecutableRequest(id: id, executablePath: file.path))
    }

    func setLaunchArgs(_ args: [String], for id: String) async throws(BackendError) {
        try await post("/sharp-library/set-launch-args", SetLaunchArgsRequest(id: id, args: args))
    }

    /// An empty value goes back to the shared choice.
    func setPreference(_ preference: LaunchPreference, to value: String, for id: String) async throws(BackendError) {
        try await post("/sharp-library/set-preferences", SetPreferenceRequest(id: id, preference: preference, value: value))
    }
}

// MARK: Launch

extension BackendClient {
    func launch(_ app: SharpApp) async throws(BackendError) -> LaunchOutcome {
        let outcome = try await post("/sharp-library/launch", LaunchRequest(id: app.id, engine: app.engine), as: LaunchOutcome.self)
        guard outcome.pid > 0 else { throw BackendError.malformedReply }
        return outcome
    }

    func stop(_ id: String) async throws(BackendError) {
        try await post("/sharp-library/stop", IdRequest(id: id))
    }

    func isD3DMetalReady(_ bottle: Bottle) async throws(BackendError) -> Bool {
        let reply = try await post("/d3dmetal/bottles/status", D3DMetalStatusRequest(appid: bottle.steamAppId, bottleId: bottle.id), as: D3DMetalStatusReply.self)
        return reply.playReady
    }

    func runD3DMetal(_ action: D3DMetalAction, bottle: Bottle, app: SharpApp) async throws(BackendError) {
        try await post(
            "/d3dmetal/bottles/\(action.rawValue)",
            D3DMetalActionRequest(bottle: bottle, app: app),
            timeout: Self.launchTimeout
        )
    }
}

// MARK: Settings

extension BackendClient {
    func tuning(for id: String) async throws(BackendError) -> GameTuning {
        try await get(Self.path("/game-tuning", query: [
            URLQueryItem(name: "provider", value: windowsProvider),
            URLQueryItem(name: "id", value: id),
        ]))
    }

    /// Saves the fields that differ and returns everything the backend now keeps.
    func saveTuning(_ changes: GameTuning, from saved: GameTuning, for id: String) async throws(BackendError) -> GameTuning {
        try await post("/game-tuning", changes.patch(changedFrom: saved, provider: windowsProvider, id: id), as: GameTuning.self)
    }

    func runWineTool(_ tool: WineTool, program: URL? = nil, for id: String) async throws(BackendError) {
        try await post("/game-tuning/tool", WineToolRequest(provider: windowsProvider, id: id, tool: tool.rawValue, path: program?.path))
    }

    func sharedConfig() async throws(BackendError) -> SharedConfig {
        try await get("/config")
    }

    func setShared(_ item: SharedSwitch, on: Bool) async throws(BackendError) -> SharedConfig {
        try await post("/config", SingleKeyPayload(key: item.rawValue, value: on), as: SharedConfig.self)
    }

    func setHUDMetrics(_ metrics: Set<HUDMetric>) async throws(BackendError) -> SharedConfig {
        let list = HUDMetric.allCases.filter(metrics.contains).map(\.rawValue).joined(separator: ",")
        return try await post("/config", SingleKeyPayload(key: "metalHudElements", value: list), as: SharedConfig.self)
    }

    func metalFX() async throws(BackendError) -> MetalFXMode {
        try await get("/metalfx/state")
    }

    func setMetalFX(_ mode: MetalFXMode) async throws(BackendError) {
        try await post("/metalfx/toggle", MetalFXToggleRequest(enabled: mode != .off, factor: mode.factor))
    }

    /// Mullion's frame rate limit; 0 is off.
    func frameRateLimit() async throws(BackendError) -> Int {
        try await get("/framerate", as: FrameRateReply.self).dxmt
    }

    func setFrameRateLimit(_ fps: Int) async throws(BackendError) {
        try await post("/framerate", FrameRateRequest(pipeline: "dxmt", fps: fps))
    }
}

// MARK: Caches

extension BackendClient {
    func cacheLanes() async throws(BackendError) -> Set<String> {
        try await get("/cache/size", as: CacheLanesReply.self).lanes
    }

    func clearCache(lane: String) async throws(BackendError) {
        try await post("/cache/clear", ClearLaneCacheRequest(type: "lane", lane: lane, shared: false))
    }

    func cacheSizes(of app: SharpApp) async throws(BackendError) -> [String: Int] {
        try await post("/cache/game-size", GameCacheRequest(app), as: CacheSizesReply.self).sizes
    }

    func clearCache(lane: Lane, of app: SharpApp) async throws(BackendError) {
        try await post("/cache/game-clear", GameCacheRequest(app, lane: lane.rawValue), timeout: 60)
    }
}

// MARK: Logs

extension BackendClient {
    func logStream(after: Int) async throws(BackendError) -> LogStream {
        try await get(Self.path("/logs/stream", query: [URLQueryItem(name: "after", value: String(after))]))
    }

    func logFiles() async throws(BackendError) -> [LogFile] {
        try await get("/logs", as: LogFilesReply.self).logs
    }

    func crashReports() async throws(BackendError) -> [CrashReport] {
        try await get("/logs/crash-reports", as: CrashReportsReply.self).reports
    }
}

// MARK: Force quit

extension BackendClient {
    func forceQuitPrograms() async throws(BackendError) {
        try await post("/games/force-quit")
    }

    func forceKillProcesses() async throws(BackendError) {
        try await post("/processes/force-kill", timeout: 15)
    }
}

// MARK: Request and reply payloads

private struct LibraryReply: Decodable {
    var apps: [SharpApp]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        apps = container.decodeLossyArray(SharpApp.self, forKey: .apps)
    }

    private enum CodingKeys: String, CodingKey { case apps }
}

private struct BottlesReply: Decodable {
    var bottles: [Bottle]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bottles = container.decodeLossyArray(Bottle.self, forKey: .bottles)
    }

    private enum CodingKeys: String, CodingKey { case bottles }
}

private struct RunningReply: Decodable {
    var running: [RunningEntry]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        running = container.decodeLossyArray(RunningEntry.self, forKey: .running)
    }

    private enum CodingKeys: String, CodingKey { case running }
}

private struct RunningEntry: Decodable {
    var id: String
    var pid: Int

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.decodeLenientString(forKey: .id)
        pid = container.decodeLenientInt(forKey: .pid)
    }

    private enum CodingKeys: String, CodingKey { case id, pid }
}

private struct InstallReply: Decodable {
    var app: SharpApp?
}

private struct D3DMetalStatusReply: Decodable {
    var playReady: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let state = try? container.nestedContainer(keyedBy: StateKeys.self, forKey: .state)
        playReady = state?.decodeLenientBool(forKey: .playReady) ?? false
    }

    private enum CodingKeys: String, CodingKey { case state }
    private enum StateKeys: String, CodingKey { case playReady = "play_ready" }
}

private struct FrameRateReply: Decodable {
    var dxmt: Int

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dxmt = container.decodeLenientInt(forKey: .dxmt)
    }

    private enum CodingKeys: String, CodingKey { case dxmt }
}

private struct CacheLanesReply: Decodable {
    var lanes: Set<String>

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let nested = try? container.nestedContainer(keyedBy: JSONCodingKey.self, forKey: .lanes) {
            lanes = Set(nested.allKeys.map(\.stringValue))
        } else {
            lanes = []
        }
    }

    private enum CodingKeys: String, CodingKey { case lanes }
}

private struct CacheSizesReply: Decodable {
    var sizes: [String: Int]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let lanes = try? container.nestedContainer(keyedBy: JSONCodingKey.self, forKey: .lanes) else {
            sizes = [:]
            return
        }
        var result: [String: Int] = [:]
        for key in lanes.allKeys {
            if let nested = try? lanes.nestedContainer(keyedBy: BytesKeys.self, forKey: key) {
                result[key.stringValue] = nested.decodeLenientInt(forKey: .bytes)
            }
        }
        sizes = result
    }

    private enum CodingKeys: String, CodingKey { case lanes }
    private enum BytesKeys: String, CodingKey { case bytes }
}

private struct LogFilesReply: Decodable {
    var logs: [LogFile]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        logs = container.decodeLossyArray(LogFile.self, forKey: .logs)
    }

    private enum CodingKeys: String, CodingKey { case logs }
}

private struct CrashReportsReply: Decodable {
    var reports: [CrashReport]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        reports = container.decodeLossyArray(CrashReport.self, forKey: .reports)
    }

    private enum CodingKeys: String, CodingKey { case reports }
}

private struct InstallRequest: Encodable {
    var srcPath: String
}

private struct IdRequest: Encodable {
    var id: String
}

private struct RenameRequest: Encodable {
    var id: String
    var name: String
}

private struct SetEngineRequest: Encodable {
    var id: String
    var engine: String
}

private struct SetCoverRequest: Encodable {
    var id: String
    var coverPath: String
}

private struct SetCoverPositionRequest: Encodable {
    var id: String
    var x: Int
    var y: Int
}

private struct SetExecutableRequest: Encodable {
    var id: String
    var executablePath: String
}

private struct SetLaunchArgsRequest: Encodable {
    var id: String
    var args: [String]
}

private struct SetPreferenceRequest: Encodable {
    var id: String
    var preference: LaunchPreference
    var value: String

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: JSONCodingKey.self)
        try container.encode(id, forKey: JSONCodingKey(stringValue: "id")!)
        let key = JSONCodingKey(stringValue: preference.rawValue)!
        if value.isEmpty {
            try container.encodeNil(forKey: key)
        } else {
            try container.encode(value, forKey: key)
        }
    }
}

private struct LaunchRequest: Encodable {
    var id: String
    var engine: String
}

private struct D3DMetalStatusRequest: Encodable {
    var appid: Int
    var bottleId: String
}

private struct D3DMetalActionRequest: Encodable {
    var appid: Int
    var bottleId: String
    var gameExe: String
    var launchArgs: [String]
    var gameDir: String?

    init(bottle: Bottle, app: SharpApp) {
        appid = bottle.steamAppId
        bottleId = bottle.id
        gameExe = app.exeAbsolute
        launchArgs = app.launchArgs + app.userLaunchArgs
        gameDir = bottle.gameInstallPath.isEmpty ? nil : bottle.gameInstallPath
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(appid, forKey: .appid)
        try container.encode(bottleId, forKey: .bottleId)
        try container.encode(gameExe, forKey: .gameExe)
        try container.encode(launchArgs, forKey: .launchArgs)
        try container.encodeIfPresent(gameDir, forKey: .gameDir)
    }

    private enum CodingKeys: String, CodingKey {
        case appid, bottleId, gameExe, launchArgs, gameDir
    }
}

private struct WineToolRequest: Encodable {
    var provider: String
    var id: String
    var tool: String
    var path: String?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(provider, forKey: .provider)
        try container.encode(id, forKey: .id)
        try container.encode(tool, forKey: .tool)
        try container.encodeIfPresent(path, forKey: .path)
    }

    private enum CodingKeys: String, CodingKey {
        case provider, id, tool, path
    }
}

private struct MetalFXToggleRequest: Encodable {
    var enabled: Bool
    var factor: Double?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encodeIfPresent(factor, forKey: .factor)
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, factor
    }
}

private struct FrameRateRequest: Encodable {
    var pipeline: String
    var fps: Int
}

private struct ClearLaneCacheRequest: Encodable {
    var type: String
    var lane: String
    var shared: Bool
}

private struct GameCacheRequest: Encodable {
    var appid = 0
    var gamejolt = false
    var gameDir: String
    var executable: String
    var lane: String?

    init(_ app: SharpApp, lane: String? = nil) {
        gameDir = app.installDir.hasPrefix("/") ? app.installDir : ""
        executable = app.exeAbsolute.hasPrefix("/") ? app.exeAbsolute : ""
        self.lane = lane
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(appid, forKey: .appid)
        try container.encode(gamejolt, forKey: .gamejolt)
        try container.encode(gameDir, forKey: .gameDir)
        try container.encode(executable, forKey: .executable)
        try container.encodeIfPresent(lane, forKey: .lane)
    }

    private enum CodingKeys: String, CodingKey {
        case appid, gamejolt, gameDir, executable, lane
    }
}

private struct SingleKeyPayload<Value: Encodable>: Encodable {
    var key: String
    var value: Value

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: JSONCodingKey.self)
        try container.encode(value, forKey: JSONCodingKey(stringValue: key)!)
    }
}
