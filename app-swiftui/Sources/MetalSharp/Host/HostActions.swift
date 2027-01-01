import AppKit
import Foundation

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
}
