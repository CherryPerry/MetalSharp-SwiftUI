import Foundation

struct SharpApp: Identifiable, Hashable {
    var id: String
    var name: String
    var exePath: String
    var installDir: String
    var coverPositionX: Double
    var coverPositionY: Double
    var engine: String
    var launchArgs: [String]
    var userLaunchArgs: [String]
    var bottleId: String
    var windowMode: String
    var gameResolution: String
    var controllerInput: String
    /// Time played, in seconds, as the backend records it when a run ends.
    var playtimeSeconds: Int

    var installerLike: Bool { SharpApp.installerLike(exePath) }

    /// "Played 2h 5m" for this program's total play time; nil before a minute is played.
    var playtimeLabel: String? { SharpApp.playtimeLabel(seconds: playtimeSeconds) }

    /// Matches GPUI `library_model::playtime_label` after `playtime_seconds / 60`.
    static func playtimeLabel(seconds: Int) -> String? {
        let minutes = max(0, seconds) / 60
        switch (minutes / 60, minutes % 60) {
        case (0, 0): return nil
        case (0, let m): return "Played \(m)m"
        case (let h, 0): return "Played \(h)h"
        case (let h, let m): return "Played \(h)h \(m)m"
        }
    }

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
            coverPositionX: JSON.double(value, "cover_position_x") ?? 50,
            coverPositionY: JSON.double(value, "cover_position_y") ?? 50,
            engine: {
                let engine = JSON.string(value, "engine")
                return engine.isEmpty ? "auto" : engine
            }(),
            launchArgs: JSON.strings(value, "launch_args"),
            userLaunchArgs: JSON.strings(value, "user_launch_args"),
            bottleId: JSON.string(value, "bottle_id"),
            windowMode: JSON.string(value, "window_mode"),
            gameResolution: JSON.string(value, "game_resolution"),
            controllerInput: JSON.string(value, "controller_input"),
            playtimeSeconds: max(0, JSON.int(value, "playtime_seconds"))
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
    var steamAppId: Int
    var gameInstallPath: String

    static func from(_ value: [String: Any]) -> Bottle? {
        let id = JSON.string(value, "id")
        guard !id.isEmpty else { return nil }
        return Bottle(
            id: id,
            health: JSON.string(value, "health"),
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
    var file: String
}

struct LogFile: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var lines: [String]
}
