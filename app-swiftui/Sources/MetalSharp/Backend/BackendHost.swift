import Darwin
import Foundation
import Synchronization

final class BackendHost: RunningBackend, @unchecked Sendable {
    private let process: Process
    let client: BackendClient
    let variant: Variant
    private let binaryName: String

    private init(process: Process, client: BackendClient, variant: Variant, config: HostConfig) {
        self.process = process
        self.client = client
        self.variant = variant
        self.binaryName = config.binary.lastPathComponent
    }

    var isRunning: Bool { process.isRunning }

    static func start(_ config: HostConfig, launch: PendingLaunch = PendingLaunch()) async throws -> BackendHost {
        let socket = config.socket
        if !config.validation {
            await terminateStaleProductionBackend(socket: socket)
        }
        if UnixSocketTransport.isListening(socket.path) {
            throw BackendError.transport("Backend socket is already in use; no foreign process will be adopted or killed")
        }

        var token: String?
        if config.validation {
            var entropy = [UInt8](repeating: 0, count: 32)
            guard SecRandomCopyBytes(kSecRandomDefault, entropy.count, &entropy) == errSecSuccess else {
                throw BackendError.transport("Could not generate backend session authentication")
            }
            token = entropy.map { String(format: "%02x", $0) }.joined()
        }

        if config.validation {
            try FileManager.default.createDirectory(at: config.home, withIntermediateDirectories: true)
        }

        let process = Process()
        process.executableURL = config.binary
        process.currentDirectoryURL = config.resources
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "METALSHARP_CLIENT_TOKEN")
        env.removeValue(forKey: "METALSHARP_DEV")
        if let token { env["METALSHARP_CLIENT_TOKEN"] = token }
        env["METALSHARP_HOME"] = config.home.path
        env[HomeRuntime.environmentKey] = HomeRuntime.detect(home: config.home)
        env["METALSHARP_BUNDLE_DIR"] = config.resources.appending(path: "bundles").path
        let pathParts = [
            config.resources.appending(path: "tools").path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/local/sbin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
        env["PATH"] = pathParts.joined(separator: ":")
        for (name, file) in [
            ("ZSTD", "zstd"),
            ("UNZSTD", "unzstd"),
            ("WRESTOOL", "wrestool"),
            ("ICOTOOL", "icotool"),
            ("UNAR", "unar"),
            ("LSAR", "lsar"),
        ] {
            let key = "METALSHARP_\(name)_PATH"
            env.removeValue(forKey: key)
            let tool = config.resources.appending(path: "tools/\(file)")
            if FileManager.default.fileExists(atPath: tool.path) {
                env[key] = tool.path
            }
        }
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try launch.spawn(process)

        let client = BackendClient(socketPath: socket.path, token: token)
        let deadline = ContinuousClock.now + .seconds(15)
        while true {
            if launch.isCancelled {
                stop(process)
                throw CancellationError()
            }
            if !process.isRunning {
                throw BackendError.transport("C backend exited during startup")
            }
            if let status = try? await client.status(timeout: 0.5),
               status.pid == Int(process.processIdentifier),
               sameHome(status.home, config.home.path)
            {
                return BackendHost(process: process, client: client, variant: status.variant, config: config)
            }
            if ContinuousClock.now >= deadline {
                stop(process)
                throw BackendError.transport("Owned backend did not become ready within 15 seconds")
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func stop() {
        guard process.isRunning else { return }
        Self.stop(process)
    }

    private static func stop(_ process: Process) {
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            finished.signal()
        }
        kill(process.processIdentifier, SIGTERM)
        if process.isRunning {
            _ = finished.wait(timeout: .now() + .seconds(3))
        }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
        }
        process.waitUntilExit()
    }

    func terminateDetached() {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        kill(pid, SIGTERM)
        let name = binaryName.replacingOccurrences(of: "'", with: "")
        let script = """
        i=0; while [ $i -lt 30 ]; do kill -0 \(pid) 2>/dev/null || exit 0; sleep 0.1; i=$((i+1)); done; \
        case "$(ps -p \(pid) -o comm= 2>/dev/null)" in *'\(name)') kill -9 \(pid) ;; esac
        """
        let watchdog = Process()
        watchdog.executableURL = URL(fileURLWithPath: "/bin/sh")
        watchdog.arguments = ["-c", script]
        watchdog.standardInput = FileHandle.nullDevice
        watchdog.standardOutput = FileHandle.nullDevice
        watchdog.standardError = FileHandle.nullDevice
        try? watchdog.run()
    }

    private static func listeningBackendPid(socket: URL) async -> pid_t? {
        let client = BackendClient(socketPath: socket.path)
        guard let status = try? await client.status(timeout: 2) else { return nil }
        let pid = pid_t(status.pid)
        guard pid > 0 else { return nil }
        return executablePath(pid)?.lastPathComponent.hasSuffix("metalsharp-backend") == true ? pid : nil
    }

    private static func terminateStaleProductionBackend(socket: URL) async {
        if let pid = await listeningBackendPid(socket: socket) {
            kill(pid, SIGTERM)
            let deadline = ContinuousClock.now + .seconds(3)
            while ContinuousClock.now < deadline && kill(pid, 0) == 0 {
                try? await Task.sleep(for: .milliseconds(200))
            }
            if kill(pid, 0) == 0 { kill(pid, SIGKILL) }
        }
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline && UnixSocketTransport.isListening(socket.path) {
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    private static func sameHome(_ reported: String, _ expected: String) -> Bool {
        let a = URL(fileURLWithPath: reported).resolvingSymlinksInPath().path
        let b = URL(fileURLWithPath: expected).resolvingSymlinksInPath().path
        return !reported.isEmpty && a == b
    }
}

/// Lets app quit end a backend process that has not finished starting.
final class PendingLaunch: Sendable {
    private struct State: @unchecked Sendable {
        var process: Process?
        var cancelled = false
    }

    private let state = Mutex(State())

    var isCancelled: Bool { state.withLock { $0.cancelled } }

    func spawn(_ process: Process) throws {
        try state.withLock { current in
            if current.cancelled { throw CancellationError() }
            do {
                try process.run()
            } catch {
                throw BackendError.transport("Could not spawn packaged C backend")
            }
            current.process = process
        }
    }

    func cancel() {
        state.withLock { current in
            current.cancelled = true
            if let process = current.process, process.isRunning {
                kill(process.processIdentifier, SIGTERM)
            }
        }
    }
}
