import AppKit
import Foundation
import Observation

struct BannerMessage: Identifiable, Equatable, Sendable {
    let id = UUID()
    var text: String
    var isError = false
}

@MainActor
@Observable
final class AppModel {
    var page: LibraryPage = .windowsPrograms
    private(set) var apps: [SharpApp] = []
    private(set) var bottles: [Bottle] = []
    private(set) var running: [String: Int] = [:]
    private(set) var covers: [String: NSImage] = [:]
    var selectedId: String? {
        didSet {
            guard selectedId != oldValue else { return }
            saveUIState()
        }
    }
    var banner: BannerMessage?
    /// The file being added to the library.
    private(set) var addingName: String?
    private(set) var diagnosticLines: [String] = []
    private(set) var settings: ProgramSettings?
    private(set) var liveLines: [String] = []
    private(set) var crashes: [CrashReport] = []
    private(set) var logFiles: [LogFile] = []
    private(set) var hidden: Set<String> = []
    private(set) var showHidden = false
    private(set) var cacheLanes: Set<String> = []
    private(set) var processSample: ProcessSample?
    private(set) var backendAlive = false
    private(set) var visibleApps: [SharpApp] = []

    private let session: BackendSession
    private var backend: ReadyBackend?
    /// Changes whenever a backend comes or goes, so late replies from an old one are dropped.
    private var generation = 0
    private var refreshCount = 0
    private var liveTotal = 0
    private var pollingRunning = false
    private var coverTask: Task<Void, Never>?
    private var uiStateSaveTask: Task<Void, Never>?
    private static let maxLiveLines = 5_000

    init(session: BackendSession? = nil) {
        let session = session ?? BackendSession()
        self.session = session
        session.onChange = { [weak self] in self?.attach($0) }
    }

    var phase: BootPhase { session.phase }
    var home: URL? { backend?.home }
    var variant: Variant { backend?.variant ?? Variant() }
    private var client: BackendClient? { backend?.client }

    var selected: SharpApp? { visibleApps.first { $0.id == selectedId } }

    func start() { session.start() }

    func restartBackend() { session.restart() }

    func quit() { session.quit() }

    func checkBackend() { backendAlive = session.isAlive }

    func waitForUIStateSave() async { await uiStateSaveTask?.value }

    private func attach(_ next: ReadyBackend?) {
        generation += 1
        pollingRunning = false
        coverTask?.cancel()
        coverTask = nil
        settings?.cancel()
        settings = nil
        backend = next
        backendAlive = next != nil
        guard let next else { return }
        let state = UIState.load(home: next.home)
        hidden = state.hidden
        showHidden = state.showHidden
        selectedId = state.selectedId
        updateVisibleApps()
        Task { await refreshLibrary(reportErrors: true) }
    }

    // MARK: Library

    func refreshLibrary(reportErrors: Bool = false) async {
        guard let client else { return }
        refreshCount += 1
        let ticket = refreshCount, started = generation
        async let bottlesReply = try? client.bottles()
        Task { await refreshRunning() }
        do {
            let loaded = try await client.programs()
            let loadedBottles = await bottlesReply
            guard started == generation, ticket == refreshCount else { return }
            apps = loaded
            updateVisibleApps()
            if let loadedBottles { bottles = loadedBottles }
            if selected == nil { selectedId = visibleApps.first?.id }
            if let settings {
                if let app = loaded.first(where: { $0.id == settings.id }) {
                    settings.update(app)
                } else {
                    settings.cancel()
                    self.settings = nil
                }
            }
            coverTask?.cancel()
            coverTask = Task { await loadCovers(loaded, client: client, generation: started) }
        } catch {
            if reportErrors && started == generation {
                banner = BannerMessage(text: error.message(or: "Could not load Windows Programs"), isError: true)
            }
        }
    }

    func refreshRunning() async {
        guard let client, !pollingRunning else { return }
        let started = generation
        pollingRunning = true
        let map = try? await client.runningPrograms()
        guard started == generation else { return }
        pollingRunning = false
        guard let map else { return }
        let exited = running.keys.contains { map[$0] == nil }
        running = map
        if exited { Task { await refreshLibrary() } }
    }

    private func loadCovers(_ apps: [SharpApp], client: BackendClient, generation started: Int) async {
        let missing = apps.filter { covers[$0.id] == nil }
        await withTaskGroup(of: (String, Data?).self) { group in
            for app in missing {
                let id = app.id
                group.addTask { (id, await client.cover(of: id)) }
            }
            for await (id, data) in group {
                guard started == generation, !Task.isCancelled else {
                    group.cancelAll()
                    return
                }
                if let data, let image = NSImage(data: data) {
                    covers[id] = image
                }
            }
        }
    }

    func addProgram() {
        guard client != nil, addingName == nil,
              let url = HostActions.pickFile(title: "Windows installer", extensions: ["exe", "msi"])
        else { return }
        Task { await install(url) }
    }

    func install(_ url: URL) async {
        guard let client, addingName == nil else { return }
        addingName = url.lastPathComponent
        defer { addingName = nil }
        do {
            let app = try await client.install(url)
            banner = BannerMessage(text: "Added \(app.name)")
            Task { await refreshLibrary() }
            if app.installerLike { play(app) }
        } catch {
            banner = BannerMessage(text: error.message(or: "Failed to install"), isError: true)
        }
    }

    // MARK: Launch

    func play(_ app: SharpApp) {
        guard let backend else { return }
        let client = backend.client
        banner = BannerMessage(text: "Launching \(app.name)…")
        let nativeD3DMetal = backend.variant.isFex && backend.variant.fexHasD3DMetal
        if app.engine == "d3dmetal", !nativeD3DMetal, let bottle = bottle(for: app), bottle.steamAppId != 0 {
            Task {
                do {
                    guard try await client.isD3DMetalReady(bottle) else {
                        banner = BannerMessage(
                            text: backend.variant.isFex
                                ? "GPTK (Rosetta) bottle is not ready; install Rosetta, seed VC runtime DLLs and seed prefix first"
                                : "D3DMetal bottle is not ready; seed VC runtime DLLs and seed prefix first",
                            isError: true
                        )
                        return
                    }
                    try await client.runD3DMetal(.play, bottle: bottle, app: app)
                    banner = BannerMessage(text: "Launched \(app.name)")
                    await refreshRunning()
                } catch {
                    banner = BannerMessage(text: error.message(or: "Failed to launch \(app.name)"), isError: true)
                }
            }
            return
        }
        Task {
            do {
                let outcome = try await client.launch(app)
                running[app.id] = outcome.pid
                banner = BannerMessage(text: outcome.warnings.first.map { "Launched \(app.name): \($0)" } ?? "Launched \(app.name)")
                if outcome.installingWebView2 {
                    banner = BannerMessage(text: "Installing Microsoft Edge WebView2 for \(app.name). This happens once and takes about a minute.")
                }
            } catch {
                banner = BannerMessage(text: error.message(or: "Failed to launch \(app.name)"), isError: true)
            }
        }
    }

    func stop(_ app: SharpApp) {
        guard let client else { return }
        Task {
            do {
                try await client.stop(app.id)
                running.removeValue(forKey: app.id)
                banner = BannerMessage(text: "Closed \(app.name)")
            } catch {
                banner = BannerMessage(text: error.message(or: "Could not close \(app.name)"), isError: true)
                await refreshRunning()
            }
        }
    }

    func setLane(_ app: SharpApp, to lane: Lane) {
        guard let client else { return }
        Task {
            do {
                try await client.setEngine(lane, for: app.id)
                banner = BannerMessage(text: "Graphics backend updated")
                await refreshLibrary()
            } catch {
                banner = BannerMessage(text: error.message(or: "Request failed"), isError: true)
            }
        }
    }

    func bottle(for app: SharpApp) -> Bottle? {
        bottles.first { $0.id == app.bottleId }
    }

    func openBottleFolder(_ app: SharpApp) {
        guard let home else { return }
        let id = app.bottleId.isEmpty ? app.id : app.bottleId
        HostActions.openFolder(home.appending(path: "bottles/\(id)"))
    }

    // MARK: Diagnostics

    func loadDiagnostics(_ app: SharpApp) {
        guard let client else { return }
        Task {
            let logs = (try? await client.logFiles()) ?? []
            let crashes = (try? await client.crashReports()) ?? []
            let needles = [app.name, app.exePath, app.installDir].map { $0.lowercased() }.filter { !$0.isEmpty }
            func matches(_ text: String) -> Bool {
                let hay = text.lowercased()
                return needles.contains { hay.contains($0) }
            }
            var lines: [String] = []
            for file in logs where matches(file.name + file.lines.joined(separator: "\n")) {
                lines.append(contentsOf: file.lines.map(Diagnostics.redactLine))
            }
            for report in crashes where matches([report.name, report.file, report.source].joined(separator: " ")) {
                lines.append("Crash: \(report.name) \(report.timestamp)")
            }
            diagnosticLines = lines
        }
    }

    // MARK: Program settings

    /// Pins the settings windows to `app` until settings are opened for another program.
    func openSettings(for app: SharpApp) {
        guard let backend, settings?.id != app.id else { return }
        settings?.cancel()
        let opened = ProgramSettings(app: app, client: backend.client, variant: backend.variant, library: self)
        settings = opened
        Task { await opened.load() }
    }

    func dropCover(of id: String) { covers[id] = nil }

    func reportProblem(with app: SharpApp, tuning: GameTuning) throws -> URL? {
        guard let home else { return nil }
        let zip = try ProblemReport.write(home: home, app: app, tuning: tuning)
        HostActions.reveal(zip)
        return zip
    }

    func isHidden(_ app: SharpApp) -> Bool { hidden.contains(app.hideKey) }

    func setHidden(_ app: SharpApp, _ hide: Bool) {
        guard home != nil else { return }
        if hide { hidden.insert(app.hideKey) } else { hidden.remove(app.hideKey) }
        updateVisibleApps()
        saveUIState()
    }

    func setShowHidden(_ value: Bool) {
        showHidden = value
        updateVisibleApps()
        saveUIState()
    }

    private func updateVisibleApps() {
        visibleApps = apps.filter { app in
            showHidden || !hidden.contains(app.hideKey)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func saveUIState() {
        guard let home else { return }
        let state = UIState(hidden: hidden, showHidden: showHidden, selectedId: selectedId)
        let previous = uiStateSaveTask
        uiStateSaveTask = Task.detached(priority: .utility) {
            await previous?.value
            state.save(home: home)
        }
    }

    // MARK: Logs

    func loadLogs() async {
        guard let client else { return }
        let started = generation
        let stream = try? await client.logStream(after: liveTotal)
        let files = try? await client.logFiles()
        let reports = try? await client.crashReports()
        // The transport ignores cancellation, so a load from a closed page must not apply late.
        guard started == generation, !Task.isCancelled else { return }
        if let stream {
            if !stream.lines.isEmpty { liveLines.append(contentsOf: stream.lines.map(Diagnostics.redactLine)) }
            if liveLines.count > Self.maxLiveLines {
                liveLines.removeFirst(liveLines.count - Self.maxLiveLines)
            }
            if let total = stream.total { liveTotal = total }
        }
        if let files {
            logFiles = files.map { LogFile(name: $0.name, lines: $0.lines.map(Diagnostics.redactLine)) }
        }
        if let reports { crashes = Array(reports.prefix(20)) }
    }

    // MARK: App settings and processes

    func loadSettingsCaches() async {
        guard let client, let lanes = try? await client.cacheLanes() else { return }
        cacheLanes = lanes
    }

    func clearLaneCache(_ lane: String) {
        perform("Could not clear the cache", success: "Cache cleared") { [self] client in
            try await client.clearCache(lane: lane)
            await loadSettingsCaches()
        }
    }

    func forceKill() {
        perform("Could not force kill processes", success: "Force kill sent") { [self] client in
            try await client.forceKillProcesses()
            await refreshRunning()
        }
    }

    func forceQuitGames() {
        perform("Could not force quit programs", success: "Force quit sent") { [self] client in
            try await client.forceQuitPrograms()
            await refreshRunning()
        }
    }

    private func perform(_ fallback: String, success: String, _ work: @escaping (BackendClient) async throws -> Void) {
        guard let client else { return }
        Task { [weak self] in
            let started = self?.generation
            do {
                try await work(client)
                guard let self, started == self.generation else { return }
                banner = BannerMessage(text: success)
            } catch {
                guard let self, started == self.generation else { return }
                banner = BannerMessage(text: error.message(or: fallback), isError: true)
            }
        }
    }

    func sampleProcesses() async {
        guard let backend else { return }
        let started = generation
        let sample = await Task.detached {
            ProcessSampler.sample(resources: backend.resources)
        }.value
        guard started == generation, !Task.isCancelled else { return }
        processSample = sample
    }
}
