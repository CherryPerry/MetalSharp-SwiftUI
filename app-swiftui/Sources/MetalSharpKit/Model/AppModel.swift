import AppKit
import Combine
import Foundation
import SwiftUI

extension Notification.Name {
    static let metalSharpOpenLaunchDoctor = Notification.Name("MetalSharpOpenLaunchDoctor")
}

enum BootPhase: Equatable {
    case starting
    case driveMissing(String)
    case setupRequired
    case backendError(String)
    case ready
}

enum GameSettingsTab: String, CaseIterable, Identifiable {
    case graphics = "Graphics"
    case runtime = "Runtime"
    case advanced = "Advanced"
    case display = "Display"
    case storage = "Storage"
    case remove = "Remove"
    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .graphics: return "slider.horizontal.3"
        case .runtime: return "play.circle"
        case .advanced: return "gearshape.2"
        case .display: return "display"
        case .storage: return "internaldrive"
        case .remove: return "trash"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var phase: BootPhase = .starting
    @Published var page: LibraryPage = .windowsPrograms
    @Published var apps: [SharpApp] = []
    @Published var bottles: [Bottle] = []
    @Published var running: [String: Int] = [:]
    @Published var covers: [String: NSImage] = [:]
    @Published var selectedId: String?
    @Published var banner: String?
    @Published var errorBanner: String?
    @Published var adding = false
    @Published var addingName = ""
    @Published var doctorReport: [String: Any]?
    @Published var diagnosticLines: [String] = []
    @Published var confirmRemove = false
    @Published var renameText = ""
    @Published var coverX = 50.0
    @Published var coverY = 50.0
    @Published var tuning = GameTuning()
    @Published var config: [String: Any] = [:]
    @Published var metalFXEnabled = false
    @Published var metalFXFactor = 2.0
    @Published var frameRateDxmt = 0
    @Published var cacheSizes: [String: Int] = [:]
    @Published var packedAppPath: String?
    @Published var liveLines: [String] = []
    @Published var liveTotal = 0
    @Published var crashes: [CrashReport] = []
    @Published var logFiles: [LogFile] = []
    @Published var logsTab = 0
    @Published var hidden: Set<String> = []
    @Published var showHidden = false
    @Published var cacheLanes: [String: Any] = [:]
    @Published var processSample: [String: Any] = [:]
    @Published var backendAlive = false
    @Published var setupRequiredFromDoctor = false

    private(set) var configHost: HostConfig?
    private var host: BackendHost?
    private var pollTask: Task<Void, Never>?
    private var logsTask: Task<Void, Never>?
    private var processTask: Task<Void, Never>?

    var selected: SharpApp? { apps.first { $0.id == selectedId } }

    var visibleApps: [SharpApp] {
        apps.filter { app in
            showHidden || !hidden.contains(app.hideKey)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var client: BackendClient? { host?.client }

    func boot() {
        phase = .starting
        Task.detached { [weak self] in
            await self?.bootOffMain()
        }
    }

    private func bootOffMain() async {
        do {
            let mode = try LaunchMode.parse(Array(CommandLine.arguments.dropFirst()))
            let hostConfig = try HostConfig.fromEnvironment(validation: mode == .validation)
            if !hostConfig.validation {
                let location = DataLocationLookup.location(home: hostConfig.home)
                switch location {
                case .disconnected(let folder, let name):
                    if DataLocationLookup.reconnect(home: hostConfig.home) {
                        break
                    }
                    await MainActor.run { self.phase = .driveMissing(name.isEmpty ? folder.lastPathComponent : name) }
                    return
                case .missing:
                    await MainActor.run { self.phase = .setupRequired }
                    return
                default:
                    break
                }
                if DataLocationLookup.isFirstLaunch(home: hostConfig.home) {
                    await MainActor.run { self.phase = .setupRequired }
                    return
                }
            } else if DataLocationLookup.isFirstLaunch(home: hostConfig.home)
                && !FileManager.default.fileExists(atPath: hostConfig.home.appendingPathComponent("setup.json").path)
            {
                // Fresh validation homes still start the backend so /setup/state can be read,
                // then the gate is shown. A missing setup.json is first launch.
            }
            let started = try BackendHost.start(hostConfig)
            let setup = (try? started.client.request(method: "GET", path: "/setup/state")) ?? [:]
            let completed = JSON.bool(setup, "completed") || JSON.bool(setup, "savedCompleted")
            let migration = JSON.bool(setup, "runtimeMigrationRequired")
            await MainActor.run {
                self.configHost = hostConfig
                self.host = started
                self.backendAlive = true
                if hostConfig.validation && DataLocationLookup.isFirstLaunch(home: hostConfig.home) {
                    self.phase = .setupRequired
                    return
                }
                if !completed || migration || DataLocationLookup.isFirstLaunch(home: hostConfig.home) {
                    self.phase = .setupRequired
                    return
                }
                let state = UIState.load(home: hostConfig.home)
                self.hidden = state.hidden
                self.showHidden = state.showHidden
                self.phase = .ready
                self.refreshLibrary()
                self.startPolling()
            }
        } catch {
            await MainActor.run {
                self.phase = .backendError(error.localizedDescription)
            }
        }
    }

    func retry() {
        stopBackend()
        boot()
    }

    func refreshLibrary() {
        guard let client else { return }
        Task.detached {
            let library = (try? client.request(method: "GET", path: "/sharp-library")) ?? [:]
            let bottlesReply = (try? client.request(method: "GET", path: "/bottles")) ?? [:]
            let apps = JSON.array(library, "apps").compactMap(SharpApp.from)
            let bottles = JSON.array(bottlesReply, "bottles").compactMap(Bottle.from)
            await MainActor.run {
                self.apps = apps
                self.bottles = bottles
                if self.selectedId == nil { self.selectedId = apps.first?.id }
                if let selected = self.selected {
                    self.renameText = selected.name
                    self.coverX = selected.coverPositionX
                    self.coverY = selected.coverPositionY
                }
            }
            for app in apps {
                await self.loadCover(app.id, client: client)
            }
        }
        refreshRunning()
    }

    func refreshRunning() {
        guard let client else { return }
        Task.detached {
            let reply = (try? client.request(method: "GET", path: "/sharp-library/running")) ?? [:]
            var built: [String: Int] = [:]
            for entry in JSON.array(reply, "running") {
                let id = JSON.string(entry, "id")
                if !id.isEmpty { built[id] = JSON.int(entry, "pid") }
            }
            let map = built
            await MainActor.run {
                let exited = self.running.keys.contains { map[$0] == nil }
                self.running = map
                if exited { self.refreshLibrary() }
            }
        }
    }

    private func loadCover(_ id: String, client: BackendClient) async {
        let encoded = JSON.formEscape(id)
        guard let data = client.getBytes(path: "/sharp-library/cover?id=\(encoded)"),
              let image = NSImage(data: data)
        else { return }
        await MainActor.run { self.covers[id] = image }
    }

    func addProgram() {
        guard let url = HostActions.pickFile(title: "Windows installer", extensions: ["exe", "msi"]) else { return }
        adding = true
        addingName = url.lastPathComponent
        guard let client else { return }
        Task.detached {
            let reply = (try? client.request(method: "POST", path: "/sharp-library/install", body: ["srcPath": url.path])) ?? [:]
            await MainActor.run {
                self.adding = false
                if let appJSON = reply["app"] as? [String: Any], let app = SharpApp.from(appJSON) {
                    self.banner = "Added \(app.name)"
                    self.refreshLibrary()
                    if SharpApp.installerLike(app.exePath) {
                        self.play(app)
                    }
                } else if JSON.bool(reply, "installing") {
                    self.banner = JSON.string(reply, "message").isEmpty
                        ? "Installer started. Finish setup, then refresh Windows Programs."
                        : JSON.string(reply, "message")
                    self.refreshLibrary()
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Failed to install"
                }
            }
        }
    }

    func play(_ app: SharpApp) {
        if launchD3DMetal(app) { return }
        guard let client else { return }
        banner = "Launching \(app.name)…"
        Task.detached {
            let reply = (try? client.request(
                method: "POST",
                path: "/sharp-library/launch",
                body: ["id": app.id, "engine": app.engine]
            )) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply), JSON.int(reply, "pid") > 0 {
                    self.running[app.id] = JSON.int(reply, "pid")
                    let warning = (reply["warnings"] as? [String])?.first
                    self.banner = warning.map { "Launched \(app.name): \($0)" } ?? "Launched \(app.name)"
                    if JSON.bool(reply, "installing_webview2") {
                        self.banner = "Installing Microsoft Edge WebView2 for \(app.name). This happens once and takes about a minute."
                    }
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Failed to launch \(app.name)"
                    self.openDoctor(app)
                }
            }
        }
    }

    private func launchD3DMetal(_ app: SharpApp) -> Bool {
        let engine = app.engine
        if engine != "d3dmetal" || (Variant.shared.isFex && Variant.shared.fexHasD3DMetal) {
            return false
        }
        guard let bottle = bottles.first(where: { $0.id == app.bottleId }), bottle.steamAppId != 0 else {
            return false
        }
        guard let client else { return false }
        banner = "Launching \(app.name)…"
        Task.detached {
            let status = (try? client.request(
                method: "POST",
                path: "/d3dmetal/bottles/status",
                body: ["appid": bottle.steamAppId, "bottleId": bottle.id]
            )) ?? [:]
            let state = status["state"] as? [String: Any] ?? [:]
            let playReady = JSON.bool(state, "play_ready")
            if !playReady {
                await MainActor.run {
                    self.errorBanner = Variant.shared.isFex
                        ? "GPTK (Rosetta) bottle is not ready; install Rosetta, seed VC runtime DLLs and seed prefix first"
                        : "D3DMetal bottle is not ready; seed VC runtime DLLs and seed prefix first"
                }
                return
            }
            var body: [String: Any] = [
                "appid": bottle.steamAppId,
                "bottleId": bottle.id,
                "gameExe": app.exeAbsolute,
                "launchArgs": app.launchArgs + app.userLaunchArgs,
            ]
            if !bottle.gameInstallPath.isEmpty { body["gameDir"] = bottle.gameInstallPath }
            let reply = (try? client.request(
                method: "POST",
                path: "/d3dmetal/bottles/play",
                body: body,
                timeout: BackendClient.launchTimeout
            )) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    self.banner = "Launched \(app.name)"
                    self.refreshRunning()
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Failed to launch \(app.name)"
                }
            }
        }
        return true
    }

    func runD3DMetalAction(_ action: String, bottle: Bottle, app: SharpApp?) {
        guard let client else { return }
        let route: String
        switch action {
        case "repair_gptk_payload": route = "/d3dmetal/bottles/repair-gptk-payload"
        case "seed_prefix": route = "/d3dmetal/bottles/seed-prefix"
        default: route = "/d3dmetal/bottles/play"
        }
        var body: [String: Any] = ["appid": bottle.steamAppId, "bottleId": bottle.id]
        if !bottle.gameInstallPath.isEmpty { body["gameDir"] = bottle.gameInstallPath }
        if let app {
            body["gameExe"] = app.exeAbsolute
            body["launchArgs"] = app.launchArgs + app.userLaunchArgs
        }
        Task.detached {
            let reply = (try? client.request(method: "POST", path: route, body: body, timeout: BackendClient.launchTimeout)) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    self.banner = "\(action) complete"
                    self.refreshLibrary()
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "\(action) failed"
                }
            }
        }
    }

    func stop(_ app: SharpApp) {
        guard let client else { return }
        Task.detached {
            let reply = (try? client.request(method: "POST", path: "/sharp-library/stop", body: ["id": app.id])) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    self.running.removeValue(forKey: app.id)
                    self.banner = "Closed \(app.name)"
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Could not close \(app.name)"
                    self.refreshRunning()
                }
            }
        }
    }

    func setEngine(_ app: SharpApp, engine: String) {
        post("/sharp-library/set-engine", ["id": app.id, "engine": engine], success: "Graphics backend updated")
    }

    func renameSelected() {
        guard let app = selected else { return }
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        post("/sharp-library/rename", ["id": app.id, "name": name], success: "Application name updated")
    }

    func setCover() {
        guard let app = selected,
              let url = HostActions.pickFile(title: "Image", extensions: ["jpg", "jpeg", "png", "webp"])
        else { return }
        post("/sharp-library/set-cover", ["id": app.id, "coverPath": url.path], success: "Cover updated") {
            self.covers[app.id] = nil
        }
    }

    func saveCoverPosition() {
        guard let app = selected else { return }
        post("/sharp-library/set-cover-position", ["id": app.id, "x": coverX, "y": coverY], success: nil)
    }

    func chooseEXE() {
        guard let app = selected,
              let url = HostActions.pickFile(title: "Windows program", extensions: ["exe"])
        else { return }
        post("/sharp-library/save-executable", ["id": app.id, "executablePath": url.path], success: "Launch executable updated")
    }

    func openBottleFolder() {
        guard let app = selected, let home = configHost?.home else { return }
        let id = app.bottleId.isEmpty ? app.id : app.bottleId
        HostActions.openFolder(home.appendingPathComponent("bottles/\(id)"))
    }

    func uninstallSelected() {
        guard let app = selected else { return }
        post("/sharp-library/uninstall", ["id": app.id], success: "Uninstalled \(app.name)") {
            self.selectedId = nil
        }
    }

    func openDoctor(_ app: SharpApp) {
        doctorReport = nil
        NotificationCenter.default.post(name: .metalSharpOpenLaunchDoctor, object: nil)
        guard let client else { return }
        Task.detached {
            var body: [String: Any] = ["id": app.id]
            body["engine"] = app.engine
            let reply = (try? client.request(method: "POST", path: "/sharp-library/doctor", body: body)) ?? [:]
            await MainActor.run {
                if let report = reply["report"] as? [String: Any] {
                    self.doctorReport = report
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Launch Doctor failed"
                }
            }
        }
    }

    func loadDiagnostics(_ app: SharpApp) {
        guard let client else { return }
        Task.detached {
            let logs = (try? client.request(method: "GET", path: "/logs")) ?? [:]
            let crashes = (try? client.request(method: "GET", path: "/logs/crash-reports")) ?? [:]
            let needles = [app.name, app.exePath, app.installDir].map { $0.lowercased() }.filter { !$0.isEmpty }
            var collected: [String] = []
            for file in JSON.array(logs, "logs") {
                let name = JSON.string(file, "name")
                let fileLines = JSON.strings(file, "lines")
                let hay = (name + fileLines.joined(separator: "\n")).lowercased()
                if needles.contains(where: { hay.contains($0) }) {
                    collected.append(contentsOf: fileLines.map(Diagnostics.redactLine))
                }
            }
            for report in JSON.array(crashes, "reports") {
                let hay = [JSON.string(report, "name"), JSON.string(report, "file"), JSON.string(report, "source")]
                    .joined(separator: " ")
                    .lowercased()
                if needles.contains(where: { hay.contains($0) }) {
                    collected.append("Crash: \(JSON.string(report, "name")) \(JSON.string(report, "timestamp"))")
                }
            }
            let lines = collected
            await MainActor.run { self.diagnosticLines = lines }
        }
    }

    func doctorAction(_ check: [String: Any], app: SharpApp) {
        let id = JSON.string(check, "id")
        if id == "runtime_assets" || id == "dll_sources" {
            setupRequiredFromDoctor = true
            phase = .setupRequired
            return
        }
        if id == "exe_route" {
            setEngine(app, engine: app.engine == "auto" ? "wine_bare" : "auto")
            return
        }
        page = .logs
    }

    func doctorActionLabel(_ check: [String: Any], app: SharpApp) -> String {
        let id = JSON.string(check, "id")
        if id == "runtime_assets" || id == "dll_sources" { return "Finish setup in MetalSharp" }
        if id == "exe_route" { return app.engine == "auto" ? "Switch to Wine" : "Switch to Auto" }
        if JSON.string(check, "detail").lowercased().contains("steam") { return "Restart Steam" }
        return "Open Logs"
    }

    func loadProgramSettings() {
        guard let app = selected, let client else { return }
        Task.detached {
            let tuningPath = "/game-tuning?provider=windows&id=\(JSON.queryEscape(app.id))"
            let tuningReply = (try? client.request(method: "GET", path: tuningPath)) ?? [:]
            let configReply = (try? client.request(method: "GET", path: "/config")) ?? [:]
            let fx = (try? client.request(method: "GET", path: "/metalfx/state")) ?? [:]
            let fps = (try? client.request(method: "GET", path: "/framerate")) ?? [:]
            let cacheBody: [String: Any] = [
                "appid": 0,
                "gamejolt": false,
                "gameDir": app.installDir.hasPrefix("/") ? app.installDir : "",
                "executable": app.exeAbsolute.hasPrefix("/") ? app.exeAbsolute : "",
            ]
            let caches = (try? client.request(method: "POST", path: "/cache/game-size", body: cacheBody)) ?? [:]
            let packed = (try? client.request(method: "POST", path: "/pack-app/status", body: ["kind": "windows", "id": app.id])) ?? [:]
            await MainActor.run {
                self.tuning = GameTuning.from(tuningReply)
                self.config = configReply
                self.metalFXEnabled = JSON.bool(fx, "enabled")
                self.metalFXFactor = JSON.double(fx, "factor") ?? 2
                self.frameRateDxmt = JSON.int(fps, "dxmt")
                var sizes: [String: Int] = [:]
                if let lanes = caches["lanes"] as? [String: Any] {
                    for (lane, value) in lanes {
                        if let dict = value as? [String: Any] {
                            sizes[lane] = JSON.int(dict, "bytes")
                        }
                    }
                }
                self.cacheSizes = sizes
                self.packedAppPath = JSON.bool(packed, "packed") ? JSON.string(packed, "path") : nil
            }
        }
    }

    func saveTuning(_ changes: [String: Any]) {
        guard let app = selected, let client else { return }
        var body = changes
        body["provider"] = "windows"
        body["id"] = app.id
        Task.detached {
            let reply = (try? client.request(method: "POST", path: "/game-tuning", body: body)) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    self.tuning = GameTuning.from(reply.merging(body) { _, new in new })
                    self.loadProgramSettings()
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Could not save settings"
                }
            }
        }
    }

    func saveConfig(_ changes: [String: Any]) {
        guard let client else { return }
        Task.detached {
            let reply = (try? client.request(method: "POST", path: "/config", body: changes)) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    for (key, value) in changes { self.config[key] = value }
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Could not save settings"
                }
            }
        }
    }

    func savePreference(key: String, value: String?) {
        guard let app = selected else { return }
        var body: [String: Any] = ["id": app.id]
        body[key] = value as Any
        post("/sharp-library/set-preferences", body, success: nil)
    }

    func saveLaunchArgs(_ text: String) {
        guard let app = selected else { return }
        let args = text.split(whereSeparator: \.isWhitespace).map(String.init)
        post("/sharp-library/set-launch-args", ["id": app.id, "args": args], success: "Launch arguments saved")
        saveTuning(["launchArgs": text])
    }

    func toggleMetalFX(_ enabled: Bool) {
        guard let client else { return }
        Task.detached {
            let factor = await MainActor.run { self.metalFXFactor }
            let reply = (try? client.request(method: "POST", path: "/metalfx/toggle", body: ["enabled": enabled, "factor": factor])) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    self.metalFXEnabled = enabled
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Could not update MetalFX"
                }
            }
        }
    }

    func setFrameRate(_ fps: Int) {
        guard let client else { return }
        Task.detached {
            let reply = (try? client.request(method: "POST", path: "/framerate", body: ["pipeline": "dxmt", "fps": fps])) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) { self.frameRateDxmt = fps }
            }
        }
    }

    func runWineTool(_ tool: String) {
        guard let app = selected, let client else { return }
        var body: [String: Any] = ["provider": "windows", "id": app.id, "tool": tool]
        if tool == "run" {
            guard let url = HostActions.pickFile(title: "Windows program", extensions: ["exe", "msi", "bat", "cmd"]) else { return }
            body["path"] = url.path
        }
        Task.detached {
            let reply = (try? client.request(method: "POST", path: "/game-tuning/tool", body: body)) ?? [:]
            await MainActor.run {
                if !JSON.isOK(reply) {
                    self.errorBanner = JSON.errorText(reply) ?? "Could not open the tool"
                }
            }
        }
    }

    func scanModLoaders() {
        guard let app = selected else { return }
        var folders = [URL(fileURLWithPath: app.installDir)]
        let exeDir = URL(fileURLWithPath: app.exeAbsolute).deletingLastPathComponent()
        if exeDir.path != app.installDir { folders.append(exeDir) }
        let found = ModLoader.detect(in: folders)
        if found.isEmpty {
            banner = "No mod loaders found"
            return
        }
        let overrides = ModLoader.dllOverrides(from: found, existing: tuning.dllOverrides)
        saveTuning(["dllOverrides": overrides])
        banner = "Turned on \(found.map(\.name).joined(separator: ", "))"
    }

    func clearGameCache(_ lane: String) {
        guard let app = selected, let client else { return }
        let body: [String: Any] = [
            "appid": 0,
            "gamejolt": false,
            "gameDir": app.installDir,
            "executable": app.exeAbsolute,
            "lane": lane,
        ]
        Task.detached {
            let reply = (try? client.request(method: "POST", path: "/cache/game-clear", body: body, timeout: 60)) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    self.banner = "Cache cleared"
                    self.loadProgramSettings()
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Could not clear the cache"
                }
            }
        }
    }

    func packApp() {
        guard let app = selected, let client else { return }
        let body: [String: Any] = [
            "kind": "windows",
            "id": app.id,
            "name": app.name,
            "executablePath": app.exeAbsolute,
        ]
        Task.detached {
            let reply = (try? client.request(method: "POST", path: "/pack-app/create", body: body, timeout: 120)) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    self.packedAppPath = JSON.string(reply, "path")
                    self.banner = "Packed \(app.name)"
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Could not pack the app"
                }
            }
        }
    }

    func removePackedApp() {
        guard let app = selected, let client else { return }
        Task.detached {
            let reply = (try? client.request(method: "POST", path: "/pack-app/remove", body: ["kind": "windows", "id": app.id])) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    self.packedAppPath = nil
                    self.banner = "Removed \(app.name)'s app"
                }
            }
        }
    }

    func hideSelected(_ hide: Bool) {
        guard let app = selected, let home = configHost?.home else { return }
        if hide { hidden.insert(app.hideKey) } else { hidden.remove(app.hideKey) }
        UIState.save(home: home, hidden: hidden, showHidden: showHidden)
    }

    func setShowHidden(_ value: Bool) {
        showHidden = value
        if let home = configHost?.home {
            UIState.save(home: home, hidden: hidden, showHidden: showHidden)
        }
    }

    func reportProblem() {
        guard let app = selected, let home = configHost?.home else { return }
        do {
            let zip = try ProblemReport.write(home: home, app: app, tuning: tuning, version: "1.15.0")
            banner = "Wrote \(zip.lastPathComponent) to the Desktop"
            HostActions.openFile(zip)
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    func loadLogs() {
        guard let client else { return }
        Task.detached {
            let after = await MainActor.run { self.liveTotal }
            let stream = (try? client.request(method: "GET", path: "/logs/stream?after=\(after)")) ?? [:]
            let files = (try? client.request(method: "GET", path: "/logs")) ?? [:]
            let crashes = (try? client.request(method: "GET", path: "/logs/crash-reports")) ?? [:]
            await MainActor.run {
                let lines = JSON.strings(stream, "lines").map(Diagnostics.redactLine)
                if !lines.isEmpty { self.liveLines.append(contentsOf: lines) }
                if stream["total"] != nil { self.liveTotal = JSON.int(stream, "total") }
                self.logFiles = JSON.array(files, "logs").map {
                    LogFile(name: JSON.string($0, "name"), lines: JSON.strings($0, "lines").map(Diagnostics.redactLine))
                }
                self.crashes = JSON.array(crashes, "reports").prefix(20).map {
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
    }

    func loadSettingsCaches() {
        guard let client else { return }
        Task.detached {
            let reply = (try? client.request(method: "GET", path: "/cache/size")) ?? [:]
            await MainActor.run { self.cacheLanes = reply["lanes"] as? [String: Any] ?? [:] }
        }
    }

    func clearLaneCache(_ lane: String) {
        guard let client else { return }
        Task.detached {
            let reply = (try? client.request(method: "POST", path: "/cache/clear", body: ["type": "lane", "lane": lane, "shared": false])) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    self.banner = "Cache cleared"
                    self.loadSettingsCaches()
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Could not clear the cache"
                }
            }
        }
    }

    func forceKill() {
        guard let client else { return }
        Task.detached {
            _ = try? client.request(method: "POST", path: "/processes/force-kill", body: [:], timeout: 15)
            await MainActor.run {
                self.banner = "Force kill sent"
                self.refreshRunning()
            }
        }
    }

    func forceQuitGames() {
        guard let client else { return }
        Task.detached {
            _ = try? client.request(method: "POST", path: "/games/force-quit", body: [:])
            await MainActor.run {
                self.banner = "Force quit sent"
                self.refreshRunning()
            }
        }
    }

    func restartBackend() {
        stopBackend()
        boot()
    }

    func sampleProcesses() {
        guard let configHost else { return }
        Task.detached {
            let sample = ProcessSampler.sample(resources: configHost.resources, home: configHost.home)
            await MainActor.run { self.processSample = sample }
        }
    }

    func quit() {
        pollTask?.cancel()
        logsTask?.cancel()
        processTask?.cancel()
        if let host {
            WineShutdown.killAll(home: host.config.home, resources: host.config.resources)
            host.terminateDetached()
        }
        self.host = nil
    }

    func bottle(for app: SharpApp) -> Bottle? {
        bottles.first { $0.id == app.bottleId }
    }

    private func post(_ path: String, _ body: [String: Any], success: String?, then: (() -> Void)? = nil) {
        guard let client else { return }
        Task.detached {
            let reply = (try? client.request(method: "POST", path: path, body: body)) ?? [:]
            await MainActor.run {
                if JSON.isOK(reply) {
                    if let success { self.banner = success }
                    then?()
                    self.refreshLibrary()
                } else {
                    self.errorBanner = JSON.errorText(reply) ?? "Request failed"
                }
            }
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await MainActor.run {
                    guard let self, self.phase == .ready else { return }
                    if self.page == .windowsPrograms { self.refreshRunning() }
                    if self.page == .logs { self.loadLogs() }
                    self.backendAlive = self.host?.isRunning ?? false
                }
            }
        }
    }

    private func stopBackend() {
        host?.stop()
        host = nil
        backendAlive = false
    }
}
