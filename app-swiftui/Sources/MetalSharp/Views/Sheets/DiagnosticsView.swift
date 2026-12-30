import SwiftUI

struct DiagnosticsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Logs and crash reports").font(.title2)
                Spacer()
                Button("Close") { dismissWindow(id: "program-diagnostics") }
            }
            ScrollView {
                Text(model.diagnosticLines.joined(separator: "\n"))
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(24)
        .frame(width: 640, height: 420)
    }
}
