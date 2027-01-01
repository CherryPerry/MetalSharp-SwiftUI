import Foundation

enum HomeRuntime {
    static let environmentKey = "METALSHARP_ACTIVE_RUNTIME"

    /// The Wine runtime the shared home already uses. The launcher does not write this choice.
    static func detect(home: URL) -> String {
        if let recorded = readToken(home.appending(path: "config/active-runtime")) {
            return recorded
        }
        if let recorded = setupVariant(home.appending(path: "setup.json")) {
            return recorded
        }
        let fexApp = exists(home.appending(path: "runtime/MetalSharp-Wine.app"))
        let regularApp = exists(home.appending(path: "runtime/MetalSharp-Wine-x86_64.app"))
        if fexApp && !regularApp {
            return "fex"
        }
        if regularApp && !fexApp {
            return "regular"
        }
        return "regular"
    }

    private static func readToken(_ url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let token = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).first.map(String.init)
        return normalize(token)
    }

    private static func normalize(_ value: String?) -> String? {
        guard let value else { return nil }
        switch value.lowercased() {
        case "fex": return "fex"
        case "regular": return "regular"
        default: return nil
        }
    }

    private static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    private static func setupVariant(_ file: URL) -> String? {
        guard let data = try? Data(contentsOf: file),
              let setup = try? JSONDecoder().decode(SetupRecord.self, from: data)
        else { return nil }
        return normalize(setup.runtime_variant)
    }

    private struct SetupRecord: Decodable {
        var runtime_variant: String?
    }
}
