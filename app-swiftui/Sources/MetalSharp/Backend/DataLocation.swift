import Foundation

enum DataLocation: Equatable {
    case missing
    case thisMac
    case drive(folder: URL, name: String)
    case disconnected(folder: URL, name: String)
}

enum DataLocationLookup {
    static let driveFolder = "MetalSharp"
    static let marker = ".metalsharp-data.json"

    static func location(home: URL) -> DataLocation {
        guard FileManager.default.fileExists(atPath: home.path) || isSymlink(home) else {
            return .missing
        }
        if !isSymlink(home) {
            return .thisMac
        }
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: home.path) else {
            return .missing
        }
        let folder: URL
        if target.hasPrefix("/") {
            folder = URL(fileURLWithPath: target)
        } else {
            folder = home.deletingLastPathComponent().appending(path: target)
        }
        let name = driveName(of: folder)
        var folderIsDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: folder.path, isDirectory: &folderIsDir), folderIsDir.boolValue {
            return .drive(folder: folder, name: name)
        }
        return .disconnected(folder: folder, name: name)
    }

    static func reconnect(home: URL, drives: [URL]? = nil) -> Bool {
        switch location(home: home) {
        case .drive: return true
        case .disconnected: break
        default: return false
        }
        guard let id = readId(in: recordPath(home: home)) else { return false }
        for drive in drives ?? Self.drives() {
            let folder = drive.appending(path: driveFolder)
            if readId(in: folder.appending(path: marker)) == id {
                return link(home: home, folder: folder) && writeRecord(home: home, folder: folder, id: id)
            }
        }
        return false
    }

    static func isFirstLaunch(home: URL) -> Bool {
        let completed: Bool
        if let data = try? Data(contentsOf: home.appending(path: "setup.json")),
           let setup = try? JSONDecoder().decode(SetupCompletion.self, from: data)
        {
            completed = setup.completed == true
        } else {
            completed = false
        }
        return !completed
    }

    private struct SetupCompletion: Decodable {
        var completed: Bool?
    }

    static func driveName(of folder: URL) -> String {
        if FileManager.default.fileExists(atPath: folder.path),
           let values = try? folder.resourceValues(forKeys: [.volumeNameKey, .volumeIsRootFileSystemKey]),
           values.volumeIsRootFileSystem != true,
           let name = values.volumeName, !name.isEmpty
        {
            return name
        }
        let parts = folder.pathComponents
        if let index = parts.firstIndex(of: "Volumes"), parts.count > index + 1 {
            return parts[index + 1]
        }
        return folder.lastPathComponent
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    private static func recordPath(home: URL) -> URL {
        home.deletingLastPathComponent()
            .appending(path: "Library/Application Support/MetalSharp/data-location.json")
    }

    private struct Record: Codable {
        var id: String
        var folder: String?
    }

    private static func readId(in file: URL) -> String? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data).id
    }

    private static func writeRecord(home: URL, folder: URL, id: String) -> Bool {
        let path = recordPath(home: home)
        try? FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(Record(id: id, folder: folder.path)) else { return false }
        return (try? data.write(to: path, options: .atomic)) != nil
    }

    private static func link(home: URL, folder: URL) -> Bool {
        if isSymlink(home) {
            try? FileManager.default.removeItem(at: home)
        } else if FileManager.default.fileExists(atPath: home.path) {
            return false
        }
        do {
            try FileManager.default.createSymbolicLink(at: home, withDestinationURL: folder)
            return true
        } catch {
            return false
        }
    }

    /// Local, writable drives under `/Volumes`.
    static func drives() -> [URL] {
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey, .volumeIsReadOnlyKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []
        return volumes.filter { volume in
            guard volume.deletingLastPathComponent().path == "/Volumes",
                  let values = try? volume.resourceValues(forKeys: keys)
            else { return false }
            return values.volumeIsLocal == true && values.volumeIsReadOnly == false
        }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
