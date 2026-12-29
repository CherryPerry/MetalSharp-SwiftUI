import AppKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            switch model.phase {
            case .starting:
                GateScaffold {
                    ProgressView("Starting MetalSharp…")
                }
            case .driveMissing(let drive):
                GateScaffold {
                    Text("Connect \(drive)").font(.title2)
                    Text("MetalSharp data is on that drive.")
                        .foregroundStyle(.secondary)
                    Button("Try Again") { model.retry() }
                        .keyboardShortcut(.defaultAction)
                }
            case .setupRequired:
                GateScaffold {
                    Text("Finish setup in MetalSharp").font(.title2)
                    Text("This launcher uses the Wine runtime and library the main app installs.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    HStack {
                        Button("Open MetalSharp") { HostActions.openMainApp() }
                        Button("Try Again") { model.retry() }
                    }
                }
            case .backendError(let error):
                GateScaffold {
                    Text("MetalSharp backend unavailable").font(.title2)
                    Text(error).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Retry") { model.retry() }
                        .keyboardShortcut(.defaultAction)
                }
            case .ready:
                LibrarySplitView()
            }
        }
        .onDisappear { model.quit() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.quit()
        }
        .onReceive(NotificationCenter.default.publisher(for: .metalSharpOpenLaunchDoctor)) { _ in
            openWindow(id: "launch-doctor")
        }
        .overlay(alignment: .bottom) {
            if let banner = model.banner {
                Banner(text: banner, error: false) { model.banner = nil }
            } else if let error = model.errorBanner {
                Banner(text: error, error: true) { model.errorBanner = nil }
            }
        }
        .sheet(isPresented: $model.adding) {
            AddProgramSheet()
        }
    }
}

struct GateScaffold<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 16) {
            Text("MetalSharp").font(.largeTitle)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

struct Banner: View {
    var text: String
    var error: Bool
    var dismiss: () -> Void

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
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { dismiss() }
        }
    }
}
