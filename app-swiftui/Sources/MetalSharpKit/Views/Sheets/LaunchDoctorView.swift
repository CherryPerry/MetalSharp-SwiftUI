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
            if let report = model.doctorReport, let app = model.doctorApp {
                let checks = report.checks
                if checks.isEmpty {
                    Text(report.summary.isEmpty ? "No issues reported." : report.summary)
                }
                ForEach(Array(checks.enumerated()), id: \.offset) { _, check in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(check.title.isEmpty ? check.id : check.title)
                            .font(.headline)
                        Text(check.detail).foregroundStyle(.secondary)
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
