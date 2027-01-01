import AppKit
import SwiftUI

enum SceneID {
    static let main = "main"
    static let appSettings = "app-settings"
    static let programSettings = "program-settings"
    static let programDiagnostics = "program-diagnostics"
}

@main
struct MetalSharpApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private var model: AppModel { delegate.model }

    var body: some Scene {
        Window("MetalSharp", id: SceneID.main) {
            RootView()
                .environment(model)
                .frame(minWidth: 720, minHeight: 640)
                .background(MainWindowCloseWatcher())
        }
        .defaultSize(width: 1100, height: 720)

        Window("Settings", id: SceneID.appSettings) {
            SettingsView()
                .environment(model)
                .frame(minWidth: 720, minHeight: 480)
        }
        .defaultSize(width: 780, height: 560)

        Window("Program Settings", id: SceneID.programSettings) {
            ProgramSettingsView()
                .environment(model)
                .frame(minWidth: 720, minHeight: 480)
        }
        .defaultSize(width: 780, height: 560)

        Window("Logs and crash reports", id: SceneID.programDiagnostics) {
            DiagnosticsView()
                .environment(model)
        }
        .defaultSize(width: 640, height: 420)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.quit()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Quits the app when its main window closes, even with other windows open.
private struct MainWindowCloseWatcher: NSViewRepresentable {
    final class Watcher: NSView {
        nonisolated(unsafe) private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
                DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ nsView: Watcher, context: Context) {}
}
