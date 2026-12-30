import AppKit
import SwiftUI

@MainActor
public enum MetalSharpLauncher {
    public static func main() {
        MetalSharpApp.main()
    }
}

struct MetalSharpApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private var model: AppModel { delegate.model }

    var body: some Scene {
        Window("MetalSharp", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 720, minHeight: 640)
                .background(MainWindowCloseWatcher())
        }
        .defaultSize(width: 1100, height: 720)
        .commands {
            MetalSharpCommands(model: model)
        }

        Window("Settings", id: "app-settings") {
            SettingsView()
                .environmentObject(model)
                .frame(minWidth: 720, minHeight: 480)
        }
        .defaultSize(width: 780, height: 560)

        Window("Program Settings", id: "program-settings") {
            ProgramSettingsView()
                .environmentObject(model)
                .frame(minWidth: 720, minHeight: 480)
        }
        .defaultSize(width: 780, height: 560)

        Window("Process Manager", id: "process-manager") {
            ProcessManagerView()
                .environmentObject(model)
                .frame(minWidth: 720, minHeight: 540)
        }

        Window("Tools", id: "program-tools") {
            ProgramToolsView()
                .environmentObject(model)
        }
        .defaultSize(width: 460, height: 620)

        Window("Launch Doctor", id: "launch-doctor") {
            LaunchDoctorView()
                .environmentObject(model)
        }
        .defaultSize(width: 480, height: 420)

        Window("Logs and crash reports", id: "program-diagnostics") {
            DiagnosticsView()
                .environmentObject(model)
        }
        .defaultSize(width: 640, height: 420)
    }
}

struct MetalSharpCommands: Commands {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About MetalSharp") {
                NSApplication.shared.orderFrontStandardAboutPanel(options: [
                    .applicationName: "MetalSharp",
                ])
            }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                openWindow(id: "app-settings")
            }
            .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(after: .appSettings) {
            Button("Process Manager") {
                openWindow(id: "process-manager")
                model.sampleProcesses()
            }
            .keyboardShortcut("p", modifiers: .command)
            Button("Force Quit Programs") {
                model.forceQuitGames()
            }
            .keyboardShortcut("q", modifiers: [.command, .option])
        }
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
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
                DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
            }
        }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ nsView: Watcher, context: Context) {}
}
