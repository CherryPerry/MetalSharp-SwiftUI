import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.phase {
            case .starting:
                ProgressView("Starting MetalSharp…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .driveMissing(let drive):
                ContentUnavailableView {
                    Label("Connect \(drive)", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("MetalSharp data is on that drive.")
                } actions: {
                    Button("Try Again") { model.restartBackend() }
                        .keyboardShortcut(.defaultAction)
                }
            case .setupRequired:
                ContentUnavailableView {
                    Label("Finish setup in MetalSharp", systemImage: "wrench.and.screwdriver")
                } description: {
                    Text("This launcher uses the Wine runtime and library the main app installs.")
                } actions: {
                    Button("Open MetalSharp") { HostActions.openMainApp() }
                    Button("Try Again") { model.restartBackend() }
                }
            case .backendError(let error):
                ContentUnavailableView {
                    Label("MetalSharp backend unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") { model.restartBackend() }
                        .keyboardShortcut(.defaultAction)
                }
            case .ready:
                LibrarySplitView()
            }
        }
        .overlay(alignment: .bottom) {
            if let banner = model.banner {
                Banner(banner: banner) {
                    if model.banner?.id == banner.id { model.banner = nil }
                }
            }
        }
    }
}

struct Banner: View {
    var id: UUID
    var text: String
    var error: Bool
    var dismiss: () -> Void

    init(banner: BannerMessage, dismiss: @escaping () -> Void) {
        id = banner.id
        text = banner.text
        error = banner.isError
        self.dismiss = dismiss
    }

    init(notice: SettingsNotice, dismiss: @escaping () -> Void) {
        id = notice.id
        text = notice.text
        error = notice.isError
        self.dismiss = dismiss
    }

    var body: some View {
        HStack {
            Text(text)
            Spacer()
            Button("Dismiss", action: dismiss)
        }
        .padding(10)
        .background(error ? Color.red.opacity(0.15) : Color.accentColor.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding()
        .task(id: id) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { dismiss() }
        }
    }
}
