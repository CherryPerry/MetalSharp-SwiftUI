import SwiftUI

struct ProcessManagerView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                metric("FPS", fpsLabel)
                metric("GPU", gpuLabel)
                metric("RAM", ramLabel)
            }
            List(processes, id: \.pid) { row in
                HStack {
                    Text(row.name)
                    Spacer()
                    Text(String(format: "%.0f%%", row.cpu))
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

    private var fpsLabel: String {
        if let fps = JSON.double(model.processSample, "fps") { return String(Int(fps.rounded())) }
        return "—"
    }

    private var gpuLabel: String {
        if let bytes = JSON.double(model.processSample, "gpu_mem_used_bytes"), bytes > 0 {
            return Formatters.bytes(bytes)
        }
        return "—"
    }

    private var ramLabel: String {
        Formatters.bytes(JSON.double(model.processSample, "ram_used_bytes") ?? 0)
    }

    private var processes: [(pid: Int, name: String, cpu: Double)] {
        JSON.array(model.processSample, "processes").prefix(10).map { row in
            let name = JSON.string(row, "name")
            return (
                JSON.int(row, "pid"),
                name.split(separator: "/").last.map(String.init) ?? name,
                JSON.double(row, "cpu_percent") ?? 0
            )
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
