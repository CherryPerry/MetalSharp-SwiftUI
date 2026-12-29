import SwiftUI

struct LibrarySplitView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            List(LibraryPage.enabled, selection: $model.page) { page in
                Label(page == .windowsPrograms ? "Programs" : page.label, systemImage: page.systemImage)
                    .tag(page)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
            .navigationTitle("MetalSharp")
        } detail: {
            switch model.page {
            case .logs:
                LogsView()
            default:
                WindowsProgramsView()
            }
        }
        .toolbar {
            ToolbarItemGroup {
                if model.page == .windowsPrograms {
                    Button("Add…") { model.addProgram() }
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
