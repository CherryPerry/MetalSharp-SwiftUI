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
            Picker("Lane", selection: Binding<Lane?>(
                get: { model.variant.lane(for: app.engine) },
                set: { if let lane = $0 { model.setLane(app, to: lane) } }
            )) {
                ForEach(model.variant.lanes) { lane in
                    Text(lane.title).tag(Optional(lane))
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
