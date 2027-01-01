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
                .frame(minWidth: 360)
            } else if displayedApps.isEmpty {
                ContentUnavailableView.search(text: searchText)
                    .frame(minWidth: 360)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 140, maximum: 180), spacing: 16)],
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
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Windows Programs")
        .searchable(text: $searchText, prompt: "Search programs")
        .inspector(isPresented: Binding(
            get: { model.selected != nil },
            set: { if !$0 { model.selectedId = nil } }
        )) {
            if let app = model.selected {
                ProgramDetailView(app: app)
                    .inspectorColumnWidth(min: 200, ideal: 220, max: 280)
            }
        }
        .task {
            while !Task.isCancelled {
                await model.refreshRunning()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
