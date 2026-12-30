import Foundation

/// What the running backend's `/status` says about its runtime.
struct Variant: Equatable {
    /// The active session's flags, for views that have no session of their own.
    static var shared = Variant()

    let isFex: Bool
    let fexHasD3DMetal: Bool
    let crossArchitectureAvailable: Bool
    let d3dMetalCacheAvailable: Bool
    let d3dMetalCacheNativeAvailable: Bool
    let metalReflexAvailable: Bool
    let linuxHostAvailableFlag: Bool
    let isLinuxHost: Bool

    init(status: [String: Any] = [:]) {
        let fex = JSON.string(status, "variant").lowercased() == "fex"
        isFex = fex
        fexHasD3DMetal = JSON.bool(status, "d3dmetal_available")
        crossArchitectureAvailable = fex && JSON.bool(status, "crossarchitecture_available")
        d3dMetalCacheAvailable = JSON.bool(status, "d3dmetal_cache_available")
        d3dMetalCacheNativeAvailable = JSON.bool(status, "d3dmetal_cache_native_available")
        metalReflexAvailable = JSON.bool(status, "metal_reflex_available")
        linuxHostAvailableFlag = JSON.bool(status, "linuxhost_available")
        isLinuxHost = fex && JSON.bool(status, "linuxhost")
    }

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
}
