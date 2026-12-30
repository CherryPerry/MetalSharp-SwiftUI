import Darwin
import Foundation

enum WineShutdown {
    static func killAll(home: URL, resources: URL) {
        let data = home.resolvingSymlinksInPath()
        let bundled = ["MetalSharp-Wine.app", "MetalSharp Steam.app"].compactMap { name -> URL? in
            let url = resources.appendingPathComponent(name)
            return FileManager.default.fileExists(atPath: url.path) ? url.resolvingSymlinksInPath() : nil
        }
        let own = getpid()
        for pid in pids() where pid > 1 && pid != own {
            guard let executable = executablePath(pid) else { continue }
            if owns(executable: executable, data: data, bundled: bundled) {
                kill(pid, SIGKILL)
            }
        }
    }

    static func owns(executable: URL, data: URL, bundled: [URL]) -> Bool {
        if bundled.contains(where: { executable.path.hasPrefix($0.path) }) {
            return true
        }
        let dataPath = data.path.hasSuffix("/") ? data.path : data.path + "/"
        guard executable.path.hasPrefix(dataPath) else { return false }
        let relative = String(executable.path.dropFirst(dataPath.count))
        return isWineExecutable(relative)
    }

    static func isWineExecutable(_ relative: String) -> Bool {
        let name = URL(fileURLWithPath: relative).lastPathComponent.lowercased()
        return relative.contains("MetalSharp-Wine.app/")
            || relative.contains("/lib/wine/")
            || relative.contains("/wine/bin/")
            || name.hasPrefix("wine")
            || name.contains("-wine")
    }

    private static func pids() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let bytes = Int32(pids.count * MemoryLayout<pid_t>.size)
        let found = proc_listallpids(&pids, bytes)
        return Array(pids.prefix(Int(max(found, 0))))
    }
}

/// The executable a running process was started from.
func executablePath(_ pid: pid_t) -> URL? {
    var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    guard length > 0 else { return nil }
    return URL(fileURLWithPath: String(decoding: buffer.prefix(Int(length)), as: UTF8.self))
}
