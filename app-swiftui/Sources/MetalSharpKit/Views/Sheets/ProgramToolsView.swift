import SwiftUI

struct ProgramToolsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let app = model.selected {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(app.name).font(.title2)
                    Spacer()
                    Button("Close") { dismissWindow(id: "program-tools") }
                }
                HStack(alignment: .top, spacing: 16) {
                    CoverImage(app: app)
                        .frame(width: 96, height: 128)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading) {
                        TextField("Name", text: $model.renameText)
                        Button("Rename") { model.renameSelected() }
                    }
                }
                Picker("Graphics backend", selection: Binding(
                    get: { Variant.shared.engineLane(app.engine) },
                    set: { model.setEngine(app, engine: $0) }
                )) {
                    ForEach(Variant.shared.appEngineOptions(), id: \.0) { option in
                        Text(option.1).tag(option.0)
                    }
                }
                LabeledContent("Bottle", value: model.bottle(for: app)?.badge ?? "Not installed")
                Slider(value: $model.coverX, in: 0...100, step: 1) { Text("Cover X") }
                    .onChange(of: model.coverX) { _, _ in model.saveCoverPosition() }
                Slider(value: $model.coverY, in: 0...100, step: 1) { Text("Cover Y") }
                    .onChange(of: model.coverY) { _, _ in model.saveCoverPosition() }
                Button("Launch Doctor") {
                    model.openDoctor(app)
                    openWindow(id: "launch-doctor")
                }
                Button("Logs and crash reports") {
                    model.loadDiagnostics(app)
                    openWindow(id: "program-diagnostics")
                }
                Button("Open Bottle Folder") { model.openBottleFolder() }
                Button("Choose EXE…") { model.chooseEXE() }
                Button("Set Cover…") { model.setCover() }
                if app.engine == "d3dmetal", let bottle = model.bottle(for: app), bottle.steamAppId != 0 {
                    Button("Seed prefix") { model.runD3DMetalAction("seed_prefix", bottle: bottle, app: app) }
                    Button("Repair GPTK payload") { model.runD3DMetalAction("repair_gptk_payload", bottle: bottle, app: app) }
                }
                Spacer()
                Button("Remove from Library…", role: .destructive) { model.confirmRemove = true }
            }
            .padding(24)
            .frame(width: 460, height: 620)
            .onAppear {
                model.renameText = app.name
                model.coverX = app.coverPositionX
                model.coverY = app.coverPositionY
            }
            .onChange(of: model.selectedId) { _, id in
                if id == nil { dismissWindow(id: "program-tools") }
            }
            .alert("Remove from Library?", isPresented: $model.confirmRemove) {
                Button("Remove", role: .destructive) { model.uninstallSelected() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The program leaves this library. Its files and bottle stay on disk.")
            }
        }
    }
}
