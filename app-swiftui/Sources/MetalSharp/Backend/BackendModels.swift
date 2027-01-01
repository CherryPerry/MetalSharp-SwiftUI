import Foundation

struct BackendStatus: Sendable {
    var pid: Int
    var home: String
    var variant: Variant
}

extension BackendStatus: Decodable {
    private enum CodingKeys: String, CodingKey {
        case pid
        case home = "metalsharp_home"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pid = container.decodeLenientInt(forKey: .pid)
        home = container.decodeLenientString(forKey: .home)
        variant = try Variant(from: decoder)
    }
}

struct SetupState: Equatable, Sendable {
    var completed: Bool
    var migrationRequired: Bool

    var isReady: Bool { completed && !migrationRequired }
}

extension SetupState: Decodable {
    private enum CodingKeys: String, CodingKey {
        case completed, savedCompleted, runtimeMigrationRequired
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        completed = container.decodeLenientBool(forKey: .completed) || container.decodeLenientBool(forKey: .savedCompleted)
        migrationRequired = container.decodeLenientBool(forKey: .runtimeMigrationRequired)
    }
}

struct LaunchOutcome: Equatable, Sendable {
    var pid: Int
    var warnings: [String]
    var installingWebView2: Bool
}

extension LaunchOutcome: Decodable {
    private enum CodingKeys: String, CodingKey {
        case pid, warnings
        case installingWebView2 = "installing_webview2"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pid = container.decodeLenientInt(forKey: .pid)
        warnings = container.decodeLossyStrings(forKey: .warnings)
        installingWebView2 = container.decodeLenientBool(forKey: .installingWebView2)
    }
}

enum D3DMetalAction: String {
    case play = "play"
    case seedPrefix = "seed-prefix"
    case repairPayload = "repair-gptk-payload"

    var title: String {
        switch self {
        case .play: return "D3DMetal launch"
        case .seedPrefix: return "Seed prefix"
        case .repairPayload: return "Repair GPTK payload"
        }
    }
}

/// A program's own choice over the shared one. An empty value keeps the shared choice.
enum LaunchPreference: String, CaseIterable {
    case windowMode, gameResolution, controllerInput

    var field: WritableKeyPath<SharpApp, String> {
        switch self {
        case .windowMode: return \.windowMode
        case .gameResolution: return \.gameResolution
        case .controllerInput: return \.controllerInput
        }
    }
}

/// Settings shared by every program.
enum SharedSwitch: String, CaseIterable {
    case msync, metalHud, x87Acceleration, rayTracing
}

/// A metric the Metal HUD can show. Raw values are the names `MTL_HUD_ELEMENTS` takes.
enum HUDMetric: String, CaseIterable, Identifiable {
    case fps
    case fpsGraph = "fpsgraph"
    case frameInterval = "frameinterval"
    case frameIntervalGraph = "frameintervalgraph"
    case frameIntervalHistogram = "frameintervalhistogram"
    case presentDelay = "presentdelay"
    case gpuTime = "gputime"
    case gpuTimeline = "gputimeline"
    case commandBuffers = "metalcpu"
    case topCommandBuffers = "toplabeledcommandbuffers"
    case topEncoders = "toplabeledencoders"
    case shaders
    case memory
    case thermal
    case disk
    case frameNumber = "framenumber"
    case device
    case rosetta
    case layerSize = "layersize"
    case layerScale = "layerscale"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fps: return "FPS"
        case .fpsGraph: return "FPS graph"
        case .frameInterval: return "Frame interval"
        case .frameIntervalGraph: return "Frame interval graph"
        case .frameIntervalHistogram: return "Frame interval histogram"
        case .presentDelay: return "Present delay"
        case .gpuTime: return "GPU time"
        case .gpuTimeline: return "GPU timeline"
        case .commandBuffers: return "Command buffers"
        case .topCommandBuffers: return "Top command buffers"
        case .topEncoders: return "Top encoders"
        case .shaders: return "Shader compiler"
        case .memory: return "Memory"
        case .thermal: return "Thermal state"
        case .disk: return "Disk"
        case .frameNumber: return "Frame number"
        case .device: return "Device"
        case .rosetta: return "Rosetta"
        case .layerSize: return "Layer size"
        case .layerScale: return "Layer scale"
        }
    }
}

struct SharedConfig: Equatable, Sendable {
    var msync = true
    var metalHud = false
    /// Empty leaves the HUD's own selection.
    var hudMetrics: Set<HUDMetric> = []
    var x87Acceleration = false
    var rayTracing = false

    init() {}

    subscript(item: SharedSwitch) -> Bool {
        get {
            switch item {
            case .msync: return msync
            case .metalHud: return metalHud
            case .x87Acceleration: return x87Acceleration
            case .rayTracing: return rayTracing
            }
        }
        set {
            switch item {
            case .msync: msync = newValue
            case .metalHud: metalHud = newValue
            case .x87Acceleration: x87Acceleration = newValue
            case .rayTracing: rayTracing = newValue
            }
        }
    }
}

extension SharedConfig: Decodable {
    private enum CodingKeys: String, CodingKey {
        case msync, metalHud, metalHudElements, x87Acceleration, rayTracing
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        msync = (try? container.decode(Bool.self, forKey: .msync)) != false
        metalHud = container.decodeLenientBool(forKey: .metalHud)
        hudMetrics = Set(
            container.decodeLenientString(forKey: .metalHudElements)
                .split(separator: ",")
                .compactMap { HUDMetric(rawValue: String($0)) }
        )
        x87Acceleration = container.decodeLenientBool(forKey: .x87Acceleration)
        rayTracing = container.decodeLenientBool(forKey: .rayTracing)
    }
}

/// MetalFX upscaling for every program. The factor divides the resolution the game renders at.
enum MetalFXMode: CaseIterable, Identifiable, Sendable {
    case off, x1_5, x1_75, x2

    var id: Self { self }

    init(enabled: Bool, factor: Double? = nil) {
        guard enabled else {
            self = .off
            return
        }
        let factor = factor ?? 2
        self = Self.allCases.first { mode in mode.factor.map { abs($0 - factor) < 0.01 } ?? false } ?? .x2
    }

    /// Nil when MetalFX is off.
    var factor: Double? {
        switch self {
        case .off: return nil
        case .x1_5: return 1.5
        case .x1_75: return 1.75
        case .x2: return 2
        }
    }

    var title: String {
        switch self {
        case .off: return "Off"
        case .x1_5: return "1.5×"
        case .x1_75: return "1.75×"
        case .x2: return "2×"
        }
    }
}

extension MetalFXMode: Decodable {
    private enum CodingKeys: String, CodingKey {
        case enabled, factor
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            enabled: container.decodeLenientBool(forKey: .enabled),
            factor: container.decodeLenientDouble(forKey: .factor)
        )
    }
}

enum WineTool: String, CaseIterable, Identifiable {
    case run, winecfg, regedit, taskmgr, cmd, control, uninstaller

    var id: String { rawValue }

    var title: String {
        switch self {
        case .run: return "Run a program…"
        case .winecfg: return "Wine configuration"
        case .regedit: return "Registry editor"
        case .taskmgr: return "Task manager"
        case .cmd: return "Command prompt"
        case .control: return "Control panel"
        case .uninstaller: return "Installed programs"
        }
    }
}

struct LogStream: Equatable, Sendable {
    var lines: [String]
    var total: Int?
}

extension LogStream: Decodable {
    private enum CodingKeys: String, CodingKey {
        case lines, total
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        lines = container.decodeLossyStrings(forKey: .lines)
        total = container.contains(.total) ? container.decodeLenientInt(forKey: .total) : nil
    }
}
