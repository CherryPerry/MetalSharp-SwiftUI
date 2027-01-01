import SwiftUI
import UniformTypeIdentifiers

struct ProgramToolsView: View {
    @Environment(AppModel.self) private var model
    @Bindable var settings: ProgramSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @State private var confirmRemove = false
    @State private var activeImport: FileImport?

    private enum FileImport {
        case executable, cover

        var contentTypes: [UTType] {
            let extensions: [String]
            switch self {
            case .executable: extensions = ["exe"]
            case .cover: extensions = ["jpg", "jpeg", "png", "webp"]
            }
            let types = extensions.compactMap { UTType(filenameExtension: $0) }
            return types.isEmpty ? [.item] : types
        }
    }

    var body: some View {
        let app = settings.app
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(app.name).font(.title2)
                Spacer()
                Button("Close") { dismiss() }
            }
            HStack(alignment: .top, spacing: 16) {
                CoverImage(app: preview(app))
                    .frame(width: 96, height: 128)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading) {
                    TextField("Name", text: $settings.drafts.name)
                        .onSubmit { settings.saveName() }
                    Button("Rename") { settings.saveName() }
                }
            }
            LanePicker("Graphics backend", settings: settings)
            LabeledContent("Bottle", value: model.bottle(for: app)?.badge ?? "Not installed")
            coverSlider("Cover X", $settings.drafts.coverX)
            coverSlider("Cover Y", $settings.drafts.coverY)
            Button("Logs and crash reports") {
                model.loadDiagnostics(app)
                openWindow(id: SceneID.programDiagnostics)
            }
            Button("Open Bottle Folder") { model.openBottleFolder(app) }
            Button("Choose EXE…") { activeImport = .executable }
            Button("Set Cover…") { activeImport = .cover }
            if app.engine == "d3dmetal", let bottle = model.bottle(for: app), bottle.steamAppId != 0 {
                ForEach([D3DMetalAction.seedPrefix, .repairPayload], id: \.self) { action in
                    Button(action.title) { Task { await settings.runD3DMetal(action, bottle: bottle) } }
                        .disabled(settings.busy)
                }
            }
            Spacer()
            Button("Remove from Library…", role: .destructive) { confirmRemove = true }
        }
        .padding(24)
        .frame(minWidth: 420, idealWidth: 460)
        .modifier(NoticeOverlay(settings: settings))
        .confirmRemoval(of: settings, isPresented: $confirmRemove)
        .fileImporter(
            isPresented: Binding(get: { activeImport != nil }, set: { if !$0 { activeImport = nil } }),
            allowedContentTypes: activeImport?.contentTypes ?? [.item]
        ) { result in
            let kind = activeImport
            activeImport = nil
            guard case .success(let url) = result, let kind else { return }
            Task {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                switch kind {
                case .executable:
                    await settings.setExecutable(url)
                case .cover:
                    await settings.setCover(url)
                }
            }
        }
        .onAppear {
            if model.settings == nil { dismiss() }
        }
        .onChange(of: model.settings == nil) { _, closed in
            if closed { dismiss() }
        }
    }

    private func preview(_ app: SharpApp) -> SharpApp {
        var shown = app
        shown.coverPositionX = settings.drafts.coverX
        shown.coverPositionY = settings.drafts.coverY
        return shown
    }

    private func coverSlider(_ title: String, _ value: Binding<Double>) -> some View {
        Slider(value: value, in: 0...100, step: 1) {
            Text(title)
        } onEditingChanged: { editing in
            if !editing { settings.saveCoverPosition() }
        }
    }
}
