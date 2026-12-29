import Foundation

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

    static func sample(resources: URL, home: URL) -> [String: Any] {
        for candidate in candidates(resources: resources, home: home) {
            if FileManager.default.isExecutableFile(atPath: candidate.path), let result = runHelper(candidate) {
                var copy = result
                copy["helper_path"] = candidate.path
                return copy
            }
        }
        return fallback()
    }

    private static func runHelper(_ path: URL) -> [String: Any]? {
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
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func fallback() -> [String: Any] {
        let total = ProcessInfo.processInfo.physicalMemory
        return [
            "ok": true,
            "source": "metalsharp-process-helper-js-fallback",
            "fps": NSNull(),
            "cpu_percent": 0,
            "ram_used_bytes": 0,
            "ram_total_bytes": total,
            "gpu_percent": NSNull(),
            "processes": [],
        ]
    }
}

enum UIState {
    static func path(home: URL) -> URL {
        home.appendingPathComponent("swiftui-ui-state.json")
    }

    static func load(home: URL) -> (hidden: Set<String>, showHidden: Bool) {
        guard let data = try? Data(contentsOf: path(home: home)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return ([], false) }
        let hidden = Set((json["hidden"] as? [String]) ?? [])
        let showHidden = json["showHidden"] as? Bool ?? false
        return (hidden, showHidden)
    }

    static func save(home: URL, hidden: Set<String>, showHidden: Bool) {
        let payload: [String: Any] = [
            "hidden": Array(hidden).sorted(),
            "showHidden": showHidden,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]) else { return }
        try? data.write(to: path(home: home))
    }
}

enum Formatters {
    static func bytes(_ value: Double) -> String {
        let gb = value / (1024 * 1024 * 1024)
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        let mb = value / (1024 * 1024)
        return String(format: "%.0f MB", mb)
    }

    static func bytes(_ value: Int) -> String { bytes(Double(value)) }
}
