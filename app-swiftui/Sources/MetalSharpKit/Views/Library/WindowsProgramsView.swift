import SwiftUI

struct WindowsProgramsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            if model.visibleApps.isEmpty {
                VStack(spacing: 12) {
                    Text("No Windows programs yet").font(.title2)
                    Text("Add a .exe or .msi to this library.")
                        .foregroundStyle(.secondary)
                    Button("Add Windows Program") { model.addProgram() }
                }
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 140, maximum: 140), spacing: 16)],
                        alignment: .leading,
                        spacing: 16
                    ) {
                        ForEach(model.visibleApps) { app in
                            ProgramCard(app: app)
                                .onTapGesture { model.selectedId = app.id }
                        }
                    }
                    .padding()
                }
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
            }

            if let app = model.selected {
                Divider()
                ProgramDetailView(app: app)
                    .frame(width: 220)
            }
        }
        .navigationTitle("Windows Programs")
    }
}
