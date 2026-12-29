import Darwin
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

    static func reconnect(home: URL) -> Bool {
        switch location(home: home) {
        case .drive: return true
        case .disconnected: break
        default: return false
        }
        guard let id = recordedId(home: home) else { return false }
        for drive in drives() {
            let folder = drive.appendingPathComponent(driveFolder)
            if readMarker(folder) == id {
                return link(home: home, folder: folder) && writeRecord(home: home, folder: folder, id: id)
            }
        }
        return false
    }

    static func isFirstLaunch(home: URL) -> Bool {
        let setup = home.appendingPathComponent("setup.json")
        guard let data = try? Data(contentsOf: setup),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return true }
        return json["completed"] as? Bool != true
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

    private static func recordedId(home: URL) -> String? {
        guard let data = try? Data(contentsOf: recordPath(home: home)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return json["id"] as? String
    }

    private static func readMarker(_ folder: URL) -> String? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(marker)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return json["id"] as? String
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

    private static func drives() -> [URL] {
        var mounts: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&mounts, MNT_NOWAIT)
        guard count > 0, let mounts else { return [] }
        var list: [URL] = []
        for index in 0..<Int(count) {
            let fs = mounts[index]
            let kind = withUnsafeBytes(of: fs.f_fstypename) { raw -> String in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }
            let mount = withUnsafeBytes(of: fs.f_mntonname) { raw -> String in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }
            let flags = Int32(fs.f_flags)
            let url = URL(fileURLWithPath: mount)
            if !["apfs", "hfs"].contains(kind) { continue }
            if flags & MNT_LOCAL == 0 { continue }
            if flags & (MNT_RDONLY | MNT_DONTBROWSE | MNT_ROOTFS) != 0 { continue }
            if url.deletingLastPathComponent().path != "/Volumes" { continue }
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("Backups.backupdb").path) { continue }
            if url.lastPathComponent.hasPrefix(".") { continue }
            list.append(url)
        }
        return list.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
