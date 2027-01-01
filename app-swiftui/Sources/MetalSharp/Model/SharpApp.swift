import Foundation

struct SharpApp: Identifiable, Hashable, Sendable {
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

    var exeAbsolute: String {
        if exePath.hasPrefix("/") { return exePath }
        let trimmed = installDir.hasSuffix("/") ? String(installDir.dropLast()) : installDir
        let relative = exePath.hasPrefix("./") ? String(exePath.dropFirst(2)) : exePath
        return "\(trimmed)/\(relative)"
    }

    var hideKey: String { "windows:\(id)" }
}

extension SharpApp: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, name, engine
        case exePath = "exe_path"
        case installDir = "install_dir"
        case coverPositionX = "cover_position_x"
        case coverPositionY = "cover_position_y"
        case launchArgs = "launch_args"
        case userLaunchArgs = "user_launch_args"
        case bottleId = "bottle_id"
        case windowMode = "window_mode"
        case gameResolution = "game_resolution"
        case controllerInput = "controller_input"
        case playtimeSeconds = "playtime_seconds"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = container.decodeLenientString(forKey: .id)
        guard !id.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "Missing program id")
        }
        self.id = id
        name = container.decodeLenientString(forKey: .name)
        exePath = container.decodeLenientString(forKey: .exePath)
        installDir = container.decodeLenientString(forKey: .installDir)
        coverPositionX = (try? container.decode(Double.self, forKey: .coverPositionX)) ?? 50
        coverPositionY = (try? container.decode(Double.self, forKey: .coverPositionY)) ?? 50
        let engine = container.decodeLenientString(forKey: .engine)
        self.engine = engine.isEmpty ? "auto" : engine
        launchArgs = container.decodeLossyStrings(forKey: .launchArgs)
        userLaunchArgs = container.decodeLossyStrings(forKey: .userLaunchArgs)
        bottleId = container.decodeLenientString(forKey: .bottleId)
        windowMode = container.decodeLenientString(forKey: .windowMode)
        gameResolution = container.decodeLenientString(forKey: .gameResolution)
        controllerInput = container.decodeLenientString(forKey: .controllerInput)
        playtimeSeconds = max(0, container.decodeLenientInt(forKey: .playtimeSeconds))
    }
}

struct Bottle: Identifiable, Hashable, Sendable {
    var id: String
    var health: String
    var steamAppId: Int
    var gameInstallPath: String

    var badge: String {
        switch health {
        case "ready": return "Installed"
        case "needs_repair": return "Bottle needs repair"
        case "partial": return "Partial install"
        default: return "Not installed"
        }
    }
}

extension Bottle: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, health
        case steamAppId = "steam_app_id"
        case gameInstallPath = "game_install_path"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = container.decodeLenientString(forKey: .id)
        guard !id.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "Missing bottle id")
        }
        self.id = id
        health = container.decodeLenientString(forKey: .health)
        steamAppId = container.decodeLenientInt(forKey: .steamAppId)
        gameInstallPath = container.decodeLenientString(forKey: .gameInstallPath)
    }
}

struct GameTuning: Equatable, Sendable {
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

    /// The fields that differ from `saved`, plus the program they belong to.
    func patch(changedFrom saved: GameTuning, provider: String, id: String) -> GameTuningPatch {
        GameTuningPatch(provider: provider, id: id, changes: self, saved: saved)
    }
}

extension GameTuning: Decodable {
    private enum CodingKeys: String, CodingKey {
        case env, dllOverrides, windowsVersion, cpuCores, lowPriority, retina, aspectRatio
        case openglRenderer, vulkanRenderer, eac
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        env = container.decodeLenientString(forKey: .env)
        dllOverrides = container.decodeLenientString(forKey: .dllOverrides)
        let windows = container.decodeLenientString(forKey: .windowsVersion)
        windowsVersion = windows.isEmpty ? "default" : windows
        cpuCores = container.decodeLenientInt(forKey: .cpuCores)
        lowPriority = container.decodeLenientBool(forKey: .lowPriority)
        let retina = container.decodeLenientString(forKey: .retina)
        self.retina = retina.isEmpty ? "default" : retina
        let aspect = container.decodeLenientString(forKey: .aspectRatio)
        aspectRatio = aspect.isEmpty ? "default" : aspect
        let gl = container.decodeLenientString(forKey: .openglRenderer)
        openglRenderer = gl.isEmpty ? "winemetalgl" : gl
        let vk = container.decodeLenientString(forKey: .vulkanRenderer)
        vulkanRenderer = vk.isEmpty ? "moltenvk" : vk
        eac = container.decodeLenientBool(forKey: .eac)
    }
}

/// A `/game-tuning` save: `provider`, `id`, and only the fields that changed.
struct GameTuningPatch: Encodable, Sendable {
    var provider: String
    var id: String
    var env: String?
    var dllOverrides: String?
    var windowsVersion: String?
    var cpuCores: Int?
    var lowPriority: Bool?
    var retina: String?
    var aspectRatio: String?
    var openglRenderer: String?
    var vulkanRenderer: String?
    var eac: Bool?

    init(provider: String, id: String, changes: GameTuning, saved: GameTuning) {
        self.provider = provider
        self.id = id
        if changes.env != saved.env { env = changes.env }
        if changes.dllOverrides != saved.dllOverrides { dllOverrides = changes.dllOverrides }
        if changes.windowsVersion != saved.windowsVersion { windowsVersion = changes.windowsVersion }
        if changes.cpuCores != saved.cpuCores { cpuCores = changes.cpuCores }
        if changes.lowPriority != saved.lowPriority { lowPriority = changes.lowPriority }
        if changes.retina != saved.retina { retina = changes.retina }
        if changes.aspectRatio != saved.aspectRatio { aspectRatio = changes.aspectRatio }
        if changes.openglRenderer != saved.openglRenderer { openglRenderer = changes.openglRenderer }
        if changes.vulkanRenderer != saved.vulkanRenderer { vulkanRenderer = changes.vulkanRenderer }
        if changes.eac != saved.eac { eac = changes.eac }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(provider, forKey: .provider)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(env, forKey: .env)
        try container.encodeIfPresent(dllOverrides, forKey: .dllOverrides)
        try container.encodeIfPresent(windowsVersion, forKey: .windowsVersion)
        try container.encodeIfPresent(cpuCores, forKey: .cpuCores)
        try container.encodeIfPresent(lowPriority, forKey: .lowPriority)
        try container.encodeIfPresent(retina, forKey: .retina)
        try container.encodeIfPresent(aspectRatio, forKey: .aspectRatio)
        try container.encodeIfPresent(openglRenderer, forKey: .openglRenderer)
        try container.encodeIfPresent(vulkanRenderer, forKey: .vulkanRenderer)
        try container.encodeIfPresent(eac, forKey: .eac)
    }

    private enum CodingKeys: String, CodingKey {
        case provider, id, env, dllOverrides, windowsVersion, cpuCores, lowPriority
        case retina, aspectRatio, openglRenderer, vulkanRenderer, eac
    }
}

struct CrashReport: Identifiable, Hashable, Sendable {
    var id: String { file.isEmpty ? name + timestamp : file }
    var name: String
    var pipeline: String
    var source: String
    var timestamp: String
    var file: String
}

extension CrashReport: Decodable {
    private enum CodingKeys: String, CodingKey {
        case name, pipeline, source, timestamp, file
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = container.decodeLenientString(forKey: .name)
        pipeline = container.decodeLenientString(forKey: .pipeline)
        source = container.decodeLenientString(forKey: .source)
        timestamp = container.decodeLenientString(forKey: .timestamp)
        file = container.decodeLenientString(forKey: .file)
    }
}

struct LogFile: Identifiable, Hashable, Sendable {
    var id: String { name }
    var name: String
    var lines: [String]
}

extension LogFile: Decodable {
    private enum CodingKeys: String, CodingKey {
        case name, lines
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = container.decodeLenientString(forKey: .name)
        lines = container.decodeLossyStrings(forKey: .lines)
    }
}
