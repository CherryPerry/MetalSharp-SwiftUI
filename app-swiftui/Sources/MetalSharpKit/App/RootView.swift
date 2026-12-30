import AppKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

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
