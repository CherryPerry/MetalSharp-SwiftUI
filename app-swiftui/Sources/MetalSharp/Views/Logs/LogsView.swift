import SwiftUI

struct LogsView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: LogsTab = .live

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Logs", selection: $tab) {
                ForEach(LogsTab.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            switch tab {
            case .crashes:
                List(model.crashes) { crash in
                    VStack(alignment: .leading) {
                        Text(crash.name)
                        Text("\(crash.timestamp)  \(crash.pipeline)  \(crash.source)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .textSelection(.enabled)
            case .files:
                List(model.logFiles) { file in
                    DisclosureGroup(file.name) {
                        Text(file.lines.joined(separator: "\n"))
                            .font(.system(.caption, design: .monospaced))
                    }
                }
                .textSelection(.enabled)
            case .live:
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.liveLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(.body, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding()
                }
                .textSelection(.enabled)
            }

            HStack {
                Button("Open Logs Folder") {
                    if let home = model.home {
                        HostActions.openFolder(home.appending(path: "logs"))
                    }
                }
                Button("Copy") {
                    HostActions.copy(copyText)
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

    private var copyText: String {
        switch tab {
        case .live:
            return model.liveLines.joined(separator: "\n")
        case .crashes:
            return model.crashes.map { crash in
                "\(crash.name)\n\(crash.timestamp)  \(crash.pipeline)  \(crash.source)"
            }.joined(separator: "\n\n")
        case .files:
            return model.logFiles.map { file in
                "\(file.name)\n\(file.lines.joined(separator: "\n"))"
            }.joined(separator: "\n\n")
        }
    }
}

private enum LogsTab: String, CaseIterable, Identifiable {
    case live = "Live"
    case crashes = "Crash Reports"
    case files = "Log Files"
    var id: String { rawValue }
}
