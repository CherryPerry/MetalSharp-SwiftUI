import SwiftUI

struct ProgramToolsView: View {
    var body: some View {
        ProgramSettingsHost(window: "program-tools") { ProgramTools(settings: $0) }
            .frame(width: 460, height: 620)
    }
}

private struct ProgramTools: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var settings: ProgramSettings
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @State private var confirmRemove = false

    var body: some View {
        let app = settings.app
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(app.name).font(.title2)
                Spacer()
                Button("Close") { dismissWindow(id: "program-tools") }
            }
            HStack(alignment: .top, spacing: 16) {
                CoverImage(app: preview(app))
                    .frame(width: 96, height: 128)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading) {
                    TextField("Name", text: $settings.drafts.name)
                    Button("Rename") { settings.saveName() }
                }
            }
            Picker("Graphics backend", selection: settings.laneBinding) {
                ForEach(settings.lanes, id: \.0) { option in
                    Text(option.1).tag(option.0)
                }
            }
            LabeledContent("Bottle", value: model.bottle(for: app)?.badge ?? "Not installed")
            coverSlider("Cover X", $settings.drafts.coverX)
            coverSlider("Cover Y", $settings.drafts.coverY)
            Button("Launch Doctor") {
                model.openDoctor(app)
                openWindow(id: "launch-doctor")
            }
            Button("Logs and crash reports") {
                model.loadDiagnostics(app)
                openWindow(id: "program-diagnostics")
            }
            Button("Open Bottle Folder") { model.openBottleFolder(app) }
            Button("Choose EXE…") {
                guard let url = HostActions.pickFile(title: "Windows program", extensions: ["exe"]) else { return }
                Task { await settings.setExecutable(url) }
            }
            Button("Set Cover…") {
                guard let url = HostActions.pickFile(title: "Image", extensions: ["jpg", "jpeg", "png", "webp"]) else { return }
                Task { await settings.setCover(url) }
            }
            if app.engine == "d3dmetal", let bottle = model.bottle(for: app), bottle.steamAppId != 0 {
                ForEach([D3DMetalAction.seedPrefix, .repairPayload], id: \.self) { action in
                    Button(action.title) { Task { await settings.runD3DMetal(action, bottle: bottle) } }
                        .disabled(settings.busy)
                }
            }
            Spacer()
            Button("Remove from Library…", role: .destructive) { confirmRemove = true }
        }
        .padding(24)
        .confirmRemoval(of: settings, isPresented: $confirmRemove)
    }

    private func preview(_ app: SharpApp) -> SharpApp {
        var shown = app
        shown.coverPositionX = settings.drafts.coverX
        shown.coverPositionY = settings.drafts.coverY
        return shown
    }

    private func coverSlider(_ title: String, _ value: Binding<Double>) -> some View {
        Slider(value: value, in: 0...100, step: 1) {
            Text(title)
        } onEditingChanged: { editing in
            if !editing { settings.saveCoverPosition() }
        }
    }
}
