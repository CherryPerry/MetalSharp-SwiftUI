import SwiftUI

struct LogsView: View {
    @Environment(AppModel.self) private var model
    @State private var logsTab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Logs", selection: $logsTab) {
                Text("Live").tag(0)
                Text("Crash Reports").tag(1)
                Text("Log Files").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            switch logsTab {
            case 1:
                List(model.crashes) { crash in
                    VStack(alignment: .leading) {
                        Text(crash.name)
                        Text("\(crash.timestamp)  \(crash.pipeline)  \(crash.source)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            case 2:
                List(model.logFiles) { file in
                    DisclosureGroup(file.name) {
                        Text(file.lines.joined(separator: "\n"))
                            .font(.system(.caption, design: .monospaced))
                    }
                }
            default:
                ScrollView {
                    Text(model.liveLines.joined(separator: "\n"))
                        .font(.system(.body, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            }

            HStack {
                Button("Open Logs Folder") {
                    if let home = model.home {
                        HostActions.openFolder(home.appending(path: "logs"))
                    }
                }
                Button("Copy") {
                    HostActions.copy(model.liveLines.joined(separator: "\n"))
                }
            }
            .padding()
        }
        .navigationTitle("Logs")
        .task {
            while !Task.isCancelled {
                await model.loadLogs()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
