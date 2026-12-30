import Foundation

/// A graphics lane a Windows program can run on.
enum Lane: String, CaseIterable, Identifiable {
    case d3dMetal = "d3dmetal"
    case mullion = "dxmt"
    case vkd3d
    case openGL = "wine_bare"

    var id: String { rawValue }

    /// The lane a saved engine means. `auto` runs on OpenGL, and older route names map to today's lanes.
    init?(saved engine: String) {
        switch engine {
        case "", "auto", "m32", "wine": self = .openGL
        case "m13", "gptk": self = .d3dMetal
        case "d3d9", "m9", "dxvk", "dxvk_32": self = .vkd3d
        case "dxmt_32", "m10", "m11", "m10_32", "m11_32", "fna_arm64", "fna_x86", "fna_mono_xna", "mono_fna_xna":
            self = .mullion
        default: self.init(rawValue: engine)
        }
    }

    var title: String {
        switch self {
        case .d3dMetal: return "D3DMetal"
        case .mullion: return "Mullion (DXMT)"
        case .vkd3d: return "VKD3D / DXVK"
        case .openGL: return "OpenGL"
        }
    }
}

/// What the running backend's `/status` says about its runtime.
struct Variant: Equatable {
    let isFex: Bool
    let fexHasD3DMetal: Bool
    let crossArchitectureAvailable: Bool
    let d3dMetalCacheAvailable: Bool
    let d3dMetalCacheNativeAvailable: Bool
    let metalReflexAvailable: Bool
    let linuxHostAvailable: Bool
    let isLinuxHost: Bool

    init(status: [String: Any] = [:]) {
        let fex = JSON.string(status, "variant").lowercased() == "fex"
        isFex = fex
        fexHasD3DMetal = JSON.bool(status, "d3dmetal_available")
        crossArchitectureAvailable = fex && JSON.bool(status, "crossarchitecture_available")
        d3dMetalCacheAvailable = JSON.bool(status, "d3dmetal_cache_available")
        d3dMetalCacheNativeAvailable = JSON.bool(status, "d3dmetal_cache_native_available")
        metalReflexAvailable = JSON.bool(status, "metal_reflex_available")
        linuxHostAvailable = fex && JSON.bool(status, "linuxhost_available")
        isLinuxHost = fex && JSON.bool(status, "linuxhost")
    }

    private var lacksD3DMetal: Bool { isFex && !fexHasD3DMetal }

    var lanes: [Lane] {
        lacksD3DMetal ? Lane.allCases.filter { $0 != .d3dMetal } : Lane.allCases
    }

    /// The lane `engine` runs on here, or nil for one Windows programs don't offer, such as MetalVR.
    func lane(for engine: String) -> Lane? {
        let lane = Lane(saved: engine)
        return lane == .d3dMetal && lacksD3DMetal ? .vkd3d : lane
    }
}
