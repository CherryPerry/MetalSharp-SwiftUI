import Foundation

final class Variant: @unchecked Sendable {
    static let shared = Variant()

    private let lock = NSLock()
    private var fex = false
    private var appFex = false
    private var linuxHost = false
    private var linuxHostAvailable = false
    private var fexD3DMetal = false
    private var crossArchitecture = false
    private var d3dMetalCache = false
    private var d3dMetalCacheNative = false
    private var metalReflex = false

    static let x86_64PipelineOptions: [(String, String)] = [
        ("d3dmetal", "D3DMetal"),
        ("dxmt", "Mullion (DXMT)"),
        ("vkd3d", "VKD3D / DXVK"),
        ("wine_bare", "OpenGL"),
        ("metalvr", "MetalVR"),
    ]

    private static let fexPipelineOptions: [(String, String)] = [
        ("d3dmetal", "D3DMetal"),
        ("dxmt", "Mullion (DXMT)"),
        ("vkd3d", "VKD3D / DXVK"),
        ("wine_bare", "OpenGL"),
        ("metalvr", "MetalVR"),
    ]

    var isFex: Bool { withLock { fex } }
    var fexHasD3DMetal: Bool { withLock { fexD3DMetal } }
    var crossArchitectureAvailable: Bool { withLock { fex && crossArchitecture } }
    var d3dMetalCacheAvailable: Bool { withLock { d3dMetalCache } }
    var d3dMetalCacheNativeAvailable: Bool { withLock { d3dMetalCacheNative } }
    var metalReflexAvailable: Bool { withLock { metalReflex } }
    var linuxHostAvailableFlag: Bool { withLock { linuxHostAvailable } }
    var isLinuxHost: Bool { withLock { fex && linuxHost } }

    func setFromReply(_ reply: [String: Any]) {
        withLock {
            if let on = reply["linuxhost"] as? Bool { linuxHost = on }
            if let available = reply["linuxhost_available"] as? Bool { linuxHostAvailable = available }
            if let available = reply["crossarchitecture_available"] as? Bool { crossArchitecture = available }
            if let available = reply["d3dmetal_cache_available"] as? Bool { d3dMetalCache = available }
            if let available = reply["d3dmetal_cache_native_available"] as? Bool { d3dMetalCacheNative = available }
            if let available = reply["metal_reflex_available"] as? Bool { metalReflex = available }
            if let available = reply["d3dmetal_available"] as? Bool { fexD3DMetal = available }
            fex = replyIs(reply, "variant")
            if reply["app_variant"] != nil {
                appFex = replyIs(reply, "app_variant")
            } else {
                appFex = fex
            }
        }
    }

    func engineOptions() -> [(String, String)] {
        let lanes = isFex ? fexPipelineOptionsNow() : Self.x86_64PipelineOptions
        return lanes.filter { $0.0 != "metalvr" }
    }

    func appEngineOptions() -> [(String, String)] {
        var options = engineOptions()
        if !options.contains(where: { $0.0 == "wine_bare" }) {
            options.append(("wine_bare", "OpenGL"))
        }
        return options
    }

    func engineLane(_ engine: String, autoLane: String = "wine_bare") -> String {
        if engine.isEmpty || engine == "auto" { return autoLane }
        return isFex ? fexPipeline(engine) : x86_64Pipeline(engine)
    }

    func x86_64Pipeline(_ id: String) -> String {
        switch id {
        case "m13", "gptk": return "d3dmetal"
        case "d3d9", "m9", "dxvk", "dxvk_32": return "vkd3d"
        case "dxmt_32", "m10", "m11", "m10_32", "m11_32", "fna_arm64", "fna_x86", "fna_mono_xna", "mono_fna_xna":
            return "dxmt"
        case "m32", "wine": return "wine_bare"
        default: return id
        }
    }

    func fexPipeline(_ id: String) -> String {
        fexLane(id, d3dmetal: fexHasD3DMetal)
    }

    func fexLane(_ id: String, d3dmetal: Bool) -> String {
        switch id {
        case "d3dmetal", "m13", "gptk":
            return d3dmetal ? "d3dmetal" : "vkd3d"
        case "d3d9", "m9", "dxvk", "dxvk_32": return "vkd3d"
        case "dxmt_32", "m10", "m11", "m10_32", "m11_32", "fna_arm64", "fna_x86", "fna_mono_xna", "mono_fna_xna":
            return "dxmt"
        case "m32", "wine": return "wine_bare"
        default: return id
        }
    }

    func label(for engine: String) -> String {
        let lane = engineLane(engine)
        return appEngineOptions().first(where: { $0.0 == lane })?.1 ?? lane
    }

    private func fexPipelineOptionsNow() -> [(String, String)] {
        fexHasD3DMetal ? Self.fexPipelineOptions : Array(Self.fexPipelineOptions.dropFirst())
    }

    private func replyIs(_ reply: [String: Any], _ key: String) -> Bool {
        (reply[key] as? String)?.lowercased() == "fex"
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
