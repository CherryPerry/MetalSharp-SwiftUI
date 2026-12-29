import SwiftUI

struct LaunchDoctorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Launch Doctor").font(.title2)
                Spacer()
                Button("Close") { dismissWindow(id: "launch-doctor") }
            }
            if let report = model.doctorReport, let app = model.selected {
                let checks = (report["checks"] as? [[String: Any]]) ?? []
                if checks.isEmpty {
                    Text(JSON.string(report, "summary").isEmpty ? "No issues reported." : JSON.string(report, "summary"))
                }
                ForEach(Array(checks.enumerated()), id: \.offset) { _, check in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(JSON.string(check, "title").isEmpty ? JSON.string(check, "id") : JSON.string(check, "title"))
                            .font(.headline)
                        Text(JSON.string(check, "detail")).foregroundStyle(.secondary)
                        Button(model.doctorActionLabel(check, app: app)) {
                            model.doctorAction(check, app: app)
                            dismissWindow(id: "launch-doctor")
                            dismissWindow(id: "program-tools")
                        }
                    }
                    Divider()
                }
            } else {
                ProgressView("Checking…")
            }
            Spacer()
        }
        .padding(24)
        .frame(width: 480, height: 420)
    }
}
