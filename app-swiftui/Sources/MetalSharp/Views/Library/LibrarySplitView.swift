import SwiftUI

struct LibrarySplitView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(LibraryPage.enabled, selection: $model.page) { page in
                Label(page.label, systemImage: page.systemImage)
                    .tag(page)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
            .navigationTitle("MetalSharp")
        } detail: {
            switch model.page {
            case .processManager:
                ProcessManagerView()
            case .logs:
                LogsView()
            default:
                WindowsProgramsView()
            }
        }
        .toolbar {
            ToolbarItemGroup {
                if let name = model.addingName {
                    ProgressView().controlSize(.small)
                    Text("Adding \(name)…")
                } else if model.page == .windowsPrograms {
                    Button("Add Windows Program", systemImage: "plus") { model.addProgram() }
                        .help("Add Windows Program")
                }
                Button {
                    openWindow(id: "app-settings")
                } label: {
                    Image(systemName: "gearshape")
                }
            }
        }
    }
}
