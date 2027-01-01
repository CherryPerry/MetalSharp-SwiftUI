import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var pane: SettingsPane = .general

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $pane) { item in
                Label(item.rawValue, systemImage: item.systemImage)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
            .navigationTitle("Settings")
        } detail: {
            Form {
                Section {
                    switch pane {
                    case .storage:
                        LabeledContent {
                            HStack {
                                Button(SettingsCopy.settings("ui.settings.openData")) {
                                    if let home = model.home { HostActions.openFolder(home) }
                                }
                                Button(SettingsCopy.settings("ui.settings.openLogs")) {
                                    if let home = model.home {
                                        HostActions.openFolder(home.appending(path: "logs"))
                                    }
                                }
                            }
                        } label: {
                            SettingLabel(
                                title: SettingsCopy.settings("ui.settings.dataFolder"),
                                description: SettingsCopy.settings("ui.settingsDesc.dataFolder")
                            )
                        }
                        ForEach(cacheRows, id: \.lane) { row in
                            LabeledContent {
                                Button(SettingsCopy.settings("ui.settings.clear")) { model.clearLaneCache(row.lane) }
                            } label: {
                                SettingLabel(title: "\(row.name) Cache", description: SettingsCopy.text(row.description))
                            }
                        }
                    case .advanced:
                        LabeledContent {
                            Text(model.backendAlive ? SettingsCopy.settings("ui.settings.connected") : SettingsCopy.settings("ui.settings.offline"))
                        } label: {
                            SettingLabel(
                                title: "Backend",
                                description: SettingsCopy.text("Manages game launches and your connected libraries.")
                            )
                        }
                        LabeledContent {
                            Button("Restart backend") { model.restartBackend() }
                        } label: {
                            SettingLabel(
                                title: "Restart backend",
                                description: SettingsCopy.text("Restart game services if a launcher stops responding.")
                            )
                        }
                        LabeledContent {
                            Button(SettingsCopy.settings("ui.settings.forceKill")) { model.forceKill() }
                        } label: {
                            SettingLabel(
                                title: SettingsCopy.settings("ui.settings.forceKill"),
                                description: SettingsCopy.settings("ui.settingsDesc.forceKill")
                            )
                        }
                    case .general:
                        Toggle(isOn: Binding(
                            get: { model.showHidden },
                            set: { model.setShowHidden($0) }
                        )) {
                            SettingLabel(
                                title: "Show hidden programs",
                                description: SettingsCopy.hiddenProgramsDescription(count: model.hidden.count)
                            )
                        }
                        LabeledContent {
                            Button(SettingsCopy.settings("ui.settings.openData")) {
                                if let home = model.home { HostActions.openFolder(home) }
                            }
                        } label: {
                            SettingLabel(
                                title: SettingsCopy.settings("ui.settings.dataFolder"),
                                description: SettingsCopy.settings("ui.settingsDesc.dataFolder")
                            )
                        }
                    }
                } header: {
                    Text(pane.description).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(pane.rawValue)
            .task { await model.loadSettingsCaches() }
        }
        .task {
            while !Task.isCancelled {
                model.checkBackend()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private var cacheRows: [(lane: String, name: String, description: String)] {
        let rows = [
            ("dxmt", "Mullion (DXMT)", "Mullion's shader databases per game, and Metal's pipeline cache that every Mullion game shares (cleared only after you confirm)"),
            ("vkd3d", "VKD3D-Proton", "VKD3D-Proton's pipeline cache and DXVK state caches for games on the VKD3D-Proton lane"),
            ("dxvk", "DXVK", "DXVK's state caches for games on the DXVK lane"),
            ("d3dmetal", "D3DMetal", "Metal's shader cache for games on Apple's D3DMetal lane"),
        ]
        let present = model.cacheLanes
        return rows.filter { present.isEmpty || present.contains($0.0) }.map { ($0.0, $0.1, $0.2) }
    }
}

private enum SettingsPane: String, CaseIterable, Identifiable {
    case general = "General"
    case storage = "Storage"
    case advanced = "Advanced"
    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .general: return "gearshape"
        case .storage: return "internaldrive"
        case .advanced: return "wrench.and.screwdriver"
        }
    }

    var description: String {
        switch self {
        case .general: return SettingsCopy.settings("settings.category_general_desc")
        case .storage: return SettingsCopy.settings("settings.category_storage_desc")
        case .advanced: return SettingsCopy.settings("settings.category_advanced_desc")
        }
    }
}
