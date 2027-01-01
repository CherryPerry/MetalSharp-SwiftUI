import XCTest
@testable import MetalSharp

final class MetalSharpTests: XCTestCase {
    func testDecodeUnwrapsData() throws {
        struct AppsPayload: Decodable {
            var apps: [String]
        }
        let response = BackendResponse(status: 200, body: Data(#"{"ok":true,"data":{"apps":[]}}"#.utf8))
        let unwrapped = try BackendClient.decode(response, as: AppsPayload.self)
        XCTAssertEqual(unwrapped.apps, [])
    }

    func testLenientCoverPositionsAndPlaytime() throws {
        let odd = try JSONDecoder().decode(SharpApp.self, from: Data(#"{"id":"a","cover_position_x":"big","playtime_seconds":2.5}"#.utf8))
        XCTAssertEqual(odd.coverPositionX, 50)
        XCTAssertEqual(odd.playtimeSeconds, 2)

        let ints = try JSONDecoder().decode(SharpApp.self, from: Data(#"{"id":"a","cover_position_x":50,"cover_position_y":40}"#.utf8))
        XCTAssertEqual(ints.coverPositionX, 50)
        XCTAssertEqual(ints.coverPositionY, 40)
    }

    func testHTTPParseReadsStatusAndBody() throws {
        let raw = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 11\r\n\r\n{\"ok\":true}".utf8)
        let parsed = try UnixSocketTransport.parse(raw)
        XCTAssertEqual(parsed.status, 200)
        XCTAssertEqual(String(data: parsed.body, encoding: .utf8), "{\"ok\":true}")
    }

    func testInstallerLike() {
        XCTAssertTrue(SharpApp.installerLike("C:\\Setup.exe"))
        XCTAssertTrue(SharpApp.installerLike("/tmp/game.msi"))
        XCTAssertFalse(SharpApp.installerLike("/tmp/Celeste.exe"))
    }

    func testPlaytimeReadsInHoursAndMinutes() {
        XCTAssertNil(SharpApp.playtimeLabel(seconds: 0))
        XCTAssertNil(SharpApp.playtimeLabel(seconds: 59))
        XCTAssertEqual(SharpApp.playtimeLabel(seconds: 7 * 60), "Played 7m")
        XCTAssertEqual(SharpApp.playtimeLabel(seconds: 120 * 60), "Played 2h")
        XCTAssertEqual(SharpApp.playtimeLabel(seconds: 125 * 60), "Played 2h 5m")
    }

    func testSharpAppReadsPlaytimeSeconds() throws {
        let app = try JSONDecoder().decode(
            SharpApp.self,
            from: Data(#"{"id":"celeste","name":"Celeste","playtime_seconds":7500}"#.utf8)
        )
        XCTAssertEqual(app.playtimeSeconds, 7500)
        XCTAssertEqual(app.playtimeLabel, "Played 2h 5m")
        let fresh = try JSONDecoder().decode(SharpApp.self, from: Data(#"{"id":"fresh"}"#.utf8))
        XCTAssertEqual(fresh.playtimeSeconds, 0)
        XCTAssertNil(fresh.playtimeLabel)
    }

    func testSavedAutoLaneIsOpenGL() {
        XCTAssertEqual(Variant().lane(for: "auto"), .openGL)
        XCTAssertEqual(Variant().lane(for: ""), .openGL)
        XCTAssertEqual(Variant().lane(for: "m32"), .openGL)
        XCTAssertEqual(Variant().lane(for: "dxvk"), .vkd3d)
        XCTAssertEqual(Variant().lane(for: "gptk"), .d3dMetal)
        XCTAssertNil(Variant().lane(for: "metalvr"))
        XCTAssertEqual(Variant().lanes, Lane.allCases)
    }

    func testFexD3DMetalLaneDependsOnRuntime() {
        let with = Variant(isFex: true, fexHasD3DMetal: true)
        let without = Variant(isFex: true)
        XCTAssertEqual(with.lane(for: "d3dmetal"), .d3dMetal)
        XCTAssertEqual(with.lanes, Lane.allCases)
        XCTAssertEqual(without.lane(for: "d3dmetal"), .vkd3d)
        XCTAssertEqual(without.lane(for: "gptk"), .vkd3d)
        XCTAssertFalse(without.lanes.contains(.d3dMetal))
    }

    func testEnvChoices() {
        XCTAssertEqual(MetalReflex(env: ""), .game)
        XCTAssertEqual(MetalReflex(env: "METALSHARP_REFLEX=2"), .boost)
        XCTAssertEqual(MetalReflex(env: "METALSHARP_REFLEX=odd"), .game)
        XCTAssertEqual(MetalReflex.game.applied(to: "A=1 METALSHARP_REFLEX=2"), "A=1")
        XCTAssertEqual(D3DMetalCache.metal8GB.applied(to: "A=1"), "A=1 METALSHARP_PIPELINE_CACHE=hack")
        XCTAssertEqual(D3DMetalCache(env: "METALSHARP_PIPELINE_CACHE=full"), .full)
    }

    func testD3DMetalCacheChoices() {
        let plain = Variant(d3dMetalCacheAvailable: true)
        let native = Variant(d3dMetalCacheAvailable: true, d3dMetalCacheNativeAvailable: true)
        XCTAssertEqual(D3DMetalCache.choices(for: plain, current: .off), [.off, .pipelines])
        XCTAssertEqual(D3DMetalCache.choices(for: native, current: .metal8GB), [.off, .pipelines, .metal8GB])
        XCTAssertEqual(D3DMetalCache.choices(for: plain, current: .metal8GB), [.off, .pipelines, .metal8GB])
        let saved = D3DMetalCache(env: "METALSHARP_PIPELINE_CACHE=full")
        XCTAssertEqual(D3DMetalCache.choices(for: plain, current: saved), [.off, .pipelines, .full])
        XCTAssertEqual(D3DMetalCache.choices(for: native, current: saved), [.off, .pipelines, .metal8GB, .full])
    }

    func testValidationHomeRejectsProductionPaths() {
        let user = URL(fileURLWithPath: "/Users/fixture")
        XCTAssertThrowsError(try HostConfig.validateHome(URL(fileURLWithPath: "/"), userHome: user))
        XCTAssertThrowsError(try HostConfig.validateHome(user, userHome: user))
        XCTAssertThrowsError(try HostConfig.validateHome(user.appending(path: ".metalsharp"), userHome: user))
        XCTAssertNoThrow(try HostConfig.validateHome(URL(fileURLWithPath: "/tmp/metalsharp-swiftui-safe-fixture"), userHome: user))
    }

    func testValidationHomeAllowsNearbyDedicatedFolder() {
        let user = URL(fileURLWithPath: "/Users/fixture")
        XCTAssertNoThrow(try HostConfig.validateHome(user.appending(path: ".metalsharp-test"), userHome: user))
        XCTAssertThrowsError(try HostConfig.validateHome(user.appending(path: ".metalsharp"), userHome: user))
        XCTAssertThrowsError(try HostConfig.validateHome(user.appending(path: ".metalsharp/sub"), userHome: user))
    }

    func testSocketPathLength() {
        XCTAssertNoThrow(try HostConfig.checkSocketPath(URL(fileURLWithPath: "/Users/fixture/.metalsharp")))
        XCTAssertThrowsError(try HostConfig.checkSocketPath(URL(fileURLWithPath: "/" + String(repeating: "a", count: 100))))
    }

    func testHostConfigFindsResources() throws {
        XCTAssertTrue(FileManager.default.fileExists(atPath: HostConfig.repoRoot.appending(path: "app/src-c/Makefile").path))
        let environment = ["METALSHARP_SWIFTUI_HOME": "/tmp/ms-config-fixture", "METALSHARP_SWIFTUI_BACKEND": "/bin/sh"]
        let resources = try makeRuntimeHome()
        defer { try? FileManager.default.removeItem(at: resources) }

        let dev = try HostConfig.fromEnvironment(validation: true, environment: environment, bundleResources: resources)
        XCTAssertEqual(dev.resources, HostConfig.repoRoot.appending(path: "app"))

        let backend = resources.appending(path: "runtime/metalsharp-backend")
        try FileManager.default.createDirectory(at: backend.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: backend)
        let packaged = try HostConfig.fromEnvironment(
            validation: true, environment: ["METALSHARP_SWIFTUI_HOME": "/tmp/ms-config-fixture"], bundleResources: resources
        )
        XCTAssertEqual(packaged.resources, resources)
        XCTAssertEqual(packaged.binary, backend.resolvingSymlinksInPath())
    }

    func testLaunchModeIgnoresMacOSArgs() throws {
        XCTAssertEqual(try LaunchMode.parse(["-psn_0_1"]), .production)
        XCTAssertEqual(try LaunchMode.parse(["--connected-validation"]), .validation)
        XCTAssertThrowsError(try LaunchMode.parse(["--preview"]))
    }

    func testWineShutdownOwnsRuntimeWine() {
        let data = URL(fileURLWithPath: "/Users/fixture/.metalsharp")
        XCTAssertTrue(WineShutdown.owns(
            executable: URL(fileURLWithPath: "/Users/fixture/.metalsharp/runtime/wine/bin/wineserver"),
            data: data
        ))
        XCTAssertFalse(WineShutdown.owns(
            executable: URL(fileURLWithPath: "/Applications/Wine Stable.app/Contents/Resources/wine/bin/wine64-preloader"),
            data: data
        ))
    }

    func testExecutablePathOfProcess() {
        XCTAssertEqual(executablePath(getpid())?.lastPathComponent, Bundle.main.executableURL?.lastPathComponent)
        XCTAssertNil(executablePath(-1))
    }

    func testRedactCredentialLines() {
        XCTAssertEqual(Diagnostics.redactLine("DXMT frame complete"), "DXMT frame complete")
        XCTAssertEqual(Diagnostics.redactLine("api_key=fixture"), "[redacted credential-bearing diagnostic]")
    }

    func testLibraryPageEnabledList() {
        XCTAssertEqual(LibraryPage.enabled, [.windowsPrograms, .processManager, .logs])
    }

    func testFirstLaunchWhenSetupMissing() {
        let home = FileManager.default.temporaryDirectory.appending(path: "ms-swiftui-setup-\(UUID().uuidString)")
        XCTAssertTrue(DataLocationLookup.isFirstLaunch(home: home))
    }

    func testReconnectFindsDriveByMarker() throws {
        let files = FileManager.default
        let root = try makeRuntimeHome()
        defer { try? files.removeItem(at: root) }
        let home = root.appending(path: ".metalsharp")
        let record = root.appending(path: "Library/Application Support/MetalSharp/data-location.json")
        try files.createDirectory(at: record.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #"{"id":"mine"}"#.write(to: record, atomically: true, encoding: .utf8)
        try files.createSymbolicLink(atPath: home.path, withDestinationPath: root.appending(path: "gone/MetalSharp").path)
        let drives = try ["other", "mine"].map { id in
            let drive = root.appending(path: id)
            let folder = drive.appending(path: DataLocationLookup.driveFolder)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try #"{"id":"\#(id)"}"#.write(to: folder.appending(path: DataLocationLookup.marker), atomically: true, encoding: .utf8)
            return drive
        }

        XCTAssertFalse(DataLocationLookup.reconnect(home: home, drives: [drives[0]]))
        XCTAssertTrue(DataLocationLookup.reconnect(home: home, drives: drives))
        let expected = drives[1].appending(path: DataLocationLookup.driveFolder).path
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: home.path), expected)
        let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: record)) as? [String: Any]
        XCTAssertEqual(saved?["folder"] as? String, expected)
        XCTAssertTrue(DataLocationLookup.drives().allSatisfy { $0.path.hasPrefix("/Volumes/") })
    }

    func testHomeRuntimePrefersActiveRuntimeFile() throws {
        let home = try makeRuntimeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try writeSetup(home, variant: "regular")
        try FileManager.default.createDirectory(at: home.appending(path: "config"), withIntermediateDirectories: true)
        try "fex\n".write(to: home.appending(path: "config/active-runtime"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(
            at: home.appending(path: "runtime/MetalSharp-Wine-x86_64.app"),
            withIntermediateDirectories: true
        )
        XCTAssertEqual(HomeRuntime.detect(home: home), "fex")
    }

    func testHomeRuntimeUsesSetupVariantWhenActiveRuntimeMissing() throws {
        let home = try makeRuntimeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try writeSetup(home, variant: "fex")
        try FileManager.default.createDirectory(
            at: home.appending(path: "runtime/MetalSharp-Wine-x86_64.app"),
            withIntermediateDirectories: true
        )
        XCTAssertEqual(HomeRuntime.detect(home: home), "fex")
    }

    func testHomeRuntimeUsesInstalledWineApp() throws {
        let home = try makeRuntimeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(
            at: home.appending(path: "runtime/MetalSharp-Wine.app"),
            withIntermediateDirectories: true
        )
        XCTAssertEqual(HomeRuntime.detect(home: home), "fex")
    }

    func testHomeRuntimeDefaultsToRegular() throws {
        let home = try makeRuntimeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        XCTAssertEqual(HomeRuntime.detect(home: home), "regular")
    }

    func testSettingsCopyReusesOriginalDescriptions() {
        XCTAssertEqual(
            SettingsCopy.text("Shared-memory synchronization, faster than Wine's own in most games. For every game."),
            "Shared-memory synchronization, faster than Wine's own in most games. For every game."
        )
        XCTAssertEqual(
            SettingsCopy.settings("ui.settingsDesc.dataFolder"),
            "Preserves logs, Sharp Library apps, covers, launch options, caches, and runtime state across updates."
        )
        XCTAssertEqual(
            SettingsCopy.settings("settings.category_general_desc"),
            "Personalize your library and how MetalSharp works on this Mac."
        )
    }

    func testSettingsCopyCollapsesWhitespace() {
        XCTAssertEqual(
            SettingsCopy.text("Shared-memory  synchronization,\nfaster   than Wine's own."),
            "Shared-memory synchronization, faster than Wine's own."
        )
    }

    func testProcessSampleDecodesHelperOutput() throws {
        let json = #"""
        {"ok":true,"cpu_percent":12.5,"ram_used_bytes":8589934592,"cpu_temp_c":null,"gpu_mem_used_bytes":1048576,
         "fps":59.8,"processes":[{"pid":42,"name":"/games/a.exe","command":"a","cpu_percent":3.5,"fps":null}]}
        """#
        let sample = try ProcessSample.decode(Data(json.utf8))
        XCTAssertEqual(sample, ProcessSample(
            fps: 59.8,
            gpuMemUsedBytes: 1_048_576,
            ramUsedBytes: 8_589_934_592,
            processes: [.init(pid: 42, name: "/games/a.exe", cpuPercent: 3.5)]
        ))
        XCTAssertEqual(sample.processes.first?.shortName, "a.exe")

        let idle = try ProcessSample.decode(Data(#"{"ram_used_bytes":0,"fps":null,"processes":[]}"#.utf8))
        XCTAssertNil(idle.fps)
        XCTAssertNil(idle.gpuMemUsedBytes)
    }

    func testProcessSamplerReadsHelperOutputLargerThanPipeBuffer() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ms-helper-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let rows = (1...1_500).map { pid in
            #"{"pid":\#(pid),"name":"/games/process-\#(pid).exe","cpu_percent":1.5}"#
        }.joined(separator: ",")
        let json = #"{"ram_used_bytes":4096,"fps":30,"gpu_mem_used_bytes":2048,"processes":[\#(rows)]}"#
        XCTAssertGreaterThan(json.utf8.count, 64 * 1024)

        let payload = folder.appending(path: "sample.json")
        try json.write(to: payload, atomically: true, encoding: .utf8)
        let script = folder.appending(path: "helper.sh")
        try """
        #!/bin/sh
        cat "\(payload.path)"
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let sample = try XCTUnwrap(ProcessSampler.runHelper(script))
        XCTAssertEqual(sample.ramUsedBytes, 4096)
        XCTAssertEqual(sample.fps, 30)
        XCTAssertEqual(sample.gpuMemUsedBytes, 2048)
        XCTAssertEqual(sample.processes.count, 1_500)
        XCTAssertEqual(sample.processes.first, .init(pid: 1, name: "/games/process-1.exe", cpuPercent: 1.5))
        XCTAssertEqual(sample.processes.last?.pid, 1_500)
    }

    func testUIStateRoundTripsAndReadsEarlierFiles() throws {
        let home = try makeRuntimeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        XCTAssertEqual(UIState.load(home: home), UIState())

        try #"{"hidden":["windows:a"],"showHidden":true}"#.write(to: UIState.path(home: home), atomically: true, encoding: .utf8)
        XCTAssertEqual(UIState.load(home: home), UIState(hidden: ["windows:a"], showHidden: true))

        let state = UIState(hidden: ["windows:b", "windows:c"], showHidden: false, selectedId: "b")
        state.save(home: home)
        XCTAssertEqual(UIState.load(home: home), state)
    }

    private func makeRuntimeHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appending(path: "ms-swiftui-runtime-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func writeSetup(_ home: URL, variant: String) throws {
        let payload = #"{"completed":true,"runtime_variant":"\#(variant)"}"#
        try payload.write(to: home.appending(path: "setup.json"), atomically: true, encoding: .utf8)
    }
}
