import SwiftUI

struct ProgramSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @State private var tab: GameSettingsTab = .graphics
    @State private var launchArgs = ""
    @State private var dllOverrides = ""
    @State private var envText = ""
    @State private var fpsLimit = 0

    var body: some View {
        Group {
            if let app = model.selected {
                NavigationSplitView {
                    List(GameSettingsTab.allCases, selection: $tab) { item in
                        Label(item.rawValue, systemImage: item.systemImage)
                            .tag(item)
                    }
                    .navigationSplitViewColumnWidth(min: 160, ideal: 180)
                    .navigationTitle(app.name)
                } detail: {
                    Form {
                        Text(tabDescription(tab))
                            .foregroundStyle(.secondary)
                        switch tab {
                        case .graphics: graphics
                        case .runtime: runtime(app)
                        case .advanced: advanced
                        case .display: display(app)
                        case .storage: storage
                        case .remove:
                            HStack {
                                SettingLabel(
                                    title: "Remove from Library",
                                    description: SettingsCopy.text("MetalSharp stops listing it. Its files and the Windows Programs prefix (saves and settings) stay on disk.")
                                )
                                Spacer()
                                Button("Remove from Library…", role: .destructive) { model.confirmRemove = true }
                            }
                        }
                        if tab != .storage && tab != .remove {
                            Text(SettingsCopy.text("Changes apply when the game next starts."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .formStyle(.grouped)
                    .navigationTitle(tab.rawValue)
                }
                .toolbar {
                    ToolbarItemGroup {
                        Button("Tools") { openWindow(id: "program-tools") }
                    }
                }
                .onAppear {
                    launchArgs = model.tuning.launchArgs.isEmpty ? app.userLaunchArgs.joined(separator: " ") : model.tuning.launchArgs
                    dllOverrides = model.tuning.dllOverrides
                    envText = model.tuning.env
                    fpsLimit = model.frameRateDxmt
                    model.loadProgramSettings()
                }
                .onChange(of: model.tuning.env) { _, value in envText = value }
            } else {
                Text("Select a Windows program to change its settings.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: model.selectedId) { _, id in
            if id == nil { dismissWindow(id: "program-settings") }
        }
        .alert("Remove from Library?", isPresented: $model.confirmRemove) {
            Button("Remove", role: .destructive) { model.uninstallSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The program leaves this library. Its files and bottle stay on disk.")
        }
    }

    @ViewBuilder private var graphics: some View {
        Toggle(isOn: Binding(
            get: { model.config["msync"] as? Bool != false },
            set: { model.saveConfig(["msync": $0]) }
        )) {
            SettingLabel(
                title: "msync",
                description: SettingsCopy.text("Shared-memory synchronization, faster than Wine's own in most games. For every game.")
            )
        }
        Toggle(isOn: Binding(
            get: { model.metalFXEnabled },
            set: { model.toggleMetalFX($0) }
        )) {
            SettingLabel(
                title: "MetalFX",
                description: SettingsCopy.text("Renders below the display and upscales with MetalFX: the factor divides the resolution the game is shown. For every game.")
            )
        }
        Toggle(isOn: Binding(
            get: { model.config["metalHud"] as? Bool == true },
            set: { model.saveConfig(["metalHud": $0]) }
        )) {
            SettingLabel(
                title: "Metal HUD",
                description: SettingsCopy.text("Apple's Metal performance HUD over the game, with the metrics chosen under Metrics. For every game.")
            )
        }
        if let app = model.selected {
            Picker(selection: Binding(
                get: { Variant.shared.engineLane(app.engine) },
                set: { model.setEngine(app, engine: $0) }
            )) {
                ForEach(Variant.shared.appEngineOptions(), id: \.0) { option in
                    Text(option.1).tag(option.0)
                }
            } label: {
                SettingLabel(
                    title: "Renderer",
                    description: SettingsCopy.text("Synchronization, upscaling, the drivers the game's graphics run on, and Mullion's switches.")
                )
            }
        }
        ForEach(MullionSwitches.switches, id: \.id) { item in
            Toggle(isOn: Binding(
                get: { item.isOn(model.tuning.env) },
                set: { model.saveTuning(["env": item.turned(model.tuning.env, on: $0)]) }
            )) {
                SettingLabel(title: item.title, description: SettingsCopy.text(item.hint))
            }
        }
        Picker(selection: Binding(
            get: { model.tuning.openglRenderer },
            set: { model.saveTuning(["openglRenderer": $0]) }
        )) {
            Text("WineMetalGL").tag("winemetalgl")
            Text("Zink").tag("zink")
        } label: {
            SettingLabel(
                title: "OpenGL renderer",
                description: SettingsCopy.text("WineMetalGL runs OpenGL on Metal directly. Zink is Mesa's OpenGL on Vulkan, for games WineMetalGL doesn't draw right. This game only.")
            )
        }
        Picker(selection: Binding(
            get: { model.tuning.vulkanRenderer },
            set: { model.saveTuning(["vulkanRenderer": $0]) }
        )) {
            Text("MoltenVK").tag("moltenvk")
            Text("KosmicKrisp").tag("kosmickrisp")
        } label: {
            SettingLabel(
                title: "Vulkan renderer",
                description: SettingsCopy.text(
                    ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
                        ? "MoltenVK, or KosmicKrisp: Mesa's Vulkan driver on Metal, for Vulkan games and Zink. This game only."
                        : "MoltenVK. KosmicKrisp, Mesa's Vulkan on Metal, needs macOS 26 or later."
                )
            )
        }
        Toggle(isOn: Binding(
            get: { MullionSwitches.rtxRemix.isOn(model.tuning.env) },
            set: { model.saveTuning(["env": MullionSwitches.rtxRemix.turned(model.tuning.env, on: $0)]) }
        )) {
            SettingLabel(
                title: MullionSwitches.rtxRemix.title,
                description: SettingsCopy.text(MullionSwitches.rtxRemix.hint)
            )
        }
        if Variant.shared.d3dMetalCacheAvailable {
            Picker(selection: Binding(
                get: { MullionSwitches.d3dMetalCache(model.tuning.env) },
                set: { model.saveTuning(["env": MullionSwitches.withD3DMetalCache(model.tuning.env, choice: $0)]) }
            )) {
                ForEach(MullionSwitches.d3dMetalCacheChoices, id: \.1) { choice in
                    Text(choice.0).tag(choice.1)
                }
                if Variant.shared.d3dMetalCacheNativeAvailable {
                    Text("Full").tag("full")
                }
            } label: {
                SettingLabel(
                    title: "D3DMetal cache",
                    description: SettingsCopy.text(
                        Variant.shared.d3dMetalCacheNativeAvailable
                            ? "For stutter that comes back at every launch. Pipelines keeps the pipelines the game compiled, up to 10 GB. Metal 8 GB gives Metal's own shader cache 8 GB instead of 1, for large games. Experimental, and only on the D3DMetal route. This game only."
                            : "For stutter that comes back at every launch. Pipelines keeps the pipelines the game compiled, up to 10 GB. Experimental, and only on the D3DMetal route. This game only."
                    )
                )
            }
        }
        if Variant.shared.metalReflexAvailable {
            Picker(selection: Binding(
                get: { MullionSwitches.metalReflex(model.tuning.env) },
                set: { model.saveTuning(["env": MullionSwitches.withMetalReflex(model.tuning.env, choice: $0)]) }
            )) {
                ForEach(MullionSwitches.metalReflexChoices, id: \.1) { choice in
                    Text(choice.0).tag(choice.1)
                }
            } label: {
                SettingLabel(
                    title: "Metal Reflex",
                    description: SettingsCopy.text("Low input latency on Mullion and MetalVulkan: each frame starts just                  late enough that it does not wait behind the one the GPU is drawing. Game leaves it to the game's                  own NVIDIA Reflex setting, On paces every game, Boost also asks macOS for exact timers and the                  fastest scheduling. This game only.")
                )
            }
        }
        if Variant.shared.crossArchitectureAvailable {
            Toggle(isOn: Binding(
                get: { MullionSwitches.crossArchitecture.isOn(model.tuning.env) },
                set: { model.saveTuning(["env": MullionSwitches.crossArchitecture.turned(model.tuning.env, on: $0)]) }
            )) {
                SettingLabel(
                    title: MullionSwitches.crossArchitecture.title,
                    description: SettingsCopy.text(MullionSwitches.crossArchitecture.hint)
                )
            }
        }
        if Variant.shared.isFex && Variant.shared.linuxHostAvailableFlag {
            Toggle(isOn: Binding(
                get: { model.tuning.eac },
                set: { model.saveTuning(["eac": $0]) }
            )) {
                SettingLabel(
                    title: "EAC / Linux engine",
                    description: SettingsCopy.text("For games with Easy Anti-Cheat: the game starts on MetalSharp Wine's Linux engine, where EAC's Linux support runs. This game only.")
                )
            }
        }
        Toggle(isOn: Binding(
            get: { model.config["x87Acceleration"] as? Bool == true },
            set: { model.saveConfig(["x87Acceleration": $0]) }
        )) {
            SettingLabel(
                title: "x87 acceleration",
                description: SettingsCopy.text("Rosetta's x87 sidecar, which speeds up old x87 floating point. For every game.")
            )
        }
        Toggle(isOn: Binding(
            get: { model.config["rayTracing"] as? Bool == true },
            set: { model.saveConfig(["rayTracing": $0]) }
        )) {
            SettingLabel(
                title: "Ray tracing",
                description: SettingsCopy.text("MoltenVK's ray tracing pipelines on the VKD3D-Proton lane: DXR 1.1 and feature level 12_2. MoltenVK calls them experimental. For every game.")
            )
        }
    }

    @ViewBuilder private func runtime(_ app: SharpApp) -> some View {
        LabeledContent {
            Text(app.exePath)
        } label: {
            SettingLabel(
                title: "Launch executable",
                description: SettingsCopy.launchExecutableDescription(path: app.exePath)
            )
        }
        Button("Choose EXE…") { model.chooseEXE() }
        Picker(selection: Binding(
            get: { app.controllerInput.isEmpty ? (model.config["controllerInput"] as? String ?? "off") : app.controllerInput },
            set: { model.savePreference(key: "controllerInput", value: $0) }
        )) {
            Text("Off").tag("off")
            Text("Xbox").tag("x")
            Text("DirectInput").tag("d")
        } label: {
            SettingLabel(
                title: "Controller input",
                description: SettingsCopy.text("Shared uses the Windows Programs collection's choice.")
            )
        }
        HStack {
            SettingLabel(
                title: "Report a problem",
                description: SettingsCopy.text("Puts MetalSharp's and this game's logs, its settings and the Mac's details in a zip on the Desktop, to attach to an issue. Nothing is sent.")
            )
            Spacer()
            Button("Report a problem") { model.reportProblem() }
        }
    }

    @ViewBuilder private var advanced: some View {
        SettingLabel(
            title: "Launch arguments",
            description: SettingsCopy.text("Passed to the program at each start; quotes keep spaces in an argument.")
        )
        TextField("Launch arguments", text: $launchArgs)
        Button("Save launch arguments") { model.saveLaunchArgs(launchArgs) }
        SettingLabel(
            title: "Wine tools",
            description: SettingsCopy.text("Wine's own tools, opened in the Wine prefix this game last started in: its configuration, the registry, the task manager, a command prompt, the control panel and the list of installed programs. Run a program starts one of your own there, such as a mod manager.")
        )
        ForEach([
            ("Run a program…", "run"),
            ("Wine configuration", "winecfg"),
            ("Registry editor", "regedit"),
            ("Task manager", "taskmgr"),
            ("Command prompt", "cmd"),
            ("Control panel", "control"),
            ("Installed programs", "uninstaller"),
        ], id: \.1) { tool in
            Button(tool.0) { model.runWineTool(tool.1) }
        }
        SettingLabel(
            title: "DLL overrides",
            description: SettingsCopy.text("For this game's executable: name=n (native), b (builtin), n,b, b,n or d (disabled).")
        )
        TextField("DLL overrides", text: $dllOverrides)
        Button("Save DLL overrides") { model.saveTuning(["dllOverrides": dllOverrides]) }
        Picker(selection: Binding(
            get: { model.tuning.windowsVersion },
            set: { model.saveTuning(["windowsVersion": $0]) }
        )) {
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
        Stepper(value: Binding(
            get: { model.tuning.cpuCores },
            set: { model.saveTuning(["cpuCores": $0]) }
        ), in: 0...64) {
            SettingLabel(
                title: "CPU cores: \(model.tuning.cpuCores == 0 ? "All" : "\(model.tuning.cpuCores)")",
                description: SettingsCopy.text("The processor count the game sees, where MetalSharp starts the game itself.")
            )
        }
        Toggle(isOn: Binding(
            get: { model.tuning.lowPriority },
            set: { model.saveTuning(["lowPriority": $0]) }
        )) {
            SettingLabel(
                title: "Low priority",
                description: SettingsCopy.text("Runs the game at a lower scheduling priority, so the Mac stays responsive.")
            )
        }
        SettingLabel(
            title: "Environment",
            description: SettingsCopy.text("NAME=value, separated by spaces; quotes keep spaces in a value, -NAME removes one.")
        )
        TextField("Environment", text: $envText, axis: .vertical)
        Button("Save environment") { model.saveTuning(["env": envText]) }
        Toggle(isOn: Binding(
            get: { MullionSwitches.displayLog.isOn(model.tuning.env) },
            set: { model.saveTuning(["env": MullionSwitches.displayLog.turned(model.tuning.env, on: $0)]) }
        )) {
            SettingLabel(
                title: MullionSwitches.displayLog.title,
                description: SettingsCopy.text(MullionSwitches.displayLog.hint)
            )
        }
        HStack {
            SettingLabel(
                title: "Mod loader",
                description: SettingsCopy.text("Finds the mod loader in the game's folder (BepInEx, MelonLoader, UE4SS, an ASI loader, a script extender) and has the game load it. Put the loader in the folder first.")
            )
            Spacer()
            Button("Scan for mod loaders") { model.scanModLoaders() }
        }
    }

    @ViewBuilder private func display(_ app: SharpApp) -> some View {
        SettingLabel(
            title: "Name",
            description: SettingsCopy.text("How the game is listed in your library.")
        )
        TextField("Name", text: $model.renameText)
        Button("Rename") { model.renameSelected() }
        Picker(selection: Binding(
            get: { app.windowMode.isEmpty ? (model.config["windowMode"] as? String ?? "default") : app.windowMode },
            set: { model.savePreference(key: "windowMode", value: $0) }
        )) {
            Text("Default").tag("default")
            Text("Windowed").tag("windowed")
            Text("Fullscreen").tag("fullscreen")
            Text("Borderless").tag("borderless")
        } label: {
            SettingLabel(
                title: "Window mode",
                description: SettingsCopy.text("Windowed and a resolution use a Wine virtual desktop. Shared uses the Windows Programs collection's choice.")
            )
        }
        Picker(selection: Binding(
            get: { app.gameResolution.isEmpty ? "default" : app.gameResolution },
            set: { model.savePreference(key: "gameResolution", value: $0) }
        )) {
            Text("Game default").tag("default")
            Text("720p").tag("1280x720")
            Text("1080p").tag("1920x1080")
            Text("1440p").tag("2560x1440")
            Text("4K").tag("3840x2160")
        } label: {
            SettingLabel(
                title: "Resolution",
                description: SettingsCopy.text("The size of the program's virtual desktop.")
            )
        }
        Stepper(value: $fpsLimit, in: 0...240, step: 10) {
            SettingLabel(
                title: "FPS limit: \(fpsLimit == 0 ? "Off" : "\(fpsLimit)")",
                description: SettingsCopy.text("A ceiling on the game's frame rate, for the graphics lane it runs on.")
            )
        }
        .onChange(of: fpsLimit) { _, value in model.setFrameRate(value) }
        Picker(selection: Binding(
            get: { model.tuning.retina },
            set: { model.saveTuning(["retina": $0]) }
        )) {
            Text("Default").tag("default")
            Text("On").tag("on")
            Text("Off").tag("off")
        } label: {
            SettingLabel(
                title: "Retina",
                description: SettingsCopy.text("The game at the display's full resolution. Default follows Settings > General. A launcher that is already running keeps the one it started with.")
            )
        }
        Picker(selection: Binding(
            get: { model.tuning.aspectRatio },
            set: { model.saveTuning(["aspectRatio": $0]) }
        )) {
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
        Toggle(isOn: Binding(
            get: { model.hidden.contains(app.hideKey) },
            set: { model.hideSelected($0) }
        )) {
            SettingLabel(
                title: "Hide this program",
                description: SettingsCopy.text("Takes this game off its store page. Settings > General > Show hidden games lists hidden games again.")
            )
        }
        if let path = model.packedAppPath {
            LabeledContent {
                Text(path)
            } label: {
                SettingLabel(
                    title: "Standalone app",
                    description: SettingsCopy.text("The game as its own app, which opens from Applications or the Dock.")
                )
            }
            Button("Remove packed app") { model.removePackedApp() }
        } else {
            HStack {
                SettingLabel(
                    title: "Standalone app",
                    description: SettingsCopy.text("The game as its own app, which opens from Applications or the Dock.")
                )
                Spacer()
                Button("Pack as .app") { model.packApp() }
            }
        }
    }

    @ViewBuilder private var storage: some View {
        ForEach([
            ("d3dmetal", "D3DMetal", "Shaders Apple's D3DMetal has converted for this game."),
            ("dxmt", "Mullion", "Shaders and pipelines Mullion has built for this game."),
            ("vkd3d", "VKD3D / DXVK", "What VKD3D-Proton, DXVK and MoltenVK keep for this game."),
            ("wine_bare", "OpenGL", "Pipelines WineMetalGL has compiled for this game."),
        ], id: \.0) { lane in
            HStack {
                SettingLabel(title: lane.1, description: SettingsCopy.text(lane.2))
                Spacer()
                Text(model.cacheSizes[lane.0].map(Formatters.bytes) ?? "—")
                    .foregroundStyle(.secondary)
                Button("Remove") { model.clearGameCache(lane.0) }
            }
        }
        Text(SettingsCopy.text("The game makes its shaders again as it runs, so it can stutter or load slower the first time. Saves and settings stay."))
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func tabDescription(_ tab: GameSettingsTab) -> String {
        switch tab {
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
