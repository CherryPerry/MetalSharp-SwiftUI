import Combine
import Foundation

enum SettingsChange: Equatable {
    case env(String)
    case envSwitch(EnvSwitch, on: Bool)
    case d3dMetalCache(String)
    case metalReflex(String)
    case dllOverrides(String)
    case modLoaders([FoundModLoader])
    case windowsVersion(String)
    case cpuCores(Int)
    case lowPriority(Bool)
    case retina(String)
    case aspectRatio(String)
    case openglRenderer(String)
    case vulkanRenderer(String)
    case eac(Bool)
    case shared(SharedSwitch, on: Bool)
    case metalFX(Bool)
    case frameRate(Int)
    case lane(String)
    case name(String)
    case launchArgs([String])
    case preference(LaunchPreference, String)
    case coverPosition(x: Double, y: Double)
}

struct SettingsNotice: Equatable {
    var text: String
    var isError = false
    let id = UUID()
}

/// The settings of one program, from the moment they are opened until they are replaced or the program is removed.
@MainActor
final class ProgramSettings: ObservableObject, Identifiable {
    enum LoadState: Equatable {
        case loading
        case failed(String)
        case loaded
    }

    struct Values: Equatable {
        var app: SharpApp
        var tuning = GameTuning()
        var config: SharedConfig?
        var metalFX: MetalFXState?
        var frameRate: Int?
    }

    struct Drafts: Equatable {
        var name = ""
        var launchArgs = ""
        var dllOverrides = ""
        var env = ""
        var coverX = 50.0
        var coverY = 50.0

        init() {}

        init(_ values: Values) {
            name = values.app.name
            launchArgs = LaunchArgs.format(values.app.userLaunchArgs)
            dllOverrides = values.tuning.dllOverrides
            env = values.tuning.env
            coverX = values.app.coverPositionX
            coverY = values.app.coverPositionY
        }

        /// Follows saved values, except where the user has typed something else.
        mutating func follow(from old: Drafts, to new: Drafts) {
            func sync<T: Equatable>(_ field: WritableKeyPath<Drafts, T>) {
                if self[keyPath: field] == old[keyPath: field] { self[keyPath: field] = new[keyPath: field] }
            }
            sync(\.name)
            sync(\.launchArgs)
            sync(\.dllOverrides)
            sync(\.env)
            sync(\.coverX)
            sync(\.coverY)
        }
    }

    /// What the library around these settings provides.
    struct Library {
        var refresh: () async -> Void = {}
        var dropCover: (String) -> Void = { _ in }
        var isHidden: (SharpApp) -> Bool = { _ in false }
        var setHidden: (SharpApp, Bool) -> Void = { _, _ in }
        var report: (SharpApp, GameTuning) throws -> URL = { _, _ in throw BackendError.transport("No report") }
    }

    static let frameRateChoices = [0, 30, 60]

    nonisolated let id: String
    let variant: Variant
    @Published private(set) var state = LoadState.loading
    @Published private(set) var values: Values
    @Published var drafts = Drafts()
    @Published private(set) var cacheSizes: [String: Int] = [:]
    @Published private(set) var packedAppPath: String?
    @Published private(set) var busy = false
    @Published private(set) var hidden: Bool
    @Published var notice: SettingsNotice?

    private let client: BackendClient
    private let library: Library
    private var saved: Values
    private var queue: [SettingsChange] = []
    private var worker: Task<Void, Never>?

    init(app: SharpApp, client: BackendClient, variant: Variant, library: Library = Library()) {
        id = app.id
        self.client = client
        self.variant = variant
        self.library = library
        let initial = Values(app: app)
        saved = initial
        values = initial
        drafts = Drafts(initial)
        hidden = library.isHidden(app)
    }

    var app: SharpApp { values.app }
    var tuning: GameTuning { values.tuning }
    var lane: String { variant.engineLane(app.engine) }
    var lanes: [(String, String)] { variant.appEngineOptions() }
    /// Windows programs take a frame rate limit on Mullion only.
    var frameRateLimit: Int? { lane == "dxmt" ? values.frameRate : nil }

    func preference(_ preference: LaunchPreference) -> String { app[keyPath: preference.field] }

    // MARK: Loading

    func load() async {
        state = .loading
        let client = client, id = id, app = saved.app
        async let config = try? client.sharedConfig()
        async let metalFX = try? client.metalFX()
        async let frameRate = try? client.frameRateLimit()
        async let caches = try? client.cacheSizes(of: app)
        async let packed = try? client.packedAppPath(for: id)
        let tuning: Result<GameTuning, Error>
        do { tuning = .success(try await client.tuning(for: id)) } catch { tuning = .failure(error) }
        saved.config = await config
        saved.metalFX = await metalFX
        saved.frameRate = await frameRate
        cacheSizes = await caches ?? [:]
        packedAppPath = await packed
        switch tuning {
        case .success(let loaded):
            saved.tuning = loaded
            publish()
            state = .loaded
        case .failure(let error):
            publish()
            state = .failed(error.message(or: "Could not load settings"))
        }
    }

    /// Takes the library's newer copy of this program.
    func update(_ app: SharpApp) {
        guard app.id == id, app != saved.app else { return }
        saved.app = app
        publish()
    }

    // MARK: Saving

    func apply(_ change: SettingsChange) {
        switch change {
        case .lane, .name, .coverPosition: break
        default: guard state == .loaded else { return }
        }
        queue.append(change)
        publish()
        guard worker == nil else { return }
        worker = Task {
            while let next = queue.first {
                let kept = await save(next) ? nil : drafts
                queue.removeFirst()
                publish()
                // A rejected draft stays in its field so it can be corrected.
                if let kept {
                    switch next {
                    case .env: drafts.env = kept.env
                    case .dllOverrides: drafts.dllOverrides = kept.dllOverrides
                    case .launchArgs: drafts.launchArgs = kept.launchArgs
                    case .name: drafts.name = kept.name
                    default: break
                    }
                }
            }
            worker = nil
        }
    }

    func settled() async {
        while let worker { await worker.value }
    }

    func saveName() {
        let name = drafts.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            drafts.name = app.name
            return
        }
        drafts.name = name
        if name != app.name { apply(.name(name)) }
    }

    func saveLaunchArgs() {
        let args = LaunchArgs.parse(drafts.launchArgs)
        drafts.launchArgs = LaunchArgs.format(args)
        if args != app.userLaunchArgs { apply(.launchArgs(args)) }
    }

    func saveDLLOverrides() {
        if drafts.dllOverrides != tuning.dllOverrides { apply(.dllOverrides(drafts.dllOverrides)) }
    }

    func saveEnv() {
        if drafts.env != tuning.env { apply(.env(drafts.env)) }
    }

    func saveCoverPosition() {
        guard drafts.coverX != app.coverPositionX || drafts.coverY != app.coverPositionY else { return }
        apply(.coverPosition(x: drafts.coverX, y: drafts.coverY))
    }

    private func publish() {
        var next = saved
        for change in queue { Self.apply(change, to: &next) }
        guard next != values else { return }
        var followed = drafts
        followed.follow(from: Drafts(values), to: Drafts(next))
        values = next
        if followed != drafts { drafts = followed }
    }

    private static func apply(_ change: SettingsChange, to values: inout Values) {
        switch change {
        case .env(let text): values.tuning.env = text
        case .envSwitch(let item, let on): values.tuning.env = item.turned(values.tuning.env, on: on)
        case .d3dMetalCache(let choice): values.tuning.env = MullionSwitches.withD3DMetalCache(values.tuning.env, choice: choice)
        case .metalReflex(let choice): values.tuning.env = MullionSwitches.withMetalReflex(values.tuning.env, choice: choice)
        case .dllOverrides(let text): values.tuning.dllOverrides = text
        case .modLoaders(let found): values.tuning.dllOverrides = ModLoader.dllOverrides(from: found, existing: values.tuning.dllOverrides)
        case .windowsVersion(let value): values.tuning.windowsVersion = value
        case .cpuCores(let value): values.tuning.cpuCores = value
        case .lowPriority(let value): values.tuning.lowPriority = value
        case .retina(let value): values.tuning.retina = value
        case .aspectRatio(let value): values.tuning.aspectRatio = value
        case .openglRenderer(let value): values.tuning.openglRenderer = value
        case .vulkanRenderer(let value): values.tuning.vulkanRenderer = value
        case .eac(let value): values.tuning.eac = value
        case .shared(let item, let on): values.config?[item] = on
        case .metalFX(let on): values.metalFX?.enabled = on
        case .frameRate(let fps): values.frameRate = fps
        case .lane(let lane): values.app.engine = lane
        case .name(let name): values.app.name = name
        case .launchArgs(let args): values.app.userLaunchArgs = args
        case .preference(let preference, let value): values.app[keyPath: preference.field] = value
        case .coverPosition(let x, let y):
            values.app.coverPositionX = x
            values.app.coverPositionY = y
        }
    }

    private func save(_ change: SettingsChange) async -> Bool {
        var next = saved
        Self.apply(change, to: &next)
        var touchesLibrary = true
        var confirmation: String?
        do {
            switch change {
            case .shared(let item, let on):
                saved.config = try await client.setShared(item, on: on)
                touchesLibrary = false
            case .metalFX:
                guard let state = next.metalFX else { return true }
                try await client.setMetalFX(state)
                saved.metalFX = state
                touchesLibrary = false
            case .frameRate(let fps):
                try await client.setFrameRateLimit(fps)
                saved.frameRate = fps
                touchesLibrary = false
            case .lane(let lane):
                try await client.setEngine(lane, for: id)
                saved.app.engine = lane
                confirmation = "Graphics backend updated"
            case .name(let name):
                try await client.rename(id, to: name)
                saved.app.name = name
                confirmation = "Application name updated"
            case .launchArgs(let args):
                try await client.setLaunchArgs(args, for: id)
                saved.app.userLaunchArgs = args
                confirmation = "Launch arguments saved"
            case .preference(let preference, let value):
                try await client.setPreference(preference, to: value, for: id)
                saved.app[keyPath: preference.field] = value
            case .coverPosition(let x, let y):
                try await client.setCoverPosition(x: x, y: y, for: id)
                saved.app.coverPositionX = x
                saved.app.coverPositionY = y
            default:
                touchesLibrary = false
                if next.tuning != saved.tuning {
                    saved.tuning = try await client.saveTuning(next.tuning, from: saved.tuning, for: id)
                }
                switch change {
                case .env: confirmation = "Environment saved"
                case .dllOverrides: confirmation = "DLL overrides saved"
                case .modLoaders(let found): confirmation = "Turned on \(found.map(\.name).joined(separator: ", "))"
                default: break
                }
            }
        } catch {
            fail(error, Self.fallback(for: change))
            return false
        }
        if let confirmation { notice = SettingsNotice(text: confirmation) }
        if touchesLibrary { Task { await library.refresh() } }
        return true
    }

    private static func fallback(for change: SettingsChange) -> String {
        switch change {
        case .metalFX: return "Could not update MetalFX"
        case .frameRate: return "Failed to update the frame rate limit"
        case .lane, .name, .launchArgs, .preference, .coverPosition: return "Request failed"
        default: return "Could not save settings"
        }
    }

    // MARK: Actions

    func run(_ tool: WineTool, program: URL? = nil) async {
        await perform("Could not open the tool") {
            try await client.runWineTool(tool, program: program, for: id)
        }
    }

    func scanModLoaders() async {
        let app = app
        let found = await Task.detached {
            var folders = [URL(fileURLWithPath: app.installDir)]
            let exeDir = URL(fileURLWithPath: app.exeAbsolute).deletingLastPathComponent()
            if exeDir.path != app.installDir { folders.append(exeDir) }
            return ModLoader.detect(in: folders)
        }.value
        if found.isEmpty {
            notice = SettingsNotice(text: "No mod loaders found")
        } else {
            apply(.modLoaders(found))
        }
    }

    func clearCache(_ lane: String) async {
        await perform("Could not clear the cache", success: "Cache cleared") {
            try await client.clearCache(lane: lane, of: app)
            if let sizes = try? await client.cacheSizes(of: app) { cacheSizes = sizes }
        }
    }

    func pack() async {
        await perform("Could not pack the app", success: "Packed \(app.name)") {
            packedAppPath = try await client.packApp(app)
        }
    }

    func unpack() async {
        await perform("Could not remove the app", success: "Removed \(app.name)'s app") {
            try await client.removePackedApp(for: id)
            packedAppPath = nil
        }
    }

    func setExecutable(_ file: URL) async {
        await perform("Request failed", success: "Launch executable updated") {
            try await client.setExecutable(file, for: id)
            await library.refresh()
        }
    }

    func setCover(_ file: URL) async {
        await perform("Request failed", success: "Cover updated") {
            try await client.setCover(file, for: id)
            library.dropCover(id)
            await library.refresh()
        }
    }

    func runD3DMetal(_ action: D3DMetalAction, bottle: Bottle) async {
        await perform("\(action.title) failed", success: "\(action.title) complete") {
            try await client.runD3DMetal(action, bottle: bottle, app: app)
            await library.refresh()
        }
    }

    func remove() async {
        await perform("Request failed") {
            try await client.uninstall(id)
            await library.refresh()
        }
    }

    func setHidden(_ value: Bool) {
        library.setHidden(app, value)
        hidden = value
    }

    func reportProblem() {
        do {
            let zip = try library.report(app, saved.tuning)
            notice = SettingsNotice(text: "Wrote \(zip.lastPathComponent) to the Desktop")
        } catch {
            notice = SettingsNotice(text: error.localizedDescription, isError: true)
        }
    }

    private func perform(_ fallback: String, success: String? = nil, _ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await work()
            if let success { notice = SettingsNotice(text: success) }
        } catch {
            fail(error, fallback)
        }
    }

    private func fail(_ error: Error, _ fallback: String) {
        notice = SettingsNotice(text: error.message(or: fallback), isError: true)
    }
}
