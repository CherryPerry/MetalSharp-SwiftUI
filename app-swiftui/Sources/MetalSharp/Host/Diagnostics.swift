import Foundation

enum Diagnostics {
    static func redactLine(_ line: String) -> String {
        let folded = line.lowercased()
        let markers = [
            "token", "password", "passwd", "api_key", "apikey", "api key", "authorization",
            "auth_code", "authcode", "client_secret", "bearer", "cookie", "--code",
            "?code=", "&code=", "?state=", "&state=",
        ]
        if markers.contains(where: { folded.contains($0) }) {
            return "[redacted credential-bearing diagnostic]"
        }
        if line.count > 4096 {
            return String(line.prefix(4096)) + "…"
        }
        return line
    }
}

enum ProblemReport {
    /// Unpackaged development runs have no bundle version.
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }

    static func write(home: URL, app: SharpApp, tuning: GameTuning) throws -> URL {
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Desktop")
        try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
        let zip = desktop.appending(path: "MetalSharp-\(slug(app.name))-\(stamp).zip")
        let staging = FileManager.default.temporaryDirectory.appending(path: "metalsharp-report-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        let user = ProcessInfo.processInfo.environment["USER"]
        func copyRedacted(_ source: URL, to name: String) {
            guard let text = try? String(contentsOf: source, encoding: .utf8) else { return }
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
                var redacted = Diagnostics.redactLine(String(line))
                if let user, user.count > 1 {
                    redacted = redacted.replacingOccurrences(of: "/Users/\(user)", with: "/Users/USER")
                    redacted = redacted.replacingOccurrences(of: "\\users\\\(user)", with: "\\users\\USER", options: .caseInsensitive)
                }
                return redacted
            }
            try? lines.joined(separator: "\n").write(to: staging.appending(path: name), atomically: true, encoding: .utf8)
        }

        let logs = home.appending(path: "logs")
        if let files = try? FileManager.default.contentsOfDirectory(at: logs, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "log" || file.lastPathComponent.hasSuffix(".log") {
                copyRedacted(file, to: "logs/\(file.lastPathComponent)")
            }
        }
        try? FileManager.default.createDirectory(at: staging.appending(path: "logs"), withIntermediateDirectories: true)

        let launches = logs.appending(path: "launches")
        if let files = try? FileManager.default.contentsOfDirectory(at: launches, includingPropertiesForKeys: [.contentModificationDateKey]) {
            let newest = files.sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
            var kept = 0
            for file in newest {
                let text = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").lowercased()
                let needles = [app.name, app.exePath, app.installDir, app.id].map { $0.lowercased() }.filter { !$0.isEmpty }
                if needles.contains(where: { text.contains($0) }) {
                    try? FileManager.default.createDirectory(at: staging.appending(path: "launches"), withIntermediateDirectories: true)
                    copyRedacted(file, to: "launches/\(file.lastPathComponent)")
                    kept += 1
                    if kept >= 5 { break }
                }
            }
        }

        var system = """
        MetalSharp \(version)
        Program: \(app.name)
        Id: \(app.id)
        Engine: \(app.engine)
        Executable: \(app.exePath)
        Folder: \(app.installDir)
        env: \(tuning.env)
        dllOverrides: \(tuning.dllOverrides)
        """
        if let user, user.count > 1 {
            system = system.replacingOccurrences(of: user, with: "USER")
        }
        try system.write(to: staging.appending(path: "system.txt"), atomically: true, encoding: .utf8)

        if FileManager.default.fileExists(atPath: zip.path) {
            try FileManager.default.removeItem(at: zip)
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        task.arguments = ["-c", "-k", "--sequesterRsrc", staging.path, zip.path]
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            throw BackendError.transport("Could not write the problem report")
        }
        return zip
    }

    static func slug(_ name: String) -> String {
        var out = ""
        for c in name {
            if c.isASCII && (c.isLetter || c.isNumber) {
                out.append(c)
            } else if !out.hasSuffix("-") && !out.isEmpty {
                out.append("-")
            }
        }
        let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if trimmed.isEmpty { return "game" }
        return String(trimmed.prefix(48))
    }
}
