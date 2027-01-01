import SwiftUI

struct ProgramCard: View {
    @Environment(AppModel.self) private var model
    var app: SharpApp

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CoverImage(app: app)
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(app.name).lineLimit(2)
            HStack {
                if app.installerLike {
                    Text("Installer").font(.caption).foregroundStyle(.secondary)
                }
                if model.running[app.id] != nil {
                    Text("Running").font(.caption).foregroundStyle(.green)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(8)
        .background(model.selectedId == app.id ? Color.accentColor.opacity(0.12) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}
