import XCTest
@testable import MetalSharp

@MainActor
final class BackendSessionTests: XCTestCase {
    private func boot(_ fixture: SessionFixture) async -> BackendSession {
        let session = fixture.session()
        session.start()
        await eventually("boot") { session.phase != .starting }
        return session
    }

    func testReadyCarriesBackend() async {
        let fixture = SessionFixture()
        fixture.variant = Variant(isFex: true)
        let session = await boot(fixture)
        XCTAssertEqual(session.phase, .ready)
        XCTAssertEqual(session.ready?.home, fixture.home)
        XCTAssertEqual(session.ready?.variant.isFex, true)
    }

    func testMissingHomeNeedsSetupWithoutStarting() async {
        let fixture = SessionFixture(setupDone: false)
        let session = await boot(fixture)
        XCTAssertEqual(session.phase, .setupRequired)
        XCTAssertTrue(fixture.hosts.isEmpty)
    }

    func testValidationStartsBackendOnFreshHomeThenStopsIt() async {
        let fixture = SessionFixture(setupDone: false)
        fixture.validation = true
        let session = await boot(fixture)
        XCTAssertEqual(session.phase, .setupRequired)
        XCTAssertEqual(fixture.backend.calls("GET /setup/state").count, 1)
        XCTAssertEqual(fixture.hosts.map(\.isRunning), [false])
    }

    func testMissingDrive() async throws {
        let fixture = SessionFixture(setupDone: false)
        try FileManager.default.createSymbolicLink(atPath: fixture.home.path, withDestinationPath: "/Volumes/NoSuchDrive-\(UUID().uuidString)/MetalSharp")
        let session = await boot(fixture)
        guard case .driveMissing(let name) = session.phase else { return XCTFail("\(session.phase)") }
        XCTAssertTrue(name.hasPrefix("NoSuchDrive"))
        XCTAssertTrue(fixture.hosts.isEmpty)
    }

    func testMigrationNeedsSetupAndStopsBackend() async {
        let fixture = SessionFixture()
        fixture.backend.reply("GET /setup/state", ["completed": false, "savedCompleted": true, "runtimeMigrationRequired": true])
        let session = await boot(fixture)
        XCTAssertEqual(session.phase, .setupRequired)
        XCTAssertEqual(fixture.hosts.map(\.isRunning), [false])
    }

    func testFailedSetupCheckIsAnErrorAndRetryRecovers() async {
        let fixture = SessionFixture()
        fixture.backend.fail("GET /setup/state", .timeout)
        let session = await boot(fixture)
        XCTAssertEqual(session.phase, .backendError("request timeout"))
        XCTAssertEqual(fixture.hosts.map(\.isRunning), [false])

        fixture.backend.reply("GET /setup/state", ["completed": true])
        session.restart()
        await eventually("ready") { session.phase == .ready }
    }

    func testStartFailure() async {
        let fixture = SessionFixture()
        fixture.startError = BackendError.transport("no backend")
        let session = await boot(fixture)
        XCTAssertEqual(session.phase, .backendError("no backend"))
    }

    func testDuplicateStartIsIgnored() async {
        let fixture = SessionFixture()
        let session = fixture.session()
        session.start()
        session.start()
        session.restart()
        await eventually("ready") { session.phase == .ready }
        session.start()
        XCTAssertEqual(fixture.hosts.count, 1)
    }

    func testRestartReplacesBackendAndQuitStopsEverything() async {
        let fixture = SessionFixture()
        let session = fixture.session()
        var events: [Bool] = []
        session.onChange = { events.append($0 != nil) }
        session.start()
        await eventually("ready") { session.phase == .ready }
        session.restart()
        XCTAssertNil(session.ready)
        await eventually("ready again") { session.phase == .ready }
        XCTAssertEqual(fixture.hosts.map(\.isRunning), [false, true])
        session.quit()
        XCTAssertEqual(fixture.hosts.map(\.isRunning), [false, false])
        XCTAssertEqual(fixture.wineStopped, 1)
        XCTAssertEqual(events, [true, false, true, false])
    }

    func testQuitDuringStartupStopsTheNewBackend() async {
        let fixture = SessionFixture()
        fixture.backend.hold("GET /setup/state")
        let session = fixture.session()
        session.start()
        await eventually("setup check") { !fixture.backend.calls.isEmpty }
        session.quit()
        fixture.backend.release("GET /setup/state")
        await eventually("stop") { fixture.hosts.first?.isRunning == false }
        XCTAssertNil(session.ready)
        XCTAssertNotEqual(session.phase, .ready)
    }

    func testRestartDuringStartupDoesNotSpawnDuplicate() async {
        let fixture = SessionFixture()
        fixture.backend.hold("GET /setup/state")
        let session = fixture.session()
        session.start()
        await eventually("setup check") { !fixture.backend.calls.isEmpty }
        session.restart()
        XCTAssertEqual(fixture.hosts.count, 1)
        fixture.backend.release("GET /setup/state")
        await eventually("ready") { session.phase == .ready }
        XCTAssertEqual(fixture.hosts.count, 1)
        XCTAssertEqual(session.phase, .ready)
        XCTAssertEqual(fixture.hosts.map(\.isRunning), [true])
    }

    func testHostConfigReadsGivenEnvironment() throws {
        let config = try HostConfig.fromEnvironment(
            validation: true,
            environment: ["METALSHARP_SWIFTUI_HOME": "/tmp/ms-config-fixture", "METALSHARP_SWIFTUI_BACKEND": "/bin/sh"]
        )
        XCTAssertEqual(config.home.path, "/tmp/ms-config-fixture")
        XCTAssertEqual(config.binary.lastPathComponent, "sh")
    }
}
