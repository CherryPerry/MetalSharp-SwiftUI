import SwiftUI
import UniformTypeIdentifiers

/// Hosts the pinned program's settings in a window and closes it when they go away.
struct ProgramSettingsHost<Content: View>: View {
    @Environment(AppModel.self) private var model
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

struct NoticeOverlay: ViewModifier {
    var settings: ProgramSettings

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let notice = settings.notice {
                Banner(notice: notice) {
                    if settings.notice?.id == notice.id { settings.notice = nil }
                }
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

    func binding<E: RawRepresentable>(
        _ field: WritableKeyPath<GameTuning, String>,
        as type: E.Type,
        fallback: E
    ) -> Binding<E> where E.RawValue == String {
        binding(
            { E(rawValue: $0.tuning[keyPath: field]) ?? fallback },
            { .set(field, $0.rawValue) }
        )
    }

    func preferenceBinding<E: RawRepresentable>(
        _ preference: LaunchPreference,
        as type: E.Type,
        fallback: E
    ) -> Binding<E> where E.RawValue == String {
        binding(
            { E(rawValue: $0.preference(preference)) ?? fallback },
            { .preference(preference, $0.rawValue) }
        )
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
    @State private var isDirty = false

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
        .onChange(of: text) { _, _ in
            isDirty = true
        }
        .onSubmit {
            save()
            isDirty = false
        }
        .onChange(of: focused) { _, focused in
            if !focused, isDirty {
                save()
                isDirty = false
            }
        }
        .onDisappear {
            if isDirty {
                save()
                isDirty = false
            }
        }
    }
}

private struct HUDMetricsPicker: View {
    var settings: ProgramSettings

    private var chosen: Set<HUDMetric> { settings.values.config?.hudMetrics ?? [] }

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Text(SettingsCopy.text("None chosen shows the HUD's own selection."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), alignment: .leading),
                        GridItem(.flexible(), alignment: .leading),
                    ],
                    alignment: .leading,
                    spacing: 8
                ) {
                    ForEach(HUDMetric.allCases) { metric in
                        Toggle(metric.title, isOn: settings.binding(
                            { $0.values.config?.hudMetrics.contains(metric) ?? false },
                            { .hudMetric(metric, on: $0) }
                        ))
                        .toggleStyle(.checkbox)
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
        ProgramSettingsHost(window: SceneID.programSettings) { ProgramSettingsForm(settings: $0) }
    }
}

private struct ProgramSettingsForm: View {
    @Environment(AppModel.self) private var model
    @Bindable var settings: ProgramSettings
    @State private var tab: GameSettingsTab = .graphics
    @State private var confirmRemove = false
    @State private var showTools = false
    @State private var activeImport: FileImport?

    private var variant: Variant { settings.variant }
    private var loaded: Bool { settings.state == .loaded }

    private enum FileImport {
        case executable, program

        var contentTypes: [UTType] {
            let extensions: [String]
            switch self {
            case .executable: extensions = ["exe"]
            case .program: extensions = ["exe", "msi", "bat", "cmd"]
            }
            let types = extensions.compactMap { UTType(filenameExtension: $0) }
            return types.isEmpty ? [.item] : types
        }
    }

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
            .formStyle(.grouped)
            .navigationTitle(tab.rawValue)
        }
        .toolbar {
            ToolbarItemGroup {
                Button("Tools", systemImage: "wrench.and.screwdriver") { showTools = true }
                    .help("Tools")
            }
        }
        .sheet(isPresented: $showTools) { ProgramToolsView(settings: settings) }
        .confirmRemoval(of: settings, isPresented: $confirmRemove)
        .fileImporter(
            isPresented: Binding(get: { activeImport != nil }, set: { if !$0 { activeImport = nil } }),
            allowedContentTypes: activeImport?.contentTypes ?? [.item]
        ) { result in
            let kind = activeImport
            activeImport = nil
            guard case .success(let url) = result, let kind else { return }
            Task {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                switch kind {
                case .executable:
                    await settings.setExecutable(url)
                case .program:
                    await settings.run(.run, program: url)
                }
            }
        }
    }

    private func shared(_ item: SharedSwitch) -> Binding<Bool> {
        settings.binding({ ($0.values.config ?? SharedConfig())[item] }, { .shared(item, on: $0) })
    }

    private func envSwitch(_ item: EnvSwitch) -> some View {
        Toggle(isOn: settings.binding({ item.isOn($0.tuning.env) }, { .envSwitch(item, on: $0) })) {
            SettingLabel(title: item.title, description: SettingsCopy.text(item.hint))
        }
        .disabled(!loaded)
    }

    private func run(_ tool: WineTool) {
        if tool == .run {
            activeImport = .program
            return
        }
        Task { await settings.run(tool) }
    }

    @ViewBuilder private var graphics: some View {
        Section {
            Toggle(isOn: shared(.msync)) {
                SettingLabel(
                    title: "msync",
                    description: SettingsCopy.text("Shared-memory synchronization, faster than Wine's own in most games. For every game.")
                )
            }
            .disabled(!loaded || settings.values.config == nil)
            Picker(selection: settings.binding({ $0.values.metalFX ?? .off }, SettingsChange.metalFX)) {
                ForEach(MetalFXMode.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel(
                    title: "MetalFX",
                    description: SettingsCopy.text("Renders below the display and upscales with MetalFX: the factor divides the resolution the game is shown. For every game.")
                )
            }
            .disabled(!loaded || settings.values.metalFX == nil)
            Toggle(isOn: shared(.metalHud)) {
                SettingLabel(
                    title: "Metal HUD",
                    description: SettingsCopy.text("Apple's Metal performance HUD over the game, with the metrics chosen under Metrics. For every game.")
                )
            }
            .disabled(!loaded || settings.values.config == nil)
            HUDMetricsPicker(settings: settings)
                .disabled(!loaded || settings.values.config == nil)
            LanePicker(variant: variant, engine: settings.app.engine, select: { settings.apply(.lane($0)) }) {
                SettingLabel(
                    title: "Renderer",
                    description: SettingsCopy.text("Synchronization, upscaling, the drivers the game's graphics run on, and Mullion's switches.")
                )
            }
            ForEach(MullionSwitches.switches, id: \.id) { envSwitch($0) }
            Picker(selection: settings.binding(\.openglRenderer, as: OpenGLRenderer.self, fallback: .winemetalgl)) {
                ForEach(OpenGLRenderer.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel(
                    title: "OpenGL renderer",
                    description: SettingsCopy.text("WineMetalGL runs OpenGL on Metal directly. Zink is Mesa's OpenGL on Vulkan, for games WineMetalGL doesn't draw right. This game only.")
                )
            }
            .disabled(!loaded)
            Picker(selection: settings.binding(\.vulkanRenderer, as: VulkanRenderer.self, fallback: .moltenvk)) {
                ForEach(VulkanRenderer.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel(
                    title: "Vulkan renderer",
                    description: SettingsCopy.text("MoltenVK, or KosmicKrisp: Mesa's Vulkan driver on Metal, for Vulkan games and Zink. This game only.")
                )
            }
            .disabled(!loaded)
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
                .disabled(!loaded)
            }
            if variant.metalReflexAvailable {
                Picker(selection: settings.binding(MetalReflex.self)) {
                    ForEach(MetalReflex.allCases, id: \.self) {
                        Text($0.title).tag($0)
                    }
                } label: {
                    SettingLabel(
                        title: "Metal Reflex",
                        description: SettingsCopy.text("Low input latency on Mullion and MetalVulkan: each frame starts just late enough that it does not wait behind the one the GPU is drawing. Game leaves it to the game's own NVIDIA Reflex setting, On paces every game, Boost also asks macOS for exact timers and the fastest scheduling. This game only.")
                    )
                }
                .disabled(!loaded)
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
                .disabled(!loaded)
            }
            Toggle(isOn: shared(.x87Acceleration)) {
                SettingLabel(
                    title: "x87 acceleration",
                    description: SettingsCopy.text("Rosetta's x87 sidecar, which speeds up old x87 floating point. For every game.")
                )
            }
            .disabled(!loaded || settings.values.config == nil)
            Toggle(isOn: shared(.rayTracing)) {
                SettingLabel(
                    title: "Ray tracing",
                    description: SettingsCopy.text("MoltenVK's ray tracing pipelines on the VKD3D-Proton lane: DXR 1.1 and feature level 12_2. MoltenVK calls them experimental. For every game.")
                )
            }
            .disabled(!loaded || settings.values.config == nil)
        } header: {
            Text(tab.description).font(.subheadline).foregroundStyle(.secondary)
        } footer: {
            Text(SettingsCopy.text("Changes apply when the game next starts."))
        }
    }

    @ViewBuilder private func runtime(_ app: SharpApp) -> some View {
        Section {
            LabeledContent {
                Button("Choose EXE…") { activeImport = .executable }
            } label: {
                SettingLabel(title: "Launch executable", description: app.exePath)
            }
            Picker(selection: settings.preferenceBinding(.controllerInput, as: ControllerInput.self, fallback: .shared)) {
                ForEach(ControllerInput.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel(
                    title: "Controller input",
                    description: SettingsCopy.text("Shared uses the Windows Programs collection's choice.")
                )
            }
            .disabled(!loaded)
            LabeledContent {
                Button("Report a problem") { settings.reportProblem() }
            } label: {
                SettingLabel(
                    title: "Report a problem",
                    description: SettingsCopy.text("Puts MetalSharp's and this game's logs, its settings and the Mac's details in a zip on the Desktop, to attach to an issue. Nothing is sent.")
                )
            }
            .disabled(!loaded)
        } header: {
            Text(tab.description).font(.subheadline).foregroundStyle(.secondary)
        } footer: {
            Text(SettingsCopy.text("Changes apply when the game next starts."))
        }
    }

    @ViewBuilder private var advanced: some View {
        Section {
            DraftField("Launch arguments", text: $settings.drafts.launchArgs, save: settings.saveLaunchArgs)
                .disabled(!loaded)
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
                .disabled(!loaded)
        } footer: {
            Text(SettingsCopy.text("For this game's executable: name=n (native), b (builtin), n,b, b,n or d (disabled)."))
        }
        Section {
            Picker(selection: settings.binding(\.windowsVersion, as: WindowsVersion.self, fallback: .default)) {
                ForEach(WindowsVersion.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel(
                    title: "Windows version",
                    description: SettingsCopy.text("The version Wine reports to this game's executable.")
                )
            }
            .disabled(!loaded)
            Stepper(value: settings.binding(\.cpuCores), in: 0...64) {
                SettingLabel(
                    title: "CPU cores: \(settings.tuning.cpuCores == 0 ? "All" : "\(settings.tuning.cpuCores)")",
                    description: SettingsCopy.text("The processor count the game sees, where MetalSharp starts the game itself.")
                )
            }
            .disabled(!loaded)
            Toggle(isOn: settings.binding(\.lowPriority)) {
                SettingLabel(
                    title: "Low priority",
                    description: SettingsCopy.text("Runs the game at a lower scheduling priority, so the Mac stays responsive.")
                )
            }
            .disabled(!loaded)
        }
        Section {
            DraftField("Environment", text: $settings.drafts.env, save: settings.saveEnv)
                .disabled(!loaded)
        } footer: {
            Text(SettingsCopy.text("NAME=value, separated by spaces; quotes keep spaces in a value, -NAME removes one."))
        }
        Section {
            envSwitch(MullionSwitches.displayLog)
            LabeledContent {
                Button("Scan for mod loaders") { Task { await settings.scanModLoaders() } }
                    .disabled(!loaded)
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
            Picker(selection: settings.preferenceBinding(.windowMode, as: WindowMode.self, fallback: .shared)) {
                ForEach(WindowMode.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel(
                    title: "Window mode",
                    description: SettingsCopy.text("Windowed and a resolution use a Wine virtual desktop. Shared uses the Windows Programs collection's choice.")
                )
            }
            .disabled(!loaded)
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
            .disabled(!loaded)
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
                .disabled(!loaded)
            }
            Picker(selection: settings.binding(\.retina, as: RetinaMode.self, fallback: .default)) {
                ForEach(RetinaMode.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel(
                    title: "Retina",
                    description: SettingsCopy.text("The game at the display's full resolution. Default follows Settings > General. A launcher that is already running keeps the one it started with.")
                )
            }
            .disabled(!loaded)
            Picker(selection: settings.binding(\.aspectRatio, as: AspectRatio.self, fallback: .default)) {
                ForEach(AspectRatio.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel(
                    title: "Aspect ratio",
                    description: SettingsCopy.text("Holds the game to this screen shape, full screen with black bars. Try 16:9 when a game is cut off or misplaced on a MacBook display. Not used in Windowed mode or with a resolution set.")
                )
            }
            .disabled(!loaded)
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
                        Button("Remove") { Task { await settings.clearCache(lane) } }.disabled(settings.busy || !loaded)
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
