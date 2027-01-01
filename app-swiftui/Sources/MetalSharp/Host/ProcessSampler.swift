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

    static func candidates(resources: URL) -> [URL] {
        [
            resources.appending(path: "scripts/tools/native/\(helperName)"),
            HostConfig.repoRoot.appending(path: "app/native/\(helperName)"),
        ]
    }

    static func sample(resources: URL) -> ProcessSample? {
        for candidate in candidates(resources: resources) {
            if FileManager.default.isExecutableFile(atPath: candidate.path), let result = runHelper(candidate) {
                return result
            }
        }
        return nil
    }

    static func runHelper(_ path: URL) -> ProcessSample? {
        let process = Process()
        process.executableURL = path
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            finished.signal()
        }
        do { try process.run() } catch { return nil }

        let output = HelperOutput(pipe.fileHandleForReading)
        let reader = DispatchWorkItem {
            output.read()
        }
        DispatchQueue.global(qos: .userInitiated).async(execute: reader)

        if process.isRunning {
            _ = finished.wait(timeout: .now() + .milliseconds(2500))
        }
        if process.isRunning {
            process.terminate()
            _ = finished.wait(timeout: .now() + .milliseconds(500))
            try? pipe.fileHandleForReading.close()
            reader.wait()
            return nil
        }
        reader.wait()
        guard process.terminationStatus == 0 else { return nil }
        return try? ProcessSample.decode(output.data)
    }

    private final class HelperOutput: @unchecked Sendable {
        private let handle: FileHandle
        var data = Data()

        init(_ handle: FileHandle) {
            self.handle = handle
        }

        func read() {
            data = handle.readDataToEndOfFile()
        }
    }
}
