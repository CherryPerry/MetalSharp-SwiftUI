import AppKit
import Combine
import Foundation
import SwiftUI

extension Notification.Name {
    static let metalSharpOpenLaunchDoctor = Notification.Name("MetalSharpOpenLaunchDoctor")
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
    @Published private(set) var phase: BootPhase = .starting
    @Published var page: LibraryPage = .windowsPrograms
    @Published private(set) var apps: [SharpApp] = []
    @Published private(set) var bottles: [Bottle] = []
    @Published private(set) var running: [String: Int] = [:]
    @Published private(set) var covers: [String: NSImage] = [:]
    @Published var selectedId: String?
    @Published var banner: String?
    @Published var errorBanner: String?
    @Published var adding = false
    @Published private(set) var addingName = ""
    @Published private(set) var doctorReport: DoctorReport?
    @Published private(set) var doctorApp: SharpApp?
    @Published private(set) var diagnosticLines: [String] = []
    @Published private(set) var settings: ProgramSettings?
    @Published private(set) var liveLines: [String] = []
    @Published private(set) var crashes: [CrashReport] = []
    @Published private(set) var logFiles: [LogFile] = []
    @Published var logsTab = 0
    @Published private(set) var hidden: Set<String> = []
    @Published private(set) var showHidden = false
    @Published private(set) var cacheLanes: Set<String> = []
    @Published private(set) var processSample: ProcessSample?
    @Published private(set) var backendAlive = false

    private let session: BackendSession
    private var backend: ReadyBackend?
    /// Changes whenever a backend comes or goes, so late replies from an old one are dropped.
    private var generation = 0
    private var refreshCount = 0
    private var liveTotal = 0
    private var pollTask: Task<Void, Never>?
    private var pollingRunning = false
    private var loadingLogs = false
    private var sampling = false
    private var phaseWatch: AnyCancellable?

    init(session: BackendSession? = nil) {
        let session = session ?? BackendSession()
        self.session = session
        phaseWatch = session.$phase.sink { [weak self] in self?.phase = $0 }
        session.onChange = { [weak self] in self?.attach($0) }
    }

    var home: URL? { backend?.home }
    var variant: Variant { backend?.variant ?? Variant() }
    private var client: BackendClient? { backend?.client }

    var selected: SharpApp? { apps.first { $0.id == selectedId } }

    var visibleApps: [SharpApp] {
        apps.filter { app in
            showHidden || !hidden.contains(app.hideKey)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func start() { session.start() }

    func restartBackend() { session.restart() }

    func quit() { session.quit() }

    private func attach(_ next: ReadyBackend?) {
        generation += 1
        pollTask?.cancel()
        pollTask = nil
        pollingRunning = false
        loadingLogs = false
        sampling = false
        settings = nil
        backend = next
        backendAlive = next != nil
        guard let next else { return }
        let state = UIState.load(home: next.home)
        hidden = state.hidden
        showHidden = state.showHidden
        Task { await refreshLibrary(reportErrors: true) }
        startPolling()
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
            if let loadedBottles { bottles = loadedBottles }
            if selected == nil { selectedId = loaded.first?.id }
            if let settings {
                if let app = loaded.first(where: { $0.id == settings.id }) {
                    settings.update(app)
                } else {
                    self.settings = nil
                }
            }
            Task { await loadCovers(loaded, client: client, generation: started) }
        } catch {
            if reportErrors && started == generation {
                errorBanner = error.message(or: "Could not load Windows Programs")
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
        for app in apps {
            guard let data = await client.cover(of: app.id), let image = NSImage(data: data) else { continue }
            guard started == generation else { return }
            covers[app.id] = image
        }
    }

    func addProgram() {
        guard client != nil,
              let url = HostActions.pickFile(title: "Windows installer", extensions: ["exe", "msi"])
        else { return }
        Task { await install(url) }
    }

    func install(_ url: URL) async {
        guard let client else { return }
        adding = true
        addingName = url.lastPathComponent
        do {
            let outcome = try await client.install(url)
            adding = false
            switch outcome {
            case .added(let app):
                banner = "Added \(app.name)"
                Task { await refreshLibrary() }
                if app.installerLike { play(app) }
            case .installing(let message):
                banner = message.isEmpty ? "Installer started. Finish setup, then refresh Windows Programs." : message
                Task { await refreshLibrary() }
            }
        } catch {
            adding = false
            errorBanner = error.message(or: "Failed to install")
        }
    }

    // MARK: Launch

    func play(_ app: SharpApp) {
        guard let backend else { return }
        let client = backend.client
        banner = "Launching \(app.name)…"
        let nativeD3DMetal = backend.variant.isFex && backend.variant.fexHasD3DMetal
        if app.engine == "d3dmetal", !nativeD3DMetal, let bottle = bottle(for: app), bottle.steamAppId != 0 {
            Task {
                do {
                    guard try await client.isD3DMetalReady(bottle) else {
                        errorBanner = backend.variant.isFex
                            ? "GPTK (Rosetta) bottle is not ready; install Rosetta, seed VC runtime DLLs and seed prefix first"
                            : "D3DMetal bottle is not ready; seed VC runtime DLLs and seed prefix first"
                        return
                    }
                    try await client.runD3DMetal(.play, bottle: bottle, app: app)
                    banner = "Launched \(app.name)"
                    await refreshRunning()
                } catch {
                    errorBanner = error.message(or: "Failed to launch \(app.name)")
                }
            }
            return
        }
        Task {
            do {
                let outcome = try await client.launch(app)
                running[app.id] = outcome.pid
                banner = outcome.warnings.first.map { "Launched \(app.name): \($0)" } ?? "Launched \(app.name)"
                if outcome.installingWebView2 {
                    banner = "Installing Microsoft Edge WebView2 for \(app.name). This happens once and takes about a minute."
                }
            } catch {
                errorBanner = error.message(or: "Failed to launch \(app.name)")
                openDoctor(app)
            }
        }
    }

    func stop(_ app: SharpApp) {
        guard let client else { return }
        Task {
            do {
                try await client.stop(app.id)
                running.removeValue(forKey: app.id)
                banner = "Closed \(app.name)"
            } catch {
                errorBanner = error.message(or: "Could not close \(app.name)")
                await refreshRunning()
            }
        }
    }

    func setEngine(_ app: SharpApp, engine: String) {
        guard let client else { return }
        Task {
            do {
                try await client.setEngine(engine, for: app.id)
                banner = "Graphics backend updated"
                await refreshLibrary()
            } catch {
                errorBanner = error.message(or: "Request failed")
            }
        }
    }

    func bottle(for app: SharpApp) -> Bottle? {
        bottles.first { $0.id == app.bottleId }
    }

    func openBottleFolder(_ app: SharpApp) {
        guard let home else { return }
        let id = app.bottleId.isEmpty ? app.id : app.bottleId
        HostActions.openFolder(home.appendingPathComponent("bottles/\(id)"))
    }

    // MARK: Doctor

    func openDoctor(_ app: SharpApp) {
        doctorReport = nil
        doctorApp = app
        NotificationCenter.default.post(name: .metalSharpOpenLaunchDoctor, object: nil)
        guard let client else { return }
        Task {
            do {
                doctorReport = try await client.doctor(app)
            } catch {
                errorBanner = error.message(or: "Launch Doctor failed")
            }
        }
    }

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

    func doctorAction(_ check: DoctorReport.Check, app: SharpApp) {
        if check.id == "runtime_assets" || check.id == "dll_sources" {
            session.requireSetup()
        } else if check.id == "exe_route" {
            setEngine(app, engine: app.engine == "auto" ? "wine_bare" : "auto")
        } else {
            page = .logs
        }
    }

    func doctorActionLabel(_ check: DoctorReport.Check, app: SharpApp) -> String {
        if check.id == "runtime_assets" || check.id == "dll_sources" { return "Finish setup in MetalSharp" }
        if check.id == "exe_route" { return app.engine == "auto" ? "Switch to Wine" : "Switch to Auto" }
        if check.detail.lowercased().contains("steam") { return "Restart Steam" }
        return "Open Logs"
    }

    // MARK: Program settings

    /// Pins the settings windows to `app` until settings are opened for another program.
    func openSettings(for app: SharpApp) {
        guard let backend, settings?.id != app.id else { return }
        let home = backend.home
        let library = ProgramSettings.Library(
            refresh: { [weak self] in await self?.refreshLibrary() },
            dropCover: { [weak self] in self?.covers[$0] = nil },
            isHidden: { [weak self] in self?.hidden.contains($0.hideKey) ?? false },
            setHidden: { [weak self] app, hide in self?.setHidden(app, hide) },
            report: { app, tuning in
                let zip = try ProblemReport.write(home: home, app: app, tuning: tuning, version: "1.15.0")
                HostActions.openFile(zip)
                return zip
            }
        )
        let opened = ProgramSettings(app: app, client: backend.client, variant: backend.variant, library: library)
        settings = opened
        Task { await opened.load() }
    }

    private func setHidden(_ app: SharpApp, _ hide: Bool) {
        guard let home else { return }
        if hide { hidden.insert(app.hideKey) } else { hidden.remove(app.hideKey) }
        UIState(hidden: hidden, showHidden: showHidden).save(home: home)
    }

    func setShowHidden(_ value: Bool) {
        showHidden = value
        if let home {
            UIState(hidden: hidden, showHidden: showHidden).save(home: home)
        }
    }

    // MARK: Logs

    func loadLogs() async {
        guard let client, !loadingLogs else { return }
        let started = generation
        loadingLogs = true
        let stream = try? await client.logStream(after: liveTotal)
        let files = try? await client.logFiles()
        let reports = try? await client.crashReports()
        guard started == generation else { return }
        loadingLogs = false
        if let stream {
            if !stream.lines.isEmpty { liveLines.append(contentsOf: stream.lines.map(Diagnostics.redactLine)) }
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
        Task {
            do {
                try await work(client)
                banner = success
            } catch {
                errorBanner = error.message(or: fallback)
            }
        }
    }

    func sampleProcesses() {
        guard let backend, !sampling else { return }
        let started = generation
        sampling = true
        Task.detached {
            let sample = ProcessSampler.sample(resources: backend.resources, home: backend.home)
            await MainActor.run {
                guard started == self.generation else { return }
                self.sampling = false
                self.processSample = sample
            }
        }
    }

    private func startPolling() {
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, !Task.isCancelled else { return }
                self.backendAlive = self.session.isAlive
                switch self.page {
                case .windowsPrograms: Task { await self.refreshRunning() }
                case .logs: Task { await self.loadLogs() }
                default: break
                }
            }
        }
    }
}
