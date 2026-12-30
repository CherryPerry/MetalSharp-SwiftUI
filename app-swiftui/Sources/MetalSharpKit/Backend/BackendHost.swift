import Darwin
import Foundation

final class BackendHost: RunningBackend, @unchecked Sendable {
    private var process: Process?
    let client: BackendClient
    let variant: Variant
    private let binaryName: String

    private init(process: Process, client: BackendClient, variant: Variant, config: HostConfig) {
        self.process = process
        self.client = client
        self.variant = variant
        self.binaryName = config.binary.lastPathComponent
    }

    var isRunning: Bool { process?.isRunning ?? false }

    static func start(_ config: HostConfig, launch: PendingLaunch = PendingLaunch()) async throws -> BackendHost {
        let socket = config.socket
        if !config.validation {
            await terminateStaleProductionBackend(socket: socket)
        }
        if socketInUse(socket) {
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
        env["METALSHARP_BUNDLE_DIR"] = config.resources.appendingPathComponent("bundles").path
        let installer = config.resources.appendingPathComponent("scripts/tools/install-homebrew.sh")
        if FileManager.default.fileExists(atPath: installer.path) {
            env["METALSHARP_HOMEBREW_INSTALLER"] = installer.path
        } else {
            env["METALSHARP_HOMEBREW_INSTALLER"] = HostConfig.repoRoot().appendingPathComponent("tools/install-homebrew.sh").path
        }
        let pathParts = [
            config.resources.appendingPathComponent("tools").path,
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
            let tool = config.resources.appendingPathComponent("tools/\(file)")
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
        let deadline = Date().addingTimeInterval(15)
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
            if Date() >= deadline {
                stop(process)
                throw BackendError.transport("Owned backend did not become ready within 15 seconds")
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    func stop() {
        guard let process, process.isRunning else { return }
        Self.stop(process)
        self.process = nil
    }

    private static func stop(_ process: Process) {
        kill(process.processIdentifier, SIGTERM)
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline && process.isRunning {
            Thread.sleep(forTimeInterval: 0.025)
        }
        if process.isRunning {
            process.terminate()
            kill(process.processIdentifier, SIGKILL)
        }
        process.waitUntilExit()
    }

    func terminateDetached() {
        guard let process, process.isRunning else { return }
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
        self.process = nil
    }

    private static func socketInUse(_ socket: URL) -> Bool {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socket.path.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return false }
        withUnsafeMutableBytes(of: &addr.sun_path) { buffer in
            buffer.initializeMemory(as: UInt8.self, repeating: 0)
            for (index, byte) in pathBytes.enumerated() { buffer[index] = byte }
        }
        let result = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        return result == 0
    }

    private static func listeningBackendPid(socket: URL) async -> pid_t? {
        let client = BackendClient(socketPath: socket.path)
        guard let status = try? await client.status(timeout: 2) else { return nil }
        let pid = pid_t(status.pid)
        guard pid > 0 else { return nil }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-o", "comm=", "-p", "\(pid)"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try? task.run()
        task.waitUntilExit()
        let name = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.hasSuffix("metalsharp-backend") ? pid : nil
    }

    private static func terminateStaleProductionBackend(socket: URL) async {
        if let pid = await listeningBackendPid(socket: socket) {
            kill(pid, SIGTERM)
            let deadline = Date().addingTimeInterval(3)
            while Date() < deadline && kill(pid, 0) == 0 {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            kill(pid, SIGKILL)
        }
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline && socketInUse(socket) {
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
    }

    private static func sameHome(_ reported: String, _ expected: String) -> Bool {
        let a = URL(fileURLWithPath: reported).resolvingSymlinksInPath().path
        let b = URL(fileURLWithPath: expected).resolvingSymlinksInPath().path
        return !reported.isEmpty && a == b
    }
}

/// Lets app quit end a backend process that has not finished starting.
final class PendingLaunch: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func spawn(_ process: Process) throws {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw CancellationError() }
        do {
            try process.run()
        } catch {
            throw BackendError.transport("Could not spawn packaged C backend")
        }
        self.process = process
    }

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        if let process, process.isRunning { kill(process.processIdentifier, SIGTERM) }
    }
}
