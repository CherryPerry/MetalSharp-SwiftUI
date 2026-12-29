import Foundation

struct FoundModLoader: Equatable {
    var name: String
    var dlls: [String]
    var launcher: String?
}

enum ModLoader {
    private static let byMarker: [(String, String, [String])] = [
        ("BepInEx", "bepinex", ["winhttp", "version"]),
        ("BepInEx", "doorstop_config.ini", ["winhttp", "version"]),
        ("MelonLoader", "melonloader", ["version", "winhttp", "winmm"]),
        ("UE4SS", "ue4ss.dll", ["dwmapi", "xinput1_3"]),
        ("UE4SS", "ue4ss", ["dwmapi", "xinput1_3"]),
    ]

    private static let proxies = [
        "dinput8", "dsound", "winmm", "version", "xinput1_3", "xinput1_4", "wininet", "winhttp", "dinput",
    ]

    private static let modFolders = ["mods", "plugins", "scripts", "asi"]

    private static let launchers: [(String, String)] = [
        ("SKSE", "skse64_loader.exe"),
        ("SKSE", "skse_loader.exe"),
        ("F4SE", "f4se_loader.exe"),
        ("SFSE", "sfse_loader.exe"),
        ("NVSE", "nvse_loader.exe"),
        ("OBSE", "obse_loader.exe"),
        ("FOSE", "fose_loader.exe"),
        ("Mod Engine 2", "modengine2_launcher.exe"),
    ]

    static func detect(in folder: URL) -> [FoundModLoader] {
        detect(in: [folder])
    }

    static func detect(in folders: [URL]) -> [FoundModLoader] {
        var found: [FoundModLoader] = []
        for folder in folders {
            for item in detectIn(folder) {
                add(&found, item)
            }
        }
        return found
    }

    static func dllOverrides(from found: [FoundModLoader], existing: String) -> String {
        var parts = existing.split(separator: ";").map(String.init).filter { !$0.isEmpty }
        for loader in found {
            for dll in loader.dlls {
                let entry = "\(dll)=n,b"
                if !parts.contains(where: { $0.lowercased().hasPrefix("\(dll)=") }) {
                    parts.append(entry)
                }
            }
        }
        return parts.joined(separator: ";")
    }

    private static func detectIn(_ folder: URL) -> [FoundModLoader] {
        let names = listing(folder)
        let files = names.files
        let folders = names.folders
        func hasDll(_ dll: String) -> Bool { files.contains("\(dll).dll") }
        var found: [FoundModLoader] = []
        for (name, marker, dlls) in byMarker {
            if files.contains(marker) || folders.contains(marker) {
                let present = dlls.filter(hasDll)
                if !present.isEmpty {
                    add(&found, FoundModLoader(name: name, dlls: present, launcher: nil))
                }
            }
        }
        let asi = files.contains(where: { $0.hasSuffix(".asi") }) || folders.contains(where: { modFolders.contains($0) })
        if asi {
            let taken = Set(found.flatMap(\.dlls))
            let dlls = proxies.filter { hasDll($0) && !taken.contains($0) }
            if !dlls.isEmpty {
                add(&found, FoundModLoader(name: "ASI loader", dlls: dlls, launcher: nil))
            }
        }
        for (name, launcher) in launchers where files.contains(launcher) {
            add(&found, FoundModLoader(name: name, dlls: [], launcher: launcher))
        }
        return found
    }

    private static func add(_ found: inout [FoundModLoader], _ item: FoundModLoader) {
        if let index = found.firstIndex(where: { $0.name == item.name }) {
            for dll in item.dlls where !found[index].dlls.contains(dll) {
                found[index].dlls.append(dll)
            }
            if found[index].launcher == nil { found[index].launcher = item.launcher }
        } else {
            found.append(item)
        }
    }

    private static func listing(_ folder: URL) -> (files: Set<String>, folders: Set<String>) {
        var files = Set<String>()
        var folders = Set<String>()
        guard let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return (files, folders)
        }
        for entry in entries {
            let name = entry.lastPathComponent.lowercased()
            let isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            if isDir { folders.insert(name) } else { files.insert(name) }
        }
        return (files, folders)
    }
}
