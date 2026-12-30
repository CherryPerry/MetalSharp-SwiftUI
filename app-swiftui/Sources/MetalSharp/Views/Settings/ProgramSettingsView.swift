import SwiftUI

/// Hosts the pinned program's settings in a window and closes it when they go away.
struct ProgramSettingsHost<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    var window: String
    @ViewBuilder var content: (ProgramSettings) -> Content

    var body: some View {
        Group {
            if let settings = model.settings {
                content(settings)
                    .id(settings.id)
                    .modifier(NoticeOverlay(settings: settings))
            } else {
                Text("Select a Windows program to change its settings.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            // Opened from the Window menu with nothing pinned yet.
            if model.settings == nil, let app = model.selected { model.openSettings(for: app) }
        }
        .onChange(of: model.settings == nil) { _, closed in
            if closed { dismissWindow(id: window) }
        }
    }
}

private struct NoticeOverlay: ViewModifier {
    @ObservedObject var settings: ProgramSettings

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let notice = settings.notice {
                Banner(text: notice.text, error: notice.isError) {
                    if settings.notice?.id == notice.id { settings.notice = nil }
                }
                .id(notice.id)
            }
        }
    }
}

extension View {
    func confirmRemoval(of settings: ProgramSettings, isPresented: Binding<Bool>) -> some View {
        alert("Remove from Library?", isPresented: isPresented) {
            Button("Remove", role: .destructive) { Task { await settings.remove() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The program leaves this library. Its files and bottle stay on disk.")
        }
    }
}

extension ProgramSettings {
    func binding<T>(_ value: @escaping (ProgramSettings) -> T, _ change: @escaping (T) -> SettingsChange) -> Binding<T> {
        Binding(get: { value(self) }, set: { self.apply(change($0)) })
    }

    func binding<T>(_ field: WritableKeyPath<GameTuning, T>) -> Binding<T> {
        binding({ $0.tuning[keyPath: field] }, { .set(field, $0) })
    }

    func binding<C: EnvChoice>(_ choice: C.Type) -> Binding<C> {
        binding({ C(env: $0.tuning.env) }, { .envChoice($0) })
    }
}

extension LanePicker where Label == Text {
    init(_ title: String, settings: ProgramSettings) {
        self.init(title, variant: settings.variant, engine: settings.app.engine) { settings.apply(.lane($0)) }
    }
}

/// A text field that saves its draft on Return, when it loses focus, and when it goes away.
private struct DraftField: View {
    let title: String
    let description: String?
    @Binding var text: String
    let save: () -> Void
    @FocusState private var focused: Bool

    init(_ title: String, description: String? = nil, text: Binding<String>, save: @escaping () -> Void) {
        self.title = title
        self.description = description
        _text = text
        self.save = save
    }

    var body: some View {
        TextField(text: $text, prompt: Text("None")) {
            Text(title)
            if let description { Text(description) }
        }
        .focused($focused)
        .onSubmit(save)
        .onChange(of: focused) { _, focused in
            if !focused { save() }
        }
        .onDisappear(perform: save)
    }
}

private struct HUDMetricsPicker: View {
    @ObservedObject var settings: ProgramSettings

    private var chosen: Set<HUDMetric> { settings.values.config?.hudMetrics ?? [] }

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Text(SettingsCopy.text("None chosen shows the HUD's own selection."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                    ForEach(Array(stride(from: 0, to: HUDMetric.allCases.count, by: 2)), id: \.self) { start in
                        GridRow {
                            ForEach(HUDMetric.allCases[start..<min(start + 2, HUDMetric.allCases.count)]) { metric in
                                Toggle(metric.title, isOn: settings.binding(
                                    { $0.values.config?.hudMetrics.contains(metric) ?? false },
                                    { .hudMetric(metric, on: $0) }
                                ))
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        } label: {
            LabeledContent("Metrics", value: chosen.isEmpty ? "HUD default" : "\(chosen.count)")
        }
    }
}

struct ProgramSettingsView: View {
    var body: some View {
        ProgramSettingsHost(window: "program-settings") { ProgramSettingsForm(settings: $0) }
    }
}

private struct ProgramSettingsForm: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var settings: ProgramSettings
    @Environment(\.openWindow) private var openWindow
    @State private var tab: GameSettingsTab = .graphics
    @State private var confirmRemove = false

    private var variant: Variant { settings.variant }

    var body: some View {
        let app = settings.app
        NavigationSplitView {
            List(GameSettingsTab.allCases, selection: $tab) { item in
                Label(item.rawValue, systemImage: item.systemImage)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
            .navigationTitle(app.name)
        } detail: {
            Form {
                switch settings.state {
                case .loading:
                    ProgressView("Loading settings…")
                case .failed(let message):
                    Text(message).foregroundStyle(.red)
                    Button("Retry") { Task { await settings.load() } }
                case .loaded:
                    EmptyView()
                }
                Group {
                    switch tab {
                    case .graphics: graphics
                    case .runtime: runtime(app)
                    case .advanced: advanced
                    case .display: display
                    case .storage: storage
                    case .remove:
                        Section {
                            LabeledContent {
                                Button("Remove from Library…", role: .destructive) { confirmRemove = true }
                            } label: {
                                SettingLabel(
                                    title: "Remove from Library",
                                    description: SettingsCopy.text("MetalSharp stops listing it. Its files and the Windows Programs prefix (saves and settings) stay on disk.")
                                )
                            }
                        } header: {
                            Text(tab.description).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(settings.state != .loaded && tab != .remove)
            }
            .formStyle(.grouped)
            .navigationTitle(tab.rawValue)
        }
        .toolbar {
            ToolbarItemGroup {
                Button("Tools", systemImage: "wrench.and.screwdriver") { openWindow(id: "program-tools") }
                    .help("Tools")
            }
        }
        .confirmRemoval(of: settings, isPresented: $confirmRemove)
    }

    private func shared(_ item: SharedSwitch) -> Binding<Bool> {
        settings.binding({ ($0.values.config ?? SharedConfig())[item] }, { .shared(item, on: $0) })
    }

    private func envSwitch(_ item: EnvSwitch) -> some View {
        Toggle(isOn: settings.binding({ item.isOn($0.tuning.env) }, { .envSwitch(item, on: $0) })) {
            SettingLabel(title: item.title, description: SettingsCopy.text(item.hint))
        }
    }

    private func chooseExecutable() {
        guard let url = HostActions.pickFile(title: "Windows program", extensions: ["exe"]) else { return }
        Task { await settings.setExecutable(url) }
    }

    private func run(_ tool: WineTool) {
        var program: URL?
        if tool == .run {
            guard let url = HostActions.pickFile(title: "Windows program", extensions: ["exe", "msi", "bat", "cmd"]) else { return }
            program = url
        }
        Task { await settings.run(tool, program: program) }
    }

    @ViewBuilder private var graphics: some View {
        Section {
            Toggle(isOn: shared(.msync)) {
                SettingLabel(
                    title: "msync",
                    description: SettingsCopy.text("Shared-memory synchronization, faster than Wine's own in most games. For every game.")
                )
            }
            .disabled(settings.values.config == nil)
            Picker(selection: settings.binding({ $0.values.metalFX ?? .off }, SettingsChange.metalFX)) {
                ForEach(MetalFXMode.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel(
                    title: "MetalFX",
                    description: SettingsCopy.text("Renders below the display and upscales with MetalFX: the factor divides the resolution the game is shown. For every game.")
                )
            }
            .disabled(settings.values.metalFX == nil)
            Toggle(isOn: shared(.metalHud)) {
                SettingLabel(
                    title: "Metal HUD",
                    description: SettingsCopy.text("Apple's Metal performance HUD over the game, with the metrics chosen under Metrics. For every game.")
                )
            }
            .disabled(settings.values.config == nil)
            HUDMetricsPicker(settings: settings)
                .disabled(settings.values.config == nil)
            LanePicker(variant: variant, engine: settings.app.engine, select: { settings.apply(.lane($0)) }) {
                SettingLabel(
                    title: "Renderer",
                    description: SettingsCopy.text("Synchronization, upscaling, the drivers the game's graphics run on, and Mullion's switches.")
                )
            }
            ForEach(MullionSwitches.switches, id: \.id) { envSwitch($0) }
            Picker(selection: settings.binding(\.openglRenderer)) {
                Text("WineMetalGL").tag("winemetalgl")
                Text("Zink").tag("zink")
            } label: {
                SettingLabel(
                    title: "OpenGL renderer",
                    description: SettingsCopy.text("WineMetalGL runs OpenGL on Metal directly. Zink is Mesa's OpenGL on Vulkan, for games WineMetalGL doesn't draw right. This game only.")
                )
            }
            Picker(selection: settings.binding(\.vulkanRenderer)) {
                Text("MoltenVK").tag("moltenvk")
                Text("KosmicKrisp").tag("kosmickrisp")
            } label: {
                SettingLabel(
                    title: "Vulkan renderer",
                    description: SettingsCopy.text("MoltenVK, or KosmicKrisp: Mesa's Vulkan driver on Metal, for Vulkan games and Zink. This game only.")
                )
            }
            envSwitch(MullionSwitches.rtxRemix)
            if variant.d3dMetalCacheAvailable {
                Picker(selection: settings.binding(D3DMetalCache.self)) {
                    ForEach(D3DMetalCache.choices(for: variant, current: D3DMetalCache(env: settings.tuning.env)), id: \.self) {
                        Text($0.title).tag($0)
                    }
                } label: {
                    SettingLabel(
                        title: "D3DMetal cache",
                        description: SettingsCopy.text(
                            variant.d3dMetalCacheNativeAvailable
                                ? "For stutter that comes back at every launch. Pipelines keeps the pipelines the game compiled, up to 10 GB. Metal 8 GB gives Metal's own shader cache 8 GB instead of 1, for large games. Experimental, and only on the D3DMetal route. This game only."
                                : "For stutter that comes back at every launch. Pipelines keeps the pipelines the game compiled, up to 10 GB. Experimental, and only on the D3DMetal route. This game only."
                        )
                    )
                }
            }
            if variant.metalReflexAvailable {
                Picker(selection: settings.binding(MetalReflex.self)) {
                    ForEach(MetalReflex.allCases, id: \.self) {
                        Text($0.title).tag($0)
                    }
                } label: {
                    SettingLabel(
                        title: "Metal Reflex",
                        description: SettingsCopy.text("Low input latency on Mullion and MetalVulkan: each frame starts just                  late enough that it does not wait behind the one the GPU is drawing. Game leaves it to the game's                  own NVIDIA Reflex setting, On paces every game, Boost also asks macOS for exact timers and the                  fastest scheduling. This game only.")
                    )
                }
            }
            if variant.crossArchitectureAvailable {
                envSwitch(MullionSwitches.crossArchitecture)
            }
            if variant.linuxHostAvailable {
                Toggle(isOn: settings.binding(\.eac)) {
                    SettingLabel(
                        title: "EAC / Linux engine",
                        description: SettingsCopy.text("For games with Easy Anti-Cheat: the game starts on MetalSharp Wine's Linux engine, where EAC's Linux support runs. This game only.")
                    )
                }
            }
            Toggle(isOn: shared(.x87Acceleration)) {
                SettingLabel(
                    title: "x87 acceleration",
                    description: SettingsCopy.text("Rosetta's x87 sidecar, which speeds up old x87 floating point. For every game.")
                )
            }
            .disabled(settings.values.config == nil)
            Toggle(isOn: shared(.rayTracing)) {
                SettingLabel(
                    title: "Ray tracing",
                    description: SettingsCopy.text("MoltenVK's ray tracing pipelines on the VKD3D-Proton lane: DXR 1.1 and feature level 12_2. MoltenVK calls them experimental. For every game.")
                )
            }
            .disabled(settings.values.config == nil)
        } header: {
            Text(tab.description).font(.subheadline).foregroundStyle(.secondary)
        } footer: {
            Text(SettingsCopy.text("Changes apply when the game next starts."))
        }
    }

    @ViewBuilder private func runtime(_ app: SharpApp) -> some View {
        Section {
            LabeledContent {
                Button("Choose EXE…") { chooseExecutable() }
            } label: {
                SettingLabel(title: "Launch executable", description: app.exePath)
            }
            Picker(selection: settings.binding({ $0.preference(.controllerInput) }, { .preference(.controllerInput, $0) })) {
                Text("Shared").tag("")
                Text("Off").tag("off")
                Text("Xbox").tag("x")
                Text("DirectInput").tag("d")
            } label: {
                SettingLabel(
                    title: "Controller input",
                    description: SettingsCopy.text("Shared uses the Windows Programs collection's choice.")
                )
            }
            LabeledContent {
                Button("Report a problem") { settings.reportProblem() }
            } label: {
                SettingLabel(
                    title: "Report a problem",
                    description: SettingsCopy.text("Puts MetalSharp's and this game's logs, its settings and the Mac's details in a zip on the Desktop, to attach to an issue. Nothing is sent.")
                )
            }
        } header: {
            Text(tab.description).font(.subheadline).foregroundStyle(.secondary)
        } footer: {
            Text(SettingsCopy.text("Changes apply when the game next starts."))
        }
    }

    @ViewBuilder private var advanced: some View {
        Section {
            DraftField("Launch arguments", text: $settings.drafts.launchArgs, save: settings.saveLaunchArgs)
        } header: {
            Text(tab.description).font(.subheadline).foregroundStyle(.secondary)
        } footer: {
            Text(SettingsCopy.text("Passed to the program at each start; quotes keep spaces in an argument."))
        }
        Section {
            ForEach(WineTool.allCases) { tool in
                Button(tool.title) { run(tool) }
            }
        } header: {
            Text("Wine tools")
        } footer: {
            Text(SettingsCopy.text("Wine's own tools, opened in the Wine prefix this game last started in: its configuration, the registry, the task manager, a command prompt, the control panel and the list of installed programs. Run a program starts one of your own there, such as a mod manager."))
        }
        Section {
            DraftField("DLL overrides", text: $settings.drafts.dllOverrides, save: settings.saveDLLOverrides)
        } footer: {
            Text(SettingsCopy.text("For this game's executable: name=n (native), b (builtin), n,b, b,n or d (disabled)."))
        }
        Section {
            Picker(selection: settings.binding(\.windowsVersion)) {
                Text("Default").tag("default")
                Text("Windows XP").tag("winxp")
                Text("Windows 7").tag("win7")
                Text("Windows 8.1").tag("win81")
                Text("Windows 10").tag("win10")
                Text("Windows 11").tag("win11")
            } label: {
                SettingLabel(
                    title: "Windows version",
                    description: SettingsCopy.text("The version Wine reports to this game's executable.")
                )
            }
            Stepper(value: settings.binding(\.cpuCores), in: 0...64) {
                SettingLabel(
                    title: "CPU cores: \(settings.tuning.cpuCores == 0 ? "All" : "\(settings.tuning.cpuCores)")",
                    description: SettingsCopy.text("The processor count the game sees, where MetalSharp starts the game itself.")
                )
            }
            Toggle(isOn: settings.binding(\.lowPriority)) {
                SettingLabel(
                    title: "Low priority",
                    description: SettingsCopy.text("Runs the game at a lower scheduling priority, so the Mac stays responsive.")
                )
            }
        }
        Section {
            DraftField("Environment", text: $settings.drafts.env, save: settings.saveEnv)
        } footer: {
            Text(SettingsCopy.text("NAME=value, separated by spaces; quotes keep spaces in a value, -NAME removes one."))
        }
        Section {
            envSwitch(MullionSwitches.displayLog)
            LabeledContent {
                Button("Scan for mod loaders") { Task { await settings.scanModLoaders() } }
            } label: {
                SettingLabel(
                    title: "Mod loader",
                    description: SettingsCopy.text("Finds the mod loader in the game's folder (BepInEx, MelonLoader, UE4SS, an ASI loader, a script extender) and has the game load it. Put the loader in the folder first.")
                )
            }
        } footer: {
            Text(SettingsCopy.text("Changes apply when the game next starts."))
        }
    }

    @ViewBuilder private var display: some View {
        Section {
            DraftField(
                "Name",
                description: SettingsCopy.text("How the game is listed in your library."),
                text: $settings.drafts.name,
                save: settings.saveName
            )
            Picker(selection: settings.binding({ $0.preference(.windowMode) }, { .preference(.windowMode, $0) })) {
                Text("Shared").tag("")
                Text("Default").tag("default")
                Text("Windowed").tag("windowed")
                Text("Fullscreen").tag("fullscreen")
            } label: {
                SettingLabel(
                    title: "Window mode",
                    description: SettingsCopy.text("Windowed and a resolution use a Wine virtual desktop. Shared uses the Windows Programs collection's choice.")
                )
            }
            Picker(selection: settings.binding({ $0.preference(.gameResolution) }, { .preference(.gameResolution, $0) })) {
                Text("Shared").tag("")
                Text("Game default").tag("default")
                Text("720p").tag("1280x720")
                Text("1080p").tag("1920x1080")
                Text("1440p").tag("2560x1440")
                Text("4K").tag("3840x2160")
                let custom = settings.preference(.gameResolution)
                if !["", "default", "1280x720", "1920x1080", "2560x1440", "3840x2160"].contains(custom) {
                    Text(custom).tag(custom)
                }
            } label: {
                SettingLabel(
                    title: "Resolution",
                    description: SettingsCopy.text("The size of the program's virtual desktop.")
                )
            }
            if settings.frameRateLimit != nil {
                Picker(selection: settings.binding({ $0.frameRateLimit ?? 0 }, SettingsChange.frameRate)) {
                    ForEach(ProgramSettings.frameRateChoices, id: \.self) { fps in
                        Text(fps == 0 ? "Off" : "\(fps)").tag(fps)
                    }
                } label: {
                    SettingLabel(
                        title: "FPS limit",
                        description: SettingsCopy.text("A ceiling on the game's frame rate, for the graphics lane it runs on.")
                    )
                }
            }
            Picker(selection: settings.binding(\.retina)) {
                Text("Default").tag("default")
                Text("On").tag("on")
                Text("Off").tag("off")
            } label: {
                SettingLabel(
                    title: "Retina",
                    description: SettingsCopy.text("The game at the display's full resolution. Default follows Settings > General. A launcher that is already running keeps the one it started with.")
                )
            }
            Picker(selection: settings.binding(\.aspectRatio)) {
                Text("Default").tag("default")
                Text("16:9").tag("16:9")
                Text("16:10").tag("16:10")
                Text("4:3").tag("4:3")
                Text("21:9").tag("21:9")
            } label: {
                SettingLabel(
                    title: "Aspect ratio",
                    description: SettingsCopy.text("Holds the game to this screen shape, full screen with black bars. Try 16:9 when a game is cut off or misplaced on a MacBook display. Not used in Windowed mode or with a resolution set.")
                )
            }
            Toggle(isOn: Binding(get: { model.isHidden(settings.app) }, set: { model.setHidden(settings.app, $0) })) {
                SettingLabel(
                    title: "Hide this program",
                    description: SettingsCopy.text("Takes this game off its store page. Settings > General > Show hidden games lists hidden games again.")
                )
            }
        } header: {
            Text(tab.description).font(.subheadline).foregroundStyle(.secondary)
        } footer: {
            Text(SettingsCopy.text("Changes apply when the game next starts."))
        }
    }

    @ViewBuilder private var storage: some View {
        Section {
            ForEach(Lane.allCases) { lane in
                LabeledContent {
                    HStack {
                        Text(settings.cacheSizes[lane.rawValue].map { $0.formatted(.byteCount(style: .memory)) } ?? "—")
                            .foregroundStyle(.secondary)
                        Button("Remove") { Task { await settings.clearCache(lane) } }.disabled(settings.busy)
                    }
                } label: {
                    SettingLabel(title: lane.title, description: SettingsCopy.text(cacheDescription(lane)))
                }
            }
        } header: {
            Text(tab.description).font(.subheadline).foregroundStyle(.secondary)
        } footer: {
            Text(SettingsCopy.text("The game makes its shaders again as it runs, so it can stutter or load slower the first time. Saves and settings stay."))
        }
    }

    private func cacheDescription(_ lane: Lane) -> String {
        switch lane {
        case .d3dMetal: return "Shaders Apple's D3DMetal has converted for this game."
        case .mullion: return "Shaders and pipelines Mullion has built for this game."
        case .vkd3d: return "What VKD3D-Proton, DXVK and MoltenVK keep for this game."
        case .openGL: return "Pipelines WineMetalGL has compiled for this game."
        }
    }
}

private enum GameSettingsTab: String, CaseIterable, Identifiable {
    case graphics = "Graphics"
    case runtime = "Runtime"
    case advanced = "Advanced"
    case display = "Display"
    case storage = "Storage"
    case remove = "Remove"
    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .graphics: return "slider.horizontal.3"
        case .runtime: return "play.circle"
        case .advanced: return "gearshape.2"
        case .display: return "display"
        case .storage: return "internaldrive"
        case .remove: return "trash"
        }
    }

    var description: String {
        switch self {
        case .graphics:
            return SettingsCopy.text("Synchronization, upscaling, the drivers the game's graphics run on, and Mullion's switches.")
        case .runtime:
            return SettingsCopy.text("The Metal HUD, which executable starts, the Steam emulator, Easy Anti-Cheat and controllers.")
        case .advanced:
            return SettingsCopy.text("The game's own environment, DLL overrides, Windows version, CPU cores and priority.")
        case .display:
            return SettingsCopy.text("How the game is shown: its name, window, resolution, frame rate and Retina.")
        case .storage:
            return SettingsCopy.text("The shader caches this game has made on this Mac, one for each graphics route.")
        case .remove:
            return SettingsCopy.text("Remove the game from this Mac, or a Windows program from the library.")
        }
    }
}
