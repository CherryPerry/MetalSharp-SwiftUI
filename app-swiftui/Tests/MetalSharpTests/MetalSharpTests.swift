import XCTest
@testable import MetalSharpKit

final class MetalSharpTests: XCTestCase {
    func testUnwrapPrefersData() {
        let wrapped: [String: Any] = ["ok": true, "data": ["apps": []]]
        let unwrapped = JSON.unwrap(wrapped)
        XCTAssertNotNil(unwrapped["apps"])
        XCTAssertNil(unwrapped["data"])
    }

    func testHTTPParseReadsStatusAndBody() throws {
        let raw = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 11\r\n\r\n{\"ok\":true}".utf8)
        let parsed = try UnixHTTP.parse(raw)
        XCTAssertEqual(parsed.status, 200)
        XCTAssertEqual(String(data: parsed.body, encoding: .utf8), "{\"ok\":true}")
    }

    func testInstallerLike() {
        XCTAssertTrue(SharpApp.installerLike("C:\\Setup.exe"))
        XCTAssertTrue(SharpApp.installerLike("/tmp/game.msi"))
        XCTAssertFalse(SharpApp.installerLike("/tmp/Celeste.exe"))
    }

    func testSavedAutoLaneIsOpenGL() {
        XCTAssertEqual(Variant.shared.engineLane("auto"), "wine_bare")
        XCTAssertEqual(Variant.shared.engineLane(""), "wine_bare")
        XCTAssertEqual(Variant.shared.x86_64Pipeline("m32"), "wine_bare")
        XCTAssertEqual(Variant.shared.x86_64Pipeline("dxvk"), "vkd3d")
        XCTAssertFalse(Variant.shared.appEngineOptions().contains(where: { $0.0 == "metalvr" }))
    }

    func testFexD3DMetalLaneDependsOnRuntime() {
        XCTAssertEqual(Variant.shared.fexLane("d3dmetal", d3dmetal: true), "d3dmetal")
        XCTAssertEqual(Variant.shared.fexLane("d3dmetal", d3dmetal: false), "vkd3d")
        XCTAssertEqual(Variant.shared.fexLane("gptk", d3dmetal: false), "vkd3d")
    }

    func testValidationHomeRejectsProductionPaths() {
        let user = URL(fileURLWithPath: "/Users/fixture")
        XCTAssertThrowsError(try HostConfig.validateHome(URL(fileURLWithPath: "/"), userHome: user))
        XCTAssertThrowsError(try HostConfig.validateHome(user, userHome: user))
        XCTAssertThrowsError(try HostConfig.validateHome(user.appendingPathComponent(".metalsharp"), userHome: user))
        XCTAssertNoThrow(try HostConfig.validateHome(URL(fileURLWithPath: "/tmp/metalsharp-swiftui-safe-fixture"), userHome: user))
    }

    func testSocketPathLength() {
        XCTAssertNoThrow(try HostConfig.checkSocketPath(URL(fileURLWithPath: "/Users/fixture/.metalsharp")))
        XCTAssertThrowsError(try HostConfig.checkSocketPath(URL(fileURLWithPath: "/" + String(repeating: "a", count: 100))))
    }

    func testLaunchModeIgnoresMacOSArgs() throws {
        XCTAssertEqual(try LaunchMode.parse(["-psn_0_1"]), .production)
        XCTAssertEqual(try LaunchMode.parse(["--connected-validation"]), .validation)
        XCTAssertThrowsError(try LaunchMode.parse(["--preview"]))
    }

    func testMullionSwitchAddsAndRemovesOnlyItsVariable() {
        let saver = MullionSwitches.switches[0]
        let text = #"DXVK_HUD=fps NAME="a value""#
        XCTAssertFalse(saver.isOn(text))
        let on = saver.turned(text, on: true)
        XCTAssertEqual(on, #"DXVK_HUD=fps NAME="a value" MULLION_LOSSY_TEXTURES=1"#)
        XCTAssertTrue(saver.isOn(on))
        XCTAssertEqual(saver.turned(on, on: false), text)
    }

    func testDefaultOnSwitchWritesOffValue() {
        let wired = MullionSwitches.switches[1]
        XCTAssertTrue(wired.isOn(""))
        XCTAssertEqual(wired.turned("", on: false), "MULLION_RESIDENCY_HEARTBEAT=0")
        XCTAssertFalse(wired.isOn("MULLION_RESIDENCY_HEARTBEAT=0"))
        XCTAssertEqual(wired.turned("MULLION_RESIDENCY_HEARTBEAT=0", on: true), "")
    }

    func testWineShutdownOwnsRuntimeWine() {
        let data = URL(fileURLWithPath: "/Users/fixture/.metalsharp")
        XCTAssertTrue(WineShutdown.owns(
            executable: URL(fileURLWithPath: "/Users/fixture/.metalsharp/runtime/wine/bin/wineserver"),
            data: data,
            bundled: []
        ))
        XCTAssertFalse(WineShutdown.owns(
            executable: URL(fileURLWithPath: "/Applications/Wine Stable.app/Contents/Resources/wine/bin/wine64-preloader"),
            data: data,
            bundled: []
        ))
    }

    func testRedactCredentialLines() {
        XCTAssertEqual(Diagnostics.redactLine("DXMT frame complete"), "DXMT frame complete")
        XCTAssertEqual(Diagnostics.redactLine("api_key=fixture"), "[redacted credential-bearing diagnostic]")
    }

    func testLibraryPageEnabledList() {
        XCTAssertEqual(LibraryPage.enabled, [.windowsPrograms, .logs])
        XCTAssertEqual(LibraryPage.launchers.count, 8)
        XCTAssertEqual(LibraryPage.fromStorageId("epiclauncher"), .epicLauncher)
    }

    func testFirstLaunchWhenSetupMissing() {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("ms-swiftui-setup-\(UUID().uuidString)")
        XCTAssertTrue(DataLocationLookup.isFirstLaunch(home: home))
    }

    func testHomeRuntimePrefersActiveRuntimeFile() throws {
        let home = try makeRuntimeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try writeSetup(home, variant: "regular")
        try FileManager.default.createDirectory(at: home.appendingPathComponent("config"), withIntermediateDirectories: true)
        try "fex\n".write(to: home.appendingPathComponent("config/active-runtime"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("runtime/MetalSharp-Wine-x86_64.app"),
            withIntermediateDirectories: true
        )
        XCTAssertEqual(HomeRuntime.detect(home: home), "fex")
    }

    func testHomeRuntimeUsesSetupVariantWhenActiveRuntimeMissing() throws {
        let home = try makeRuntimeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try writeSetup(home, variant: "fex")
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("runtime/MetalSharp-Wine-x86_64.app"),
            withIntermediateDirectories: true
        )
        XCTAssertEqual(HomeRuntime.detect(home: home), "fex")
    }

    func testHomeRuntimeUsesInstalledWineApp() throws {
        let home = try makeRuntimeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("runtime/MetalSharp-Wine.app"),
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

    private func makeRuntimeHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("ms-swiftui-runtime-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func writeSetup(_ home: URL, variant: String) throws {
        let payload = #"{"completed":true,"runtime_variant":"\#(variant)"}"#
        try payload.write(to: home.appendingPathComponent("setup.json"), atomically: true, encoding: .utf8)
    }
}
