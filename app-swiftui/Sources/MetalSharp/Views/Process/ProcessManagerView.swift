import SwiftUI

struct ProcessManagerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                metric("FPS", model.processSample?.fps.map { $0.formatted(.number.precision(.fractionLength(0))) })
                metric("GPU", model.processSample?.gpuMemUsedBytes.map { $0.formatted(.byteCount(style: .memory)) })
                metric("RAM", model.processSample.map { $0.ramUsedBytes.formatted(.byteCount(style: .memory)) })
            }
            List((model.processSample?.processes ?? []).prefix(10)) { row in
                HStack {
                    Text(row.shortName)
                    Spacer()
                    Text(row.cpuPercent / 100, format: .percent.precision(.fractionLength(0)))
                        .foregroundStyle(.secondary)
                }
            }
            Button("Force Quit Programs") { model.forceQuitGames() }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Process Manager")
        .task {
            while !Task.isCancelled {
                await model.sampleProcesses()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    private func metric(_ title: String, _ value: String?) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value ?? "—").font(.title2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
