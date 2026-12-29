import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var pane = "General"

    var body: some View {
        NavigationSplitView {
            List(["General", "Storage", "Advanced"], id: \.self, selection: $pane) { item in
                Label(item, systemImage: settingsIcon(item))
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
            .navigationTitle("Settings")
        } detail: {
            Form {
                Text(categoryDescription(pane))
                    .foregroundStyle(.secondary)
                switch pane {
                case "Storage":
                    HStack {
                        SettingLabel(
                            title: SettingsCopy.settings("ui.settings.dataFolder"),
                            description: SettingsCopy.settings("ui.settingsDesc.dataFolder")
                        )
                        Spacer()
                        Button(SettingsCopy.settings("ui.settings.openData")) {
                            if let home = model.configHost?.home { HostActions.openFolder(home) }
                        }
                        Button(SettingsCopy.settings("ui.settings.openLogs")) {
                            if let home = model.configHost?.home {
                                HostActions.openFolder(home.appendingPathComponent("logs"))
                            }
                        }
                    }
                    ForEach(cacheRows, id: \.lane) { row in
                        HStack {
                            SettingLabel(title: "\(row.name) Cache", description: SettingsCopy.text(row.description))
                            Spacer()
                            Button(SettingsCopy.settings("ui.settings.clear")) { model.clearLaneCache(row.lane) }
                        }
                    }
                case "Advanced":
                    LabeledContent {
                        Text(model.backendAlive ? SettingsCopy.settings("ui.settings.connected") : SettingsCopy.settings("ui.settings.offline"))
                    } label: {
                        SettingLabel(
                            title: "Backend",
                            description: SettingsCopy.text("Manages game launches and your connected libraries.")
                        )
                    }
                    HStack {
                        SettingLabel(
                            title: "Restart backend",
                            description: SettingsCopy.text("Restart game services if a launcher stops responding.")
                        )
                        Spacer()
                        Button("Restart backend") { model.restartBackend() }
                    }
                    HStack {
                        SettingLabel(
                            title: SettingsCopy.settings("ui.settings.forceKill"),
                            description: SettingsCopy.settings("ui.settingsDesc.forceKill")
                        )
                        Spacer()
                        Button(SettingsCopy.settings("ui.settings.forceKill")) { model.forceKill() }
                    }
                default:
                    Toggle(isOn: Binding(
                        get: { model.showHidden },
                        set: { model.setShowHidden($0) }
                    )) {
                        SettingLabel(
                            title: "Show hidden programs",
                            description: SettingsCopy.hiddenProgramsDescription(count: model.hidden.count)
                        )
                    }
                    HStack {
                        SettingLabel(
                            title: SettingsCopy.settings("ui.settings.dataFolder"),
                            description: SettingsCopy.settings("ui.settingsDesc.dataFolder")
                        )
                        Spacer()
                        Button(SettingsCopy.settings("ui.settings.openData")) {
                            if let home = model.configHost?.home { HostActions.openFolder(home) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(pane)
            .onAppear { model.loadSettingsCaches() }
        }
    }

    private func settingsIcon(_ pane: String) -> String {
        switch pane {
        case "Storage": return "internaldrive"
        case "Advanced": return "wrench.and.screwdriver"
        default: return "gearshape"
        }
    }

    private var cacheRows: [(lane: String, name: String, description: String)] {
        let rows = [
            ("dxmt", "Mullion (DXMT)", "Mullion's shader databases per game, and Metal's pipeline cache that every Mullion game shares (cleared only after you confirm)"),
            ("vkd3d", "VKD3D-Proton", "VKD3D-Proton's pipeline cache and DXVK state caches for games on the VKD3D-Proton lane"),
            ("dxvk", "DXVK", "DXVK's state caches for games on the DXVK lane"),
            ("d3dmetal", "D3DMetal", "Metal's shader cache for games on Apple's D3DMetal lane"),
        ]
        let present = Set(model.cacheLanes.keys)
        return rows.filter { present.isEmpty || present.contains($0.0) }.map { ($0.0, $0.1, $0.2) }
    }

    private func categoryDescription(_ pane: String) -> String {
        switch pane {
        case "Storage": return SettingsCopy.settings("settings.category_storage_desc")
        case "Advanced": return SettingsCopy.settings("settings.category_advanced_desc")
        default: return SettingsCopy.settings("settings.category_general_desc")
        }
    }
}
