import SwiftUI

struct ProgramDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    var app: SharpApp

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CoverImage(app: app)
                .aspectRatio(2 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(app.name).font(.title2)
            Picker("Lane", selection: Binding(
                get: { Variant.shared.engineLane(app.engine) },
                set: { model.setEngine(app, engine: $0) }
            )) {
                ForEach(Variant.shared.appEngineOptions(), id: \.0) { option in
                    Text(option.1).tag(option.0)
                }
            }
            if model.running[app.id] != nil {
                Button("Stop") { model.stop(app) }
            } else {
                Button("Play") { model.play(app) }
                    .keyboardShortcut(.defaultAction)
            }
            Button("Settings") {
                model.openSettings(for: app)
                openWindow(id: "program-settings")
            }
            Spacer()
        }
        .padding()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
