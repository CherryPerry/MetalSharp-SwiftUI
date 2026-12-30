import Foundation

struct BackendStatus {
    var pid: Int
    var home: String
    var variant: Variant

    init(_ value: [String: Any]) {
        pid = JSON.int(value, "pid")
        home = JSON.string(value, "metalsharp_home")
        variant = Variant(status: value)
    }
}

struct SetupState: Equatable {
    var completed: Bool
    var migrationRequired: Bool

    var isReady: Bool { completed && !migrationRequired }

    init(_ value: [String: Any]) {
        completed = JSON.bool(value, "completed") || JSON.bool(value, "savedCompleted")
        migrationRequired = JSON.bool(value, "runtimeMigrationRequired")
    }
}

struct LaunchOutcome: Equatable {
    var pid: Int
    var warnings: [String]
    var installingWebView2: Bool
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

struct SharedConfig: Equatable {
    var msync = true
    var metalHud = false
    /// Empty leaves the HUD's own selection.
    var hudMetrics: Set<HUDMetric> = []
    var x87Acceleration = false
    var rayTracing = false

    init() {}

    init(_ value: [String: Any]) {
        msync = value["msync"] as? Bool != false
        metalHud = JSON.bool(value, "metalHud")
        hudMetrics = Set(JSON.string(value, "metalHudElements").split(separator: ",").compactMap { HUDMetric(rawValue: String($0)) })
        x87Acceleration = JSON.bool(value, "x87Acceleration")
        rayTracing = JSON.bool(value, "rayTracing")
    }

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

/// MetalFX upscaling for every program. The factor divides the resolution the game renders at.
enum MetalFXMode: CaseIterable, Identifiable {
    case off, x1_5, x1_75, x2

    var id: Self { self }

    init(_ value: [String: Any]) {
        guard JSON.bool(value, "enabled") else {
            self = .off
            return
        }
        let factor = JSON.double(value, "factor") ?? 2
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

struct LogStream: Equatable {
    var lines: [String]
    var total: Int?
}
