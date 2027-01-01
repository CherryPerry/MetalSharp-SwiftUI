import XCTest
@testable import MetalSharp

@MainActor
final class ProgramSettingsTests: XCTestCase {
    private var backend: FakeBackend!

    override func setUp() async throws {
        backend = FakeBackend()
        backend.storeTuning()
    }

    private func open(_ app: SharpApp = program("a")) async -> ProgramSettings {
        let settings = ProgramSettings(app: app, client: backend.client, variant: Variant())
        await settings.load()
        return settings
    }

    private func change(_ settings: ProgramSettings, _ change: SettingsChange) async {
        settings.apply(change)
        await settings.settled()
    }

    func testLoadFillsDrafts() async {
        backend.storeTuning(["env": "A=1", "dllOverrides": "d3d9=n", "launchArgs": "-ignored"])
        backend.reply("GET /framerate", ["dxmt": 60])
        backend.reply("POST /cache/game-size", ["lanes": ["dxmt": ["bytes": 5]]])
        let settings = await open(program("a", ["user_launch_args": ["-w", "My Mod"], "cover_position_x": 20]))
        XCTAssertEqual(settings.state, .loaded)
        XCTAssertEqual(settings.drafts.env, "A=1")
        XCTAssertEqual(settings.drafts.dllOverrides, "d3d9=n")
        XCTAssertEqual(settings.drafts.launchArgs, #"-w "My Mod""#)
        XCTAssertEqual(settings.drafts.coverX, 20)
        XCTAssertEqual(settings.frameRateLimit, 60)
        XCTAssertEqual(settings.cacheSizes, ["dxmt": 5])
    }

    func testFailedLoadBlocksChangesUntilRetry() async {
        backend.reject("GET /game-tuning", "busy")
        let settings = await open()
        XCTAssertEqual(settings.state, .failed("busy"))
        await change(settings, .set(\.cpuCores, 2))
        XCTAssertTrue(backend.calls("POST /game-tuning").isEmpty)
        backend.storeTuning()
        await settings.load()
        XCTAssertEqual(settings.state, .loaded)
    }

    func testSecondaryFailureLeavesOnlyThatSectionEmpty() async {
        backend.reject("POST /cache/game-size", "unknown game")
        backend.fail("GET /metalfx/state")
        let settings = await open()
        XCTAssertEqual(settings.state, .loaded)
        XCTAssertTrue(settings.cacheSizes.isEmpty)
        XCTAssertNil(settings.values.metalFX)
        XCTAssertNotNil(settings.values.config)
    }

    func testQuickSwitchesAreBothSaved() async {
        backend.storeTuning(["env": #"DXVK_HUD=fps NAME="a value""#])
        let settings = await open()
        let saver = MullionSwitches.switches[0], wired = MullionSwitches.switches[1]
        XCTAssertFalse(saver.isOn(settings.tuning.env))
        XCTAssertTrue(wired.isOn(settings.tuning.env))

        settings.apply(.envSwitch(saver, on: true))
        settings.apply(.envSwitch(wired, on: false))
        let both = #"DXVK_HUD=fps NAME="a value" MULLION_LOSSY_TEXTURES=1 MULLION_RESIDENCY_HEARTBEAT=0"#
        XCTAssertEqual(settings.tuning.env, both)
        XCTAssertTrue(saver.isOn(settings.tuning.env))
        XCTAssertFalse(wired.isOn(settings.tuning.env))
        await settings.settled()
        XCTAssertEqual(backend.calls("POST /game-tuning").last?.body["env"] as? String, both)
        XCTAssertEqual(settings.drafts.env, both)
        XCTAssertEqual(backend.calls("GET /game-tuning").count, 1)

        await change(settings, .envSwitch(saver, on: false))
        await change(settings, .envSwitch(wired, on: true))
        XCTAssertEqual(settings.tuning.env, #"DXVK_HUD=fps NAME="a value""#)
    }

    func testRejectedChangeRollsBack() async {
        let settings = await open()
        backend.reject("POST /game-tuning", "nope")
        settings.apply(.set(\.cpuCores, 8))
        XCTAssertEqual(settings.tuning.cpuCores, 8)
        await settings.settled()
        XCTAssertEqual(settings.tuning.cpuCores, 0)
        XCTAssertEqual(settings.notice?.text, "nope")
        XCTAssertEqual(settings.notice?.isError, true)

        backend.fail("POST /framerate")
        await change(settings, .frameRate(30))
        XCTAssertEqual(settings.frameRateLimit, 0)
        XCTAssertEqual(settings.notice?.text, "Failed to update the frame rate limit")
    }

    func testMetalFXFactorIsSavedAndRollsBack() async {
        backend.reply("GET /metalfx/state", ["enabled": true, "factor": 2.0])
        let settings = await open()
        await change(settings, .metalFX(.x1_5))
        XCTAssertEqual(settings.values.metalFX, .x1_5)
        XCTAssertEqual(backend.calls("POST /metalfx/toggle").last?.body["factor"] as? Double, 1.5)

        backend.fail("POST /metalfx/toggle")
        settings.apply(.metalFX(.off))
        XCTAssertEqual(settings.values.metalFX, .off)
        await settings.settled()
        XCTAssertEqual(settings.values.metalFX, .x1_5)
        XCTAssertEqual(settings.notice?.text, "Could not update MetalFX")
    }

    func testHUDMetricsAreSavedTogetherAndRollBack() async {
        backend.storeConfig(["metalHud": true, "metalHudElements": "memory,unknown"])
        let settings = await open()
        func sent() -> String? { backend.calls("POST /config").last?.body["metalHudElements"] as? String }
        XCTAssertEqual(settings.values.config?.hudMetrics, [.memory])

        settings.apply(.hudMetric(.gpuTime, on: true))
        settings.apply(.hudMetric(.fps, on: true))
        XCTAssertEqual(settings.values.config?.hudMetrics, [.memory, .gpuTime, .fps])
        await settings.settled()
        XCTAssertEqual(sent(), "fps,gputime,memory")
        XCTAssertEqual(settings.values.config?.hudMetrics, [.memory, .gpuTime, .fps])
        XCTAssertEqual(settings.values.config?.metalHud, true)

        for metric in [HUDMetric.memory, .gpuTime, .fps] { settings.apply(.hudMetric(metric, on: false)) }
        await settings.settled()
        XCTAssertEqual(sent(), "")
        XCTAssertEqual(settings.values.config?.hudMetrics, [])

        backend.reject("POST /config")
        await change(settings, .hudMetric(.disk, on: true))
        XCTAssertEqual(settings.values.config?.hudMetrics, [])
        XCTAssertEqual(settings.notice?.text, "Could not update the Metal HUD")
    }

    func testDraftsSurviveUnrelatedAndRejectedSaves() async {
        let settings = await open()
        settings.drafts.env = "B=2"
        await change(settings, .set(\.lowPriority, true))
        await change(settings, .envSwitch(MullionSwitches.switches[0], on: true))
        XCTAssertEqual(settings.drafts.env, "B=2")

        backend.reject("POST /game-tuning", "bad")
        settings.saveEnv()
        await settings.settled()
        XCTAssertEqual(settings.drafts.env, "B=2")
        XCTAssertEqual(settings.tuning.env, "MULLION_LOSSY_TEXTURES=1")
    }

    func testQuotedLaunchArgsGoOnlyToTheProgram() async {
        let settings = await open()
        settings.drafts.launchArgs = #"-windowed "My Mod""#
        settings.saveLaunchArgs()
        await settings.settled()
        XCTAssertEqual(backend.calls("POST /sharp-library/set-launch-args").first?.body["args"] as? [String], ["-windowed", "My Mod"])
        XCTAssertTrue(backend.calls("POST /game-tuning").isEmpty)
        XCTAssertEqual(settings.drafts.launchArgs, #"-windowed "My Mod""#)
    }

    func testSavingDraftsSendsOnlyChanges() async {
        let settings = await open(program("a", ["user_launch_args": ["-w"]]))
        settings.drafts.name = "  "
        settings.saveName()
        settings.saveLaunchArgs()
        settings.saveDLLOverrides()
        settings.saveEnv()
        await settings.settled()
        XCTAssertEqual(settings.drafts.name, "A")
        XCTAssertNil(settings.notice)
        XCTAssertTrue(backend.calls("POST /game-tuning").isEmpty)

        settings.drafts.name = "Renamed"
        settings.saveName()
        settings.saveName()
        await settings.settled()
        XCTAssertEqual(backend.calls("POST /sharp-library/rename").count, 1)
    }

    func testSharedPreference() async {
        let settings = await open(program("a", ["window_mode": "windowed"]))
        XCTAssertEqual(settings.preference(.windowMode), "windowed")
        await change(settings, .preference(.windowMode, ""))
        XCTAssertEqual(settings.preference(.windowMode), "")
        XCTAssertTrue(backend.calls("POST /sharp-library/set-preferences").first?.body["windowMode"] is NSNull)
    }

    func testFrameRateLimitOnlyOnMullion() async {
        let settings = await open(program("a", ["engine": "vkd3d"]))
        XCTAssertNil(settings.frameRateLimit)
        await change(settings, .lane(.mullion))
        XCTAssertEqual(settings.frameRateLimit, 0)
    }

    func testCoverPositionSavesOnce() async {
        let settings = await open()
        settings.drafts.coverX = 30
        settings.drafts.coverX = 25
        settings.saveCoverPosition()
        settings.saveCoverPosition()
        await settings.settled()
        XCTAssertEqual(backend.calls("POST /sharp-library/set-cover-position").count, 1)
        XCTAssertEqual(settings.app.coverPositionX, 25)
    }

    func testClearCacheFailureIsShown() async {
        backend.reject("POST /cache/game-clear")
        let settings = await open()
        await settings.clearCache(.mullion)
        XCTAssertEqual(settings.notice?.text, "Could not clear the cache")
    }

    func testSettingsCancelStopsQueuedWork() async {
        let settings = await open()
        backend.hold("POST /game-tuning")
        settings.apply(.set(\.cpuCores, 2))
        settings.apply(.set(\.lowPriority, true))
        await eventually("first save") { !self.backend.calls("POST /game-tuning").isEmpty }
        settings.cancel()
        backend.release("POST /game-tuning")
        await settings.settled()
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(backend.calls("POST /game-tuning").count, 1)
        XCTAssertEqual(backend.calls("POST /game-tuning").first?.body["cpuCores"] as? Int, 2)
        XCTAssertNil(backend.calls("POST /game-tuning").first?.body["lowPriority"])
    }
}
