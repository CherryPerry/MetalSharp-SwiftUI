import Combine
import Foundation

enum BootPhase: Equatable {
    case starting
    case driveMissing(String)
    case setupRequired
    case backendError(String)
    case ready
}

/// A backend process this launcher started.
protocol RunningBackend: AnyObject, Sendable {
    var client: BackendClient { get }
    var variant: Variant { get }
    var isRunning: Bool { get }
    func stop()
    func terminateDetached()
}

/// Everything that exists only while the backend is up and setup is complete.
struct ReadyBackend: Sendable {
    let client: BackendClient
    let home: URL
    let resources: URL
    let variant: Variant
}

/// Owns the backend from the first setup check until the app quits.
@MainActor
final class BackendSession: ObservableObject {
    struct Dependencies: Sendable {
        var configure: @Sendable () throws -> HostConfig
        var start: @Sendable (HostConfig, PendingLaunch) async throws -> RunningBackend
        var stopWine: @Sendable (HostConfig) -> Void

        static let live = Dependencies(
            configure: {
                let mode = try LaunchMode.parse(Array(CommandLine.arguments.dropFirst()))
                return try HostConfig.fromEnvironment(validation: mode == .validation)
            },
            start: { try await BackendHost.start($0, launch: $1) },
            stopWine: { WineShutdown.killAll(home: $0.home, resources: $0.resources) }
        )
    }

    private enum Outcome: Sendable {
        case blocked(BootPhase)
        case ready(HostConfig, RunningBackend)
    }

    @Published private(set) var phase: BootPhase = .starting
    private(set) var ready: ReadyBackend?
    /// Called with the backend when it becomes ready and with nil when it goes away.
    var onChange: ((ReadyBackend?) -> Void)?

    private let dependencies: Dependencies
    private var running: (config: HostConfig, backend: RunningBackend)?
    private var startup: Task<Void, Never>?
    private var pending: PendingLaunch?
    private var hasQuit = false

    init(dependencies: Dependencies = .live) {
        self.dependencies = dependencies
    }

    var isAlive: Bool { running?.backend.isRunning ?? false }

    func start() {
        guard startup == nil, running == nil, !hasQuit else { return }
        begin(stopping: nil)
    }

    func restart() {
        guard !hasQuit else { return }
        if let stopping = startup {
            guard pending == nil else { return }
            phase = .starting
            Task {
                await stopping.value
                restart()
            }
            return
        }
        begin(stopping: release())
    }

    /// Hands the user back to the main app, with this backend stopped.
    func requireSetup() {
        guard startup == nil, !hasQuit else { return }
        let old = release()
        phase = .setupRequired
        startup = Task {
            await Self.stop(old)
            startup = nil
        }
    }

    func quit() {
        hasQuit = true
        pending?.cancel()
        if let running {
            dependencies.stopWine(running.config)
            running.backend.terminateDetached()
        }
        _ = release()
    }

    private func release() -> RunningBackend? {
        guard let old = running?.backend else { return nil }
        running = nil
        ready = nil
        onChange?(nil)
        return old
    }

    private func begin(stopping old: RunningBackend?) {
        phase = .starting
        let launch = PendingLaunch()
        pending = launch
        let dependencies = dependencies
        startup = Task {
            await Self.stop(old)
            let outcome = await Self.boot(dependencies, launch)
            startup = nil
            pending = nil
            switch outcome {
            case .blocked(let next):
                if !hasQuit { phase = next }
            case .ready(let config, let backend):
                if hasQuit {
                    backend.terminateDetached()
                    return
                }
                let next = ReadyBackend(client: backend.client, home: config.home, resources: config.resources, variant: backend.variant)
                running = (config, backend)
                ready = next
                onChange?(next)
                phase = .ready
            }
        }
    }

    private nonisolated static func stop(_ backend: RunningBackend?) async {
        backend?.stop()
    }

    private nonisolated static func boot(_ dependencies: Dependencies, _ launch: PendingLaunch) async -> Outcome {
        do {
            let config = try dependencies.configure()
            if !config.validation, let blocked = checkHome(config.home) {
                return .blocked(blocked)
            }
            let backend = try await dependencies.start(config, launch)
            do {
                let setup = try await backend.client.setupState()
                if setup.isReady && !DataLocationLookup.isFirstLaunch(home: config.home) {
                    return .ready(config, backend)
                }
                backend.stop()
                return .blocked(.setupRequired)
            } catch {
                backend.stop()
                throw error
            }
        } catch {
            return .blocked(.backendError(error.localizedDescription))
        }
    }

    private nonisolated static func checkHome(_ home: URL) -> BootPhase? {
        switch DataLocationLookup.location(home: home) {
        case .disconnected(let folder, let name):
            if !DataLocationLookup.reconnect(home: home) {
                return .driveMissing(name.isEmpty ? folder.lastPathComponent : name)
            }
        case .missing:
            return .setupRequired
        case .thisMac, .drive:
            break
        }
        return DataLocationLookup.isFirstLaunch(home: home) ? .setupRequired : nil
    }
}
