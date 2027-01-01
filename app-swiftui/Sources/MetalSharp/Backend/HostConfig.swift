import Foundation

struct HostConfig: Sendable {
    var home: URL
    var binary: URL
    var resources: URL
    var validation: Bool

    var socket: URL { home.appending(path: "run/backend.sock") }

    static func fromEnvironment(
        validation: Bool,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        userHome: URL = FileManager.default.homeDirectoryForCurrentUser,
        bundleResources: URL? = Bundle.main.resourceURL
    ) throws -> HostConfig {
        let home: URL
        if validation {
            if let override = environment["METALSHARP_SWIFTUI_HOME"]
                ?? environment["METALSHARP_GPUI_HOME"]
            {
                home = URL(fileURLWithPath: override)
            } else {
                home = FileManager.default.temporaryDirectory.appending(path: "metalsharp-swiftui-validation")
            }
            try validateHome(home, userHome: userHome)
        } else {
            home = userHome.appending(path: ".metalsharp")
        }
        try checkSocketPath(home)

        let resources: URL
        var binary: URL
        if let bundleResources, let bundled = bundledBackend(in: bundleResources) {
            resources = bundleResources
            binary = bundled
        } else {
            resources = repoRoot.appending(path: "app")
            let build = environment["METALSHARP_VARIANT"] == "fex" ? "build-fex" : "build"
            binary = resources.appending(path: "src-c/\(build)/metalsharp-backend")
        }
        if let override = environment["METALSHARP_SWIFTUI_BACKEND"]
            ?? environment["METALSHARP_GPUI_BACKEND"]
        {
            binary = URL(fileURLWithPath: override)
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

    private static func bundledBackend(in resources: URL) -> URL? {
        let backend = resources.appending(path: "runtime/metalsharp-backend")
        return FileManager.default.isReadableFile(atPath: backend.path) ? backend : nil
    }

    /// The checkout this was built from, for runs outside the packaged app.
    /// This file is `<repo>/app-swiftui/Sources/MetalSharp/Backend/HostConfig.swift`.
    static let repoRoot = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }

    static func checkSocketPath(_ home: URL) throws {
        let socket = home.appending(path: "run/backend.sock").path
        if socket.utf8.count >= 104 {
            throw BackendError.transport("MetalSharp home path is too long for the backend socket")
        }
    }

    static func validateHome(_ home: URL, userHome: URL) throws {
        let path = home.path
        if !path.hasPrefix("/") || home.pathComponents.contains("..") {
            throw BackendError.transport("Use an absolute dedicated validation home without parent traversal")
        }
        let prodPath = userHome.appending(path: ".metalsharp").standardizedFileURL.path
        let stdPath = home.standardizedFileURL.path
        if stdPath == "/" || stdPath == userHome.standardizedFileURL.path
            || stdPath == prodPath || stdPath.hasPrefix(prodPath + "/")
        {
            throw BackendError.transport("Refusing production data as validation home")
        }
        var ancestor = home
        while true {
            if FileManager.default.fileExists(atPath: ancestor.path) {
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
