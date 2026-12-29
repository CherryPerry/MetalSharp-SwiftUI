import Darwin
import Foundation

final class BackendHost: @unchecked Sendable {
    private var process: Process?
    let client: BackendClient
    let config: HostConfig
    private let binaryName: String

    private init(process: Process, client: BackendClient, config: HostConfig) {
        self.process = process
        self.client = client
        self.config = config
        self.binaryName = config.binary.lastPathComponent
    }

    var pid: Int32 { process?.processIdentifier ?? 0 }

    var isRunning: Bool { process?.isRunning ?? false }

    static func start(_ config: HostConfig) throws -> BackendHost {
        let socket = config.socket
        if !config.validation {
            terminateStaleProductionBackend(socket: socket)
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
        do {
            try process.run()
        } catch {
            throw BackendError.transport("Could not spawn packaged C backend")
        }

        let client = BackendClient(socketPath: socket.path, token: token)
        let host = BackendHost(process: process, client: client, config: config)
        let deadline = Date().addingTimeInterval(15)
        while true {
            if !process.isRunning {
                host.stop()
                throw BackendError.transport("C backend exited during startup")
            }
            if let reply = try? client.request(method: "GET", path: "/status", timeout: 0.5),
               JSON.isOK(reply),
               JSON.int(reply, "pid") == Int(process.processIdentifier),
               sameHome(JSON.string(reply, "metalsharp_home"), config.home.path)
            {
                Variant.shared.setFromReply(reply)
                return host
            }
            if Date() >= deadline {
                host.stop()
                throw BackendError.transport("Owned backend did not become ready within 15 seconds")
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    func stop() {
        guard let process, process.isRunning else { return }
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
        self.process = nil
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

    private static func listeningBackendPid(socket: URL) -> pid_t? {
        let client = BackendClient(socketPath: socket.path)
        guard let status = try? client.request(method: "GET", path: "/status", timeout: 2) else { return nil }
        let pid = pid_t(JSON.int(status, "pid"))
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

    private static func terminateStaleProductionBackend(socket: URL) {
        if let pid = listeningBackendPid(socket: socket) {
            kill(pid, SIGTERM)
            let deadline = Date().addingTimeInterval(3)
            while Date() < deadline && kill(pid, 0) == 0 {
                Thread.sleep(forTimeInterval: 0.2)
            }
            kill(pid, SIGKILL)
        }
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline && socketInUse(socket) {
            Thread.sleep(forTimeInterval: 0.15)
        }
    }

    private static func sameHome(_ reported: String, _ expected: String) -> Bool {
        let a = URL(fileURLWithPath: reported).resolvingSymlinksInPath().path
        let b = URL(fileURLWithPath: expected).resolvingSymlinksInPath().path
        return !reported.isEmpty && a == b
    }
}
