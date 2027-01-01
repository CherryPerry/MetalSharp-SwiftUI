import AppKit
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
        XCTAssertNil(model.banner)
        await model.refreshLibrary(reportErrors: true)
        XCTAssertEqual(model.banner?.text, "Could not load Windows Programs")
        XCTAssertEqual(model.banner?.isError, true)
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
        await eventually("error") { self.model.banner?.isError == true }
        XCTAssertEqual(model.banner?.text, "executable not found")
        XCTAssertEqual(model.banner?.isError, true)
    }

    func testInstallShowsProgressUntilDone() async {
        backend.reply("POST /sharp-library/install", ["app": programJSON("c")])
        backend.hold("POST /sharp-library/install")
        let install = Task { await model.install(URL(fileURLWithPath: "/games/c.exe")) }
        await eventually("progress") { self.model.addingName == "c.exe" }
        backend.release("POST /sharp-library/install")
        await install.value
        XCTAssertNil(model.addingName)
        XCTAssertEqual(model.banner?.text, "Added C")
        XCTAssertEqual(model.banner?.isError, false)
    }

    func testHiddenProgramsPersist() async {
        let app = model.apps[0]
        model.setHidden(app, true)
        XCTAssertTrue(model.isHidden(app))
        await model.waitForUIStateSave()
        XCTAssertEqual(UIState.load(home: fixture.home).hidden, [app.hideKey])
        model.setHidden(app, false)
        XCTAssertFalse(model.isHidden(app))
    }

    func testLastSelectedProgramPersistsAndRestores() async {
        model.selectedId = "b"
        await model.waitForUIStateSave()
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
        await eventually("error") { self.model.banner?.isError == true }
        XCTAssertEqual(model.banner?.isError, true)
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

    func testHiddenSelectedAppIsClearedFromSelection() {
        let app = model.apps[0]
        model.selectedId = app.id
        XCTAssertEqual(model.selected?.id, app.id)
        model.setHidden(app, true)
        XCTAssertNil(model.selected)
        XCTAssertFalse(model.showHidden)
        model.setShowHidden(true)
        XCTAssertEqual(model.selected?.id, app.id)
    }

    func testLoadCoversSkipsCachedCovers() async {
        await eventually("initial covers") { self.backend.calls("GET /sharp-library/cover").count >= 2 }
        try? await Task.sleep(for: .milliseconds(30))
        backend.respond("GET /sharp-library/cover", status: 200, data: Self.coverPNG)
        model.dropCover(of: "a")
        model.dropCover(of: "b")
        let before = backend.calls("GET /sharp-library/cover").count
        await model.refreshLibrary()
        await eventually("covers") { self.model.covers.count == 2 }
        let fetched = backend.calls("GET /sharp-library/cover").count
        XCTAssertEqual(fetched, before + 2)

        await model.refreshLibrary()
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(backend.calls("GET /sharp-library/cover").count, fetched)

        model.dropCover(of: "a")
        await model.refreshLibrary()
        await eventually("cover refetch") { self.backend.calls("GET /sharp-library/cover").count == fetched + 1 }
        XCTAssertNotNil(model.covers["a"])
        XCTAssertEqual(backend.calls("GET /sharp-library/cover").count, fetched + 1)
    }

    func testLiveLinesAreCapped() async {
        let lines = (0..<5_001).map { "line \($0)" }
        backend.reply("GET /logs/stream", ["lines": lines, "total": 5_001])
        await model.loadLogs()
        XCTAssertEqual(model.liveLines.count, 5_000)
        XCTAssertEqual(model.liveLines.first, "line 1")
        XCTAssertEqual(model.liveLines.last, "line 5000")
    }

    private static let coverPNG: Data = {
        let image = NSImage(size: NSSize(width: 1, height: 1))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        image.unlockFocus()
        let tiff = image.tiffRepresentation!
        return NSBitmapImageRep(data: tiff)!.representation(using: .png, properties: [:])!
    }()
}
