import SwiftUI

struct WindowsProgramsView: View {
    @Environment(AppModel.self) private var model
    var addProgram: () -> Void
    @State private var searchText = ""

    private var displayedApps: [SharpApp] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.visibleApps }
        return model.visibleApps.filter { $0.name.localizedStandardContains(query) }
    }

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if model.visibleApps.isEmpty {
                    ContentUnavailableView {
                        Label("No Windows programs yet", systemImage: "macwindow")
                    } description: {
                        Text("Add a .exe or .msi to this library.")
                    } actions: {
                        Button("Add Windows Program", action: addProgram)
                            .disabled(model.addingName != nil)
                    }
                } else if displayedApps.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 140, maximum: 140), spacing: 16)],
                            alignment: .leading,
                            spacing: 16
                        ) {
                            ForEach(displayedApps) { app in
                                Button {
                                    model.selectedId = app.id
                                } label: {
                                    ProgramCard(app: app)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(model.selectedId == app.id ? .isSelected : [])
                            }
                        }
                        .padding()
                    }
                }
            }
            .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)

            if let app = model.selected {
                Divider()
                ProgramDetailView(app: app)
                    .frame(width: 220)
            }
        }
        .navigationTitle("Windows Programs")
        .searchable(text: $searchText, prompt: "Search programs")
        .task {
            while !Task.isCancelled {
                await model.refreshRunning()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
