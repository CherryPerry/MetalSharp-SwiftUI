import Foundation

struct SharpApp: Identifiable, Hashable {
    var id: String
    var name: String
    var exePath: String
    var installDir: String
    var cover: String
    var coverPositionX: Double
    var coverPositionY: Double
    var engine: String
    var launchArgs: [String]
    var userLaunchArgs: [String]
    var bottleId: String
    var installedAt: Int
    var sizeBytes: Int
    var adoptedFrom: String
    var windowMode: String
    var gameResolution: String
    var controllerInput: String

    var installerLike: Bool { SharpApp.installerLike(exePath) }

    static func installerLike(_ exe: String) -> Bool {
        let base = exe.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init)?.lowercased() ?? exe.lowercased()
        return base.contains("setup") || base.contains("install") || base.hasSuffix(".msi")
    }

    static func from(_ value: [String: Any]) -> SharpApp? {
        let id = JSON.string(value, "id")
        guard !id.isEmpty else { return nil }
        return SharpApp(
            id: id,
            name: JSON.string(value, "name"),
            exePath: JSON.string(value, "exe_path"),
            installDir: JSON.string(value, "install_dir"),
            cover: JSON.string(value, "cover"),
            coverPositionX: JSON.double(value, "cover_position_x") ?? 50,
            coverPositionY: JSON.double(value, "cover_position_y") ?? 50,
            engine: {
                let engine = JSON.string(value, "engine")
                return engine.isEmpty ? "auto" : engine
            }(),
            launchArgs: JSON.strings(value, "launch_args"),
            userLaunchArgs: JSON.strings(value, "user_launch_args"),
            bottleId: JSON.string(value, "bottle_id"),
            installedAt: JSON.int(value, "installed_at"),
            sizeBytes: JSON.int(value, "size_bytes"),
            adoptedFrom: JSON.string(value, "adopted_from"),
            windowMode: JSON.string(value, "window_mode"),
            gameResolution: JSON.string(value, "game_resolution"),
            controllerInput: JSON.string(value, "controller_input")
        )
    }

    var exeAbsolute: String {
        if exePath.hasPrefix("/") { return exePath }
        let trimmed = installDir.hasSuffix("/") ? String(installDir.dropLast()) : installDir
        let relative = exePath.hasPrefix("./") ? String(exePath.dropFirst(2)) : exePath
        return "\(trimmed)/\(relative)"
    }

    var hideKey: String { "windows:\(id)" }
}

struct Bottle: Identifiable, Hashable {
    var id: String
    var health: String
    var runtimeProfile: String
    var steamAppId: Int
    var gameInstallPath: String

    static func from(_ value: [String: Any]) -> Bottle? {
        let id = JSON.string(value, "id")
        guard !id.isEmpty else { return nil }
        return Bottle(
            id: id,
            health: JSON.string(value, "health"),
            runtimeProfile: JSON.string(value, "runtime_profile"),
            steamAppId: JSON.int(value, "steam_app_id"),
            gameInstallPath: JSON.string(value, "game_install_path")
        )
    }

    var badge: String {
        switch health {
        case "ready": return "Installed"
        case "needs_repair": return "Bottle needs repair"
        case "partial": return "Partial install"
        default: return "Not installed"
        }
    }
}

struct GameTuning: Equatable {
    var env = ""
    var dllOverrides = ""
    var windowsVersion = "default"
    var cpuCores = 0
    var lowPriority = false
    var retina = "default"
    var aspectRatio = "default"
    var openglRenderer = "winemetalgl"
    var vulkanRenderer = "moltenvk"
    var eac = false

    static func from(_ value: [String: Any]) -> GameTuning {
        var tuning = GameTuning()
        tuning.env = JSON.string(value, "env")
        tuning.dllOverrides = JSON.string(value, "dllOverrides")
        let windows = JSON.string(value, "windowsVersion")
        tuning.windowsVersion = windows.isEmpty ? "default" : windows
        tuning.cpuCores = JSON.int(value, "cpuCores")
        tuning.lowPriority = JSON.bool(value, "lowPriority")
        let retina = JSON.string(value, "retina")
        tuning.retina = retina.isEmpty ? "default" : retina
        let aspect = JSON.string(value, "aspectRatio")
        tuning.aspectRatio = aspect.isEmpty ? "default" : aspect
        let gl = JSON.string(value, "openglRenderer")
        tuning.openglRenderer = gl.isEmpty ? "winemetalgl" : gl
        let vk = JSON.string(value, "vulkanRenderer")
        tuning.vulkanRenderer = vk.isEmpty ? "moltenvk" : vk
        tuning.eac = JSON.bool(value, "eac")
        return tuning
    }

    func fields(changedFrom saved: GameTuning) -> [String: Any] {
        var fields: [String: Any] = [:]
        func add<T: Equatable>(_ key: String, _ field: KeyPath<GameTuning, T>) {
            if self[keyPath: field] != saved[keyPath: field] { fields[key] = self[keyPath: field] }
        }
        add("env", \.env)
        add("dllOverrides", \.dllOverrides)
        add("windowsVersion", \.windowsVersion)
        add("cpuCores", \.cpuCores)
        add("lowPriority", \.lowPriority)
        add("retina", \.retina)
        add("aspectRatio", \.aspectRatio)
        add("openglRenderer", \.openglRenderer)
        add("vulkanRenderer", \.vulkanRenderer)
        add("eac", \.eac)
        return fields
    }
}

struct CrashReport: Identifiable, Hashable {
    var id: String { file.isEmpty ? name + timestamp : file }
    var name: String
    var pipeline: String
    var source: String
    var timestamp: String
    var sizeBytes: Int
    var file: String
}

struct LogFile: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var lines: [String]
}
