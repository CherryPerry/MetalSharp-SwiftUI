import AppKit
import Foundation
import UniformTypeIdentifiers

enum HostActions {
    static func openFolder(_ path: URL) {
        try? FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        NSWorkspace.shared.open(path)
    }

    static func reveal(_ path: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([path])
    }

    static func openMainApp() {
        let app = URL(fileURLWithPath: "/Applications/MetalSharp.app")
        guard FileManager.default.fileExists(atPath: app.path) else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @MainActor
    static func pickFile(title: String, extensions: [String]) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsOtherFileTypes = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}
