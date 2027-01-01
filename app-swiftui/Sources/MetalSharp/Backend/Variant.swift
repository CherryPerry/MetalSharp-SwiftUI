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
struct Variant: Equatable, Sendable {
    let isFex: Bool
    let fexHasD3DMetal: Bool
    let crossArchitectureAvailable: Bool
    let d3dMetalCacheAvailable: Bool
    let d3dMetalCacheNativeAvailable: Bool
    let metalReflexAvailable: Bool
    let linuxHostAvailable: Bool

    init(
        isFex: Bool = false,
        fexHasD3DMetal: Bool = false,
        crossArchitectureAvailable: Bool = false,
        d3dMetalCacheAvailable: Bool = false,
        d3dMetalCacheNativeAvailable: Bool = false,
        metalReflexAvailable: Bool = false,
        linuxHostAvailable: Bool = false
    ) {
        self.isFex = isFex
        self.fexHasD3DMetal = fexHasD3DMetal
        self.crossArchitectureAvailable = crossArchitectureAvailable
        self.d3dMetalCacheAvailable = d3dMetalCacheAvailable
        self.d3dMetalCacheNativeAvailable = d3dMetalCacheNativeAvailable
        self.metalReflexAvailable = metalReflexAvailable
        self.linuxHostAvailable = linuxHostAvailable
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

extension Variant: Decodable {
    private enum CodingKeys: String, CodingKey {
        case variant
        case d3dmetalAvailable = "d3dmetal_available"
        case crossarchitectureAvailable = "crossarchitecture_available"
        case d3dmetalCacheAvailable = "d3dmetal_cache_available"
        case d3dmetalCacheNativeAvailable = "d3dmetal_cache_native_available"
        case metalReflexAvailable = "metal_reflex_available"
        case linuxhostAvailable = "linuxhost_available"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fex = container.decodeLenientString(forKey: .variant).lowercased() == "fex"
        self.init(
            isFex: fex,
            fexHasD3DMetal: container.decodeLenientBool(forKey: .d3dmetalAvailable),
            crossArchitectureAvailable: fex && container.decodeLenientBool(forKey: .crossarchitectureAvailable),
            d3dMetalCacheAvailable: container.decodeLenientBool(forKey: .d3dmetalCacheAvailable),
            d3dMetalCacheNativeAvailable: container.decodeLenientBool(forKey: .d3dmetalCacheNativeAvailable),
            metalReflexAvailable: container.decodeLenientBool(forKey: .metalReflexAvailable),
            linuxHostAvailable: fex && container.decodeLenientBool(forKey: .linuxhostAvailable)
        )
    }
}
