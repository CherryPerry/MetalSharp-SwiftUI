import SwiftUI

struct ProcessManagerView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                metric("FPS", model.processSample?.fps.map { String(Int($0.rounded())) })
                metric("GPU", model.processSample?.gpuMemUsedBytes.map(Formatters.bytes))
                metric("RAM", model.processSample.map { Formatters.bytes($0.ramUsedBytes) })
            }
            List((model.processSample?.processes ?? []).prefix(10)) { row in
                HStack {
                    Text(row.shortName)
                    Spacer()
                    Text(String(format: "%.0f%%", row.cpuPercent))
                        .foregroundStyle(.secondary)
                }
            }
            Button("Force Quit Programs") { model.forceQuitGames() }
        }
        .padding()
        .onAppear {
            model.sampleProcesses()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                model.sampleProcesses()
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
