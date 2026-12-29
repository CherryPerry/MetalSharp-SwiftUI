import AppKit
import SwiftUI

public enum MetalSharpLauncher {
    public static func main() {
        MetalSharpApp.main()
    }
}

struct MetalSharpApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("MetalSharp") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 720, minHeight: 640)
                .onAppear { model.boot() }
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

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
