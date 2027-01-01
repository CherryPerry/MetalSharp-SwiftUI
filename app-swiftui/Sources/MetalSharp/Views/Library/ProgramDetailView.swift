import SwiftUI

struct ProgramDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    var app: SharpApp

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CoverImage(app: app)
                .aspectRatio(2 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(app.name).font(.title2)
            LanePicker("Lane", variant: model.variant, engine: app.engine) { model.setLane(app, to: $0) }
            if model.running[app.id] != nil {
                Button("Stop") { model.stop(app) }
            } else {
                Button("Play") { model.play(app) }
                    .keyboardShortcut(.defaultAction)
            }
            if let playtime = app.playtimeLabel {
                Text(playtime)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Settings") {
                model.openSettings(for: app)
                openWindow(id: SceneID.programSettings)
            }
            Spacer()
        }
        .padding()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
