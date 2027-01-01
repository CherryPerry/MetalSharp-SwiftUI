import Darwin
import XCTest
@testable import MetalSharp

final class BackendClientTests: XCTestCase {
    private var backend: FakeBackend!
    private var client: BackendClient { backend.client }

    override func setUp() { backend = FakeBackend() }

    private func failure(_ work: () async throws -> Void) async -> BackendError? {
        do {
            try await work()
            return nil
        } catch {
            return error as? BackendError
        }
    }

    func testFailuresBecomeOneErrorType() async {
        backend.reject("POST /sharp-library/stop", "not running")
        var error = await failure { try await client.stop("a") }
        XCTAssertEqual(error, .rejected("not running"))
        XCTAssertEqual(error?.message(or: "fallback"), "not running")

        backend.reject("POST /sharp-library/stop")
        error = await failure { try await client.stop("a") }
        XCTAssertEqual(error?.message(or: "fallback"), "fallback")

        backend.fail("POST /sharp-library/stop", .timeout)
        error = await failure { try await client.stop("a") }
        XCTAssertEqual(error, .timeout)
        XCTAssertEqual(error?.message(or: "fallback"), "fallback")

        backend.respond("POST /games/force-quit", status: 500, body: "oops")
        error = await failure { try await client.forceQuitPrograms() }
        XCTAssertEqual(error, .http(500, ""))

        backend.respond("POST /games/force-quit", status: 200, body: "not json")
        error = await failure { try await client.forceQuitPrograms() }
        XCTAssertEqual(error, .malformedReply)

        backend.reply("POST /sharp-library/launch")
        error = await failure { _ = try await client.launch(program("a")) }
        XCTAssertEqual(error, .malformedReply)
    }

    func testSendsTokenOnlyWhenGiven() async throws {
        try await BackendClient(transport: backend, token: "secret").stop("a")
        try await client.stop("a")
        XCTAssertEqual(backend.calls[0].headers["X-MetalSharp-Client-Token"], "secret")
        XCTAssertNil(backend.calls[1].headers["X-MetalSharp-Client-Token"])
    }

    func testOneOddEntryDoesNotDropTheLibrary() async throws {
        backend.reply("GET /sharp-library", ["apps": [programJSON("a", ["cover_position_x": "big"]), "junk", ["name": "no id"], programJSON("b")]])
        let programs = try await client.programs()
        XCTAssertEqual(programs.map(\.id), ["a", "b"])
    }

    func testTimeouts() async throws {
        let bottle = Bottle(id: "b", health: "ready", steamAppId: 7, gameInstallPath: "")
        _ = try await client.setupState()
        try await client.runD3DMetal(.play, bottle: bottle, app: program("a"))
        try await client.clearCache(lane: .mullion, of: program("a"))
        try await client.forceKillProcesses()
        try await client.stop("a")
        XCTAssertEqual(backend.calls.map(\.timeout), [200, 600, 60, 15, 30])
    }

    func testInstall() async throws {
        let file = URL(fileURLWithPath: "/tmp/a.exe")
        backend.reply("POST /sharp-library/install", ["app": programJSON("a")])
        let added = try await client.install(file)
        XCTAssertEqual(added, program("a"))
        XCTAssertEqual(backend.calls[0].body["srcPath"] as? String, "/tmp/a.exe")

        backend.reply("POST /sharp-library/install")
        let error = await failure { _ = try await client.install(file) }
        XCTAssertEqual(error, .malformedReply)
    }

    func testTuningSendsOnlyChangedFields() async throws {
        backend.storeTuning(["env": "A=1", "cpuCores": 2])
        let saved = try await client.tuning(for: "a b")
        XCTAssertEqual(backend.calls[0].path, "/game-tuning?provider=windows&id=a%20b")
        var next = saved
        next.cpuCores = 4
        let result = try await client.saveTuning(next, from: saved, for: "a b")
        XCTAssertEqual(result, next)
        XCTAssertEqual(Set(backend.calls[1].body.keys), ["provider", "id", "cpuCores"])
    }

    func testMetalFXModes() async throws {
        XCTAssertEqual(MetalFXMode(enabled: false, factor: 1.5), .off)
        XCTAssertEqual(MetalFXMode(enabled: true, factor: 1.5), .x1_5)
        XCTAssertEqual(MetalFXMode(enabled: true, factor: 1.75), .x1_75)
        XCTAssertEqual(MetalFXMode(enabled: true, factor: 3.0), .x2)
        backend.reply("GET /metalfx/state", ["enabled": true, "factor": 2])
        let loaded = try await client.metalFX()
        XCTAssertEqual(loaded, .x2)

        try await client.setMetalFX(.x1_75)
        try await client.setMetalFX(.off)
        let bodies = backend.calls("POST /metalfx/toggle").map { $0.body as NSDictionary }
        XCTAssertEqual(bodies, [["enabled": true, "factor": 1.75], ["enabled": false]])
    }

    func testCacheRequestsShareOneBody() async throws {
        backend.reply("POST /cache/game-size", ["lanes": ["dxmt": ["bytes": 12]]])
        let app = program("a", ["install_dir": "relative"])
        let sizes = try await client.cacheSizes(of: app)
        XCTAssertEqual(sizes, ["dxmt": 12])
        try await client.clearCache(lane: .mullion, of: app)
        var cleared = backend.calls[1].body
        XCTAssertEqual(cleared.removeValue(forKey: "lane") as? String, "dxmt")
        XCTAssertEqual(cleared as NSDictionary, backend.calls[0].body as NSDictionary)
        XCTAssertEqual(cleared["gameDir"] as? String, "")
    }

    func testD3DMetalBody() async throws {
        let bottle = Bottle(id: "b", health: "ready", steamAppId: 7, gameInstallPath: "/games/a")
        backend.reply("POST /d3dmetal/bottles/status", ["state": ["play_ready": true]])
        let ready = try await client.isD3DMetalReady(bottle)
        XCTAssertTrue(ready)
        try await client.runD3DMetal(.seedPrefix, bottle: bottle, app: program("a", ["launch_args": ["-x"], "user_launch_args": ["-y"]]))
        let body = backend.calls("POST /d3dmetal/bottles/seed-prefix")[0].body
        XCTAssertEqual(body["appid"] as? Int, 7)
        XCTAssertEqual(body["gameDir"] as? String, "/games/a")
        XCTAssertEqual(body["launchArgs"] as? [String], ["-x", "-y"])
    }

    func testEmptyPreferenceIsSentAsNull() async throws {
        try await client.setPreference(.windowMode, to: "", for: "a")
        XCTAssertTrue(backend.calls[0].body["windowMode"] is NSNull)
    }

    func testUnixSocketTransport() async throws {
        let path = "/tmp/ms-\(UUID().uuidString.prefix(8)).sock"
        let server = socket(AF_UNIX, SOCK_STREAM, 0)
        defer {
            close(server)
            unlink(path)
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(listen(server, 1), 0)

        let received = Task.detached { () -> String in
            let peer = accept(server, nil, nil)
            defer { close(peer) }
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = read(peer, &buffer, buffer.count)
            let body = #"{"ok":true,"running":[{"id":"a","pid":42}]}"#
            let reply = Array("HTTP/1.1 200 OK\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)".utf8)
            _ = write(peer, reply, reply.count)
            return String(decoding: buffer.prefix(max(count, 0)), as: UTF8.self)
        }
        let running = try await BackendClient(socketPath: path, token: "t0k").runningPrograms()
        XCTAssertEqual(running, ["a": 42])
        let request = await received.value
        XCTAssertTrue(request.hasPrefix("GET /sharp-library/running HTTP/1.1"))
        XCTAssertTrue(request.contains("X-MetalSharp-Client-Token: t0k"))
    }

    func testDecodeUnwrapsDataOrTopLevel() throws {
        struct AppsPayload: Decodable, Equatable {
            var apps: [String]
        }

        let wrapped = BackendResponse(status: 200, body: Data(#"{"ok":true,"data":{"apps":["a"]}}"#.utf8))
        XCTAssertEqual(try BackendClient.decode(wrapped, as: AppsPayload.self).apps, ["a"])

        let topLevel = BackendResponse(status: 200, body: Data(#"{"ok":true,"apps":["b"]}"#.utf8))
        XCTAssertEqual(try BackendClient.decode(topLevel, as: AppsPayload.self).apps, ["b"])
    }

    func testQueryEncodingEscapesSpacesAndReservedCharacters() async throws {
        backend.storeTuning()
        _ = try await client.tuning(for: "a b")
        XCTAssertEqual(backend.calls[0].path, "/game-tuning?provider=windows&id=a%20b")

        _ = try await client.tuning(for: "a&b=c")
        XCTAssertEqual(backend.calls[1].path, "/game-tuning?provider=windows&id=a%26b%3Dc")
    }

    func testLossyArrayKeepsValidEntriesWithFallbackDefaults() throws {
        struct Library: Decodable {
            var apps: LossyArray<SharpApp>
        }
        let json = """
        {"apps":[{"id":"a","cover_position_x":"big"},"junk",{"name":"no id"},{"id":"b","cover_position_x":50.0}]}
        """
        let library = try JSONDecoder().decode(Library.self, from: Data(json.utf8))
        XCTAssertEqual(library.apps.elements.map(\.id), ["a", "b"])
        XCTAssertEqual(library.apps.elements[0].coverPositionX, 50)
        XCTAssertEqual(library.apps.elements[1].coverPositionX, 50)
    }
}
