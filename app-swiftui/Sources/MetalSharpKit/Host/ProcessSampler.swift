import Foundation

/// One reading from the process manager helper.
struct ProcessSample: Decodable, Equatable {
    struct Row: Decodable, Equatable, Identifiable {
        var pid: Int
        var name: String
        var cpuPercent: Double

        var id: Int { pid }
        var shortName: String { name.split(separator: "/").last.map(String.init) ?? name }
    }

    var fps: Double?
    var gpuMemUsedBytes: Int?
    var ramUsedBytes: Int
    var processes: [Row]

    static func decode(_ data: Data) throws -> ProcessSample {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(ProcessSample.self, from: data)
    }
}

enum ProcessSampler {
    static let helperName = "metalsharp-process-manager-helper"

    static func candidates(resources: URL, home: URL) -> [URL] {
        var list: [URL] = []
        list.append(resources.appendingPathComponent("scripts/tools/native/\(helperName)"))
        if let exe = Bundle.main.executableURL {
            list.append(exe.deletingLastPathComponent().appendingPathComponent("../Resources/scripts/tools/native/\(helperName)").standardizedFileURL)
        }
        list.append(home.appendingPathComponent("scripts/tools/native/\(helperName)"))
        list.append(HostConfig.repoRoot().appendingPathComponent("app/native/\(helperName)"))
        return list
    }

    static func sample(resources: URL, home: URL) -> ProcessSample? {
        for candidate in candidates(resources: resources, home: home) {
            if FileManager.default.isExecutableFile(atPath: candidate.path), let result = runHelper(candidate) {
                return result
            }
        }
        return nil
    }

    private static func runHelper(_ path: URL) -> ProcessSample? {
        let process = Process()
        process.executableURL = path
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let deadline = Date().addingTimeInterval(2.5)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            process.terminate()
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        return try? ProcessSample.decode(pipe.fileHandleForReading.readDataToEndOfFile())
    }
}

struct UIState: Codable, Equatable {
    var hidden: Set<String> = []
    var showHidden = false

    static func path(home: URL) -> URL {
        home.appendingPathComponent("swiftui-ui-state.json")
    }

    static func load(home: URL) -> UIState {
        guard let data = try? Data(contentsOf: path(home: home)),
              let state = try? JSONDecoder().decode(UIState.self, from: data)
        else { return UIState() }
        return state
    }

    func save(home: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: Self.path(home: home), options: .atomic)
    }
}

enum Formatters {
    static func bytes(_ value: Int) -> String {
        let value = Double(value)
        let gb = value / (1024 * 1024 * 1024)
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        let mb = value / (1024 * 1024)
        return String(format: "%.0f MB", mb)
    }
}
