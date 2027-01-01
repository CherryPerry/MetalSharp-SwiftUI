import SwiftUI
import UniformTypeIdentifiers

struct LibrarySplitView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var pickingInstaller = false

    private var installerTypes: [UTType] {
        let types = ["exe", "msi"].compactMap { UTType(filenameExtension: $0) }
        return types.isEmpty ? [.item] : types
    }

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
                WindowsProgramsView(addProgram: { pickingInstaller = true })
            }
        }
        .toolbar {
            ToolbarItemGroup {
                if let name = model.addingName {
                    ProgressView().controlSize(.small)
                    Text("Adding \(name)…")
                } else if model.page == .windowsPrograms {
                    Button("Add Windows Program", systemImage: "plus") { pickingInstaller = true }
                        .help("Add Windows Program")
                }
                Button {
                    openWindow(id: SceneID.appSettings)
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Settings")
            }
        }
        .fileImporter(isPresented: $pickingInstaller, allowedContentTypes: installerTypes) { result in
            guard case .success(let url) = result else { return }
            Task {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                await model.install(url)
            }
        }
    }
}
