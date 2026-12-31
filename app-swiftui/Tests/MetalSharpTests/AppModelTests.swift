import XCTest
@testable import MetalSharp

@MainActor
final class AppModelTests: XCTestCase {
    private var fixture: SessionFixture!
    private var model: AppModel!
    private var backend: FakeBackend { fixture.backend }

    override func setUp() async throws {
        fixture = SessionFixture()
        backend.reply("GET /sharp-library", ["apps": [programJSON("a"), programJSON("b")]])
        backend.storeTuning()
        model = AppModel(session: fixture.session())
        model.start()
        await eventually("library") { self.model.apps.count == 2 }
    }

    override func tearDown() async throws {
        model.quit()
    }

    private func openSettings(_ app: SharpApp) async throws -> ProgramSettings {
        model.openSettings(for: app)
        let settings = try XCTUnwrap(model.settings)
        await eventually("settings") { settings.state == .loaded }
        return settings
    }

    func testFailedRefreshKeepsLibrary() async {
        backend.fail("GET /sharp-library")
        await model.refreshLibrary()
        XCTAssertEqual(model.apps.count, 2)
        XCTAssertNil(model.errorBanner)
        await model.refreshLibrary(reportErrors: true)
        XCTAssertEqual(model.errorBanner, "Could not load Windows Programs")
    }

    func testFailedPollKeepsRunningPrograms() async {
        backend.reply("GET /sharp-library/running", ["running": [["id": "a", "pid": 9]]])
        await eventually("running") {
            Task { await self.model.refreshRunning() }
            return self.model.running["a"] == 9
        }
        backend.fail("GET /sharp-library/running")
        await model.refreshRunning()
        XCTAssertEqual(model.running["a"], 9)
    }

    func testLaunchAndFailedLaunch() async {
        backend.reply("POST /sharp-library/launch", ["pid": 12])
        model.play(model.apps[0])
        await eventually("launch") { self.model.running["a"] == 12 }

        backend.reject("POST /sharp-library/launch", "executable not found")
        model.play(model.apps[1])
        await eventually("error") { self.model.errorBanner != nil }
        XCTAssertEqual(model.errorBanner, "executable not found")
        XCTAssertNil(model.banner)
    }

    func testInstallShowsProgressUntilDone() async {
        backend.reply("POST /sharp-library/install", ["app": programJSON("c")])
        backend.hold("POST /sharp-library/install")
        let install = Task { await model.install(URL(fileURLWithPath: "/games/c.exe")) }
        await eventually("progress") { self.model.addingName == "c.exe" }
        backend.release("POST /sharp-library/install")
        await install.value
        XCTAssertNil(model.addingName)
        XCTAssertEqual(model.banner, "Added C")
    }

    func testHiddenProgramsPersist() {
        let app = model.apps[0]
        model.setHidden(app, true)
        XCTAssertTrue(model.isHidden(app))
        XCTAssertEqual(UIState.load(home: fixture.home).hidden, [app.hideKey])
        model.setHidden(app, false)
        XCTAssertFalse(model.isHidden(app))
    }

    func testLastSelectedProgramPersistsAndRestores() async {
        model.selectedId = "b"
        XCTAssertEqual(UIState.load(home: fixture.home).selectedId, "b")

        model.quit()
        model = AppModel(session: fixture.session())
        model.start()
        await eventually("library") { self.model.apps.count == 2 }
        XCTAssertEqual(model.selectedId, "b")
        XCTAssertEqual(model.selected?.id, "b")
    }

    func testMissingSavedSelectionFallsBackToFirstProgram() async {
        UIState(selectedId: "gone").save(home: fixture.home)
        model.quit()
        model = AppModel(session: fixture.session())
        model.start()
        await eventually("library") { self.model.apps.count == 2 }
        XCTAssertEqual(model.selectedId, "a")
    }

    func testFailedForceQuitIsShown() async {
        backend.fail("POST /games/force-quit")
        model.forceQuitGames()
        await eventually("error") { self.model.errorBanner != nil }
        XCTAssertNil(model.banner)
    }

    func testCancelledLogLoadDoesNotDuplicate() async {
        backend.reply("GET /logs/stream", ["lines": ["one"], "total": 1])
        backend.hold("GET /logs/stream")
        let first = Task { await model.loadLogs() }
        await eventually("first load") { !self.backend.calls("GET /logs/stream").isEmpty }
        first.cancel()
        let second = Task { await model.loadLogs() }
        await eventually("second load") { self.backend.calls("GET /logs/stream").count == 2 }
        backend.release("GET /logs/stream")
        await first.value
        await second.value
        XCTAssertEqual(model.liveLines, ["one"])
    }

    func testCheckBackendNoticesExit() {
        XCTAssertTrue(model.backendAlive)
        fixture.hosts.last?.stop()
        model.checkBackend()
        XCTAssertFalse(model.backendAlive)
    }

    func testSettingsStayPinnedWhenSelectionChanges() async throws {
        let settings = try await openSettings(model.apps[0])
        model.selectedId = "b"
        settings.apply(.set(\.cpuCores, 2))
        await settings.settled()
        XCTAssertEqual(backend.calls("POST /game-tuning").first?.body["id"] as? String, "a")

        model.openSettings(for: model.apps[0])
        XCTAssertTrue(model.settings === settings)
        let other = try await openSettings(model.apps[1])
        XCTAssertEqual(other.id, "b")
    }

    func testRemovingProgramClosesItsSettings() async throws {
        let settings = try await openSettings(model.apps[0])
        backend.reply("GET /sharp-library", ["apps": [programJSON("b")]])
        await settings.remove()
        XCTAssertNil(model.settings)
        XCTAssertEqual(model.selectedId, "b")
    }

    func testRestartDropsSettings() async throws {
        _ = try await openSettings(model.apps[0])
        model.restartBackend()
        XCTAssertNil(model.settings)
        XCTAssertEqual(model.phase, .starting)
        await eventually("ready") { self.model.phase == .ready }
    }
}
