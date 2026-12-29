import Foundation

struct HostConfig {
    var home: URL
    var binary: URL
    var resources: URL
    var validation: Bool

    var socket: URL { home.appendingPathComponent("run/backend.sock") }

    static func fromEnvironment(validation: Bool) throws -> HostConfig {
        let userHome = FileManager.default.homeDirectoryForCurrentUser
        let home: URL
        if validation {
            if let override = ProcessInfo.processInfo.environment["METALSHARP_SWIFTUI_HOME"]
                ?? ProcessInfo.processInfo.environment["METALSHARP_GPUI_HOME"]
            {
                home = URL(fileURLWithPath: override)
            } else {
                home = FileManager.default.temporaryDirectory.appendingPathComponent("metalsharp-swiftui-validation")
            }
            try validateHome(home, userHome: userHome)
        } else {
            home = userHome.appendingPathComponent(".metalsharp")
        }
        try checkSocketPath(home)

        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let packaged = executable.deletingLastPathComponent().appendingPathComponent("../Resources").standardizedFileURL
        let bundleResources = Bundle.main.resourceURL
        let repo = repoRoot()
        let packagedBackend = packaged.appendingPathComponent("runtime/metalsharp-backend")
        let bundleBackend = bundleResources?.appendingPathComponent("runtime/metalsharp-backend")
        let resources: URL
        if FileManager.default.isReadableFile(atPath: packagedBackend.path) {
            resources = packaged
        } else if let bundleResources, let bundleBackend, FileManager.default.isReadableFile(atPath: bundleBackend.path) {
            resources = bundleResources
        } else {
            resources = repo.appendingPathComponent("app")
        }

        let binary: URL
        if let override = ProcessInfo.processInfo.environment["METALSHARP_SWIFTUI_BACKEND"]
            ?? ProcessInfo.processInfo.environment["METALSHARP_GPUI_BACKEND"]
        {
            binary = URL(fileURLWithPath: override)
        } else if FileManager.default.isReadableFile(atPath: resources.appendingPathComponent("runtime/metalsharp-backend").path) {
            binary = resources.appendingPathComponent("runtime/metalsharp-backend")
        } else if ProcessInfo.processInfo.environment["METALSHARP_VARIANT"] == "fex" {
            binary = repo.appendingPathComponent("app/src-c/build-fex/metalsharp-backend")
        } else {
            binary = repo.appendingPathComponent("app/src-c/build/metalsharp-backend")
        }
        guard FileManager.default.isReadableFile(atPath: binary.path) else {
            throw BackendError.transport("Build/package the C backend before enabling connected mode")
        }
        return HostConfig(
            home: home,
            binary: binary.resolvingSymlinksInPath(),
            resources: resources,
            validation: validation
        )
    }

    static func repoRoot() -> URL {
        var url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        for _ in 0..<8 {
            let marker = url.appendingPathComponent("app/src-c/Makefile")
            if FileManager.default.fileExists(atPath: marker.path) {
                return url
            }
            url.deleteLastPathComponent()
        }
        let source = URL(fileURLWithPath: #filePath)
        return source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func checkSocketPath(_ home: URL) throws {
        let socket = home.appendingPathComponent("run/backend.sock").path
        if socket.utf8.count >= 104 {
            throw BackendError.transport("MetalSharp home path is too long for the backend socket")
        }
    }

    static func validateHome(_ home: URL, userHome: URL) throws {
        let path = home.path
        if !path.hasPrefix("/") || home.pathComponents.contains("..") {
            throw BackendError.transport("Use an absolute dedicated validation home without parent traversal")
        }
        if path == "/" || home.standardizedFileURL == userHome.standardizedFileURL
            || path.hasPrefix(userHome.appendingPathComponent(".metalsharp").path)
        {
            throw BackendError.transport("Refusing production data as validation home")
        }
        var ancestor = home
        while true {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: ancestor.path, isDirectory: &isDir) {
                let values = try ancestor.resourceValues(forKeys: [.isSymbolicLinkKey])
                if values.isSymbolicLink == true && ancestor.path != "/tmp" && ancestor.path != "/var" {
                    throw BackendError.transport("Validation home must not traverse user-created symlinks")
                }
            }
            let parent = ancestor.deletingLastPathComponent()
            if parent.path == ancestor.path { break }
            ancestor = parent
        }
    }
}

enum LaunchMode {
    case production
    case validation

    static func parse(_ arguments: [String]) throws -> LaunchMode {
        let args = arguments.filter { !$0.hasPrefix("-psn") && !$0.hasPrefix("-NS") && !$0.hasPrefix("-Apple") }
        switch args {
        case []:
            return .production
        case ["--connected-validation"]:
            return .validation
        default:
            throw BackendError.transport("Use no arguments for MetalSharp, or --connected-validation for an isolated data home")
        }
    }
}
