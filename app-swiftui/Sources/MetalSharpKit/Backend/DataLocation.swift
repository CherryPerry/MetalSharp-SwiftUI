import Foundation

enum DataLocation: Equatable {
    case missing
    case thisMac
    case drive(folder: URL, name: String)
    case disconnected(folder: URL, name: String)

    var driveName: String? {
        switch self {
        case .drive(_, let name), .disconnected(_, let name): return name
        default: return nil
        }
    }
}

enum DataLocationLookup {
    static let driveFolder = "MetalSharp"
    static let marker = ".metalsharp-data.json"

    static func location(home: URL) -> DataLocation {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: home.path, isDirectory: &isDir) || isSymlink(home) else {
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
            folder = home.deletingLastPathComponent().appendingPathComponent(target)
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
            let folder = drive.appendingPathComponent(driveFolder)
            if readId(in: folder.appendingPathComponent(marker)) == id {
                return link(home: home, folder: folder) && writeRecord(home: home, folder: folder, id: id)
            }
        }
        return false
    }

    static func isFirstLaunch(home: URL) -> Bool {
        !JSON.bool(JSON.object(contentsOf: home.appendingPathComponent("setup.json")), "completed")
    }

    static func driveName(of folder: URL) -> String {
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
            .appendingPathComponent("Library/Application Support/MetalSharp/data-location.json")
    }

    private static func readId(in file: URL) -> String? {
        JSON.object(contentsOf: file)["id"] as? String
    }

    private static func writeRecord(home: URL, folder: URL, id: String) -> Bool {
        let path = recordPath(home: home)
        try? FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        let payload: [String: Any] = ["id": id, "folder": folder.path]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]) else { return false }
        return (try? data.write(to: path)) != nil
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
