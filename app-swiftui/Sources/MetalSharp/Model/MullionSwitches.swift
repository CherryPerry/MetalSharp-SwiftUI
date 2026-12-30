import Foundation

struct EnvSwitch: Equatable {
    var id: String
    var title: String
    var hint: String
    var variable: String
    var value: String
    var defaultOn: Bool

    func isOn(_ text: String) -> Bool {
        if let current = EnvText.value(of: text, name: variable) {
            return (current == value) != defaultOn
        }
        return defaultOn
    }

    func turned(_ text: String, on: Bool) -> String {
        let set = (on != defaultOn) ? value : nil
        var next = EnvText.withVariable(text, name: variable, value: set)
        if variable == "MULLION_TRACE_GPU" {
            for also in ["MULLION_TRACE_MEMORY", "MULLION_TRACE_SHADER", "MULLION_TRACE_PRESENT"] {
                next = EnvText.withVariable(next, name: also, value: set)
            }
        }
        return next
    }
}

enum MullionSwitches {
    static let switches: [EnvSwitch] = [
        EnvSwitch(
            id: "mullion-memory-saver",
            title: "Memory saver",
            hint: "A Direct3D 12 game's large HDR textures take half the memory with lossy compression, at a small cost in precision (M2 and later). For a game that runs out of memory on this Mac.",
            variable: "MULLION_LOSSY_TEXTURES",
            value: "1",
            defaultOn: false
        ),
        EnvSwitch(
            id: "mullion-keep-wired",
            title: "Keep memory ready while idle",
            hint: "Keeps the game's GPU memory in place through pauses, loading screens and time in the background, so its first frames after are not slow.",
            variable: "MULLION_RESIDENCY_HEARTBEAT",
            value: "0",
            defaultOn: true
        ),
        EnvSwitch(
            id: "mullion-detailed-log",
            title: "Detailed log",
            hint: "Mullion's log also notes GPU errors, memory, slow shaders and late frames, for a problem report.",
            variable: "MULLION_TRACE_GPU",
            value: "1",
            defaultOn: false
        ),
    ]

    static let displayLog = EnvSwitch(
        id: "game-display-log",
        title: "Display log",
        hint: "The game's launch log also notes its window's size and position, fullscreen, focus and display mode changes, for a problem report about the screen. It makes the log much longer.",
        variable: "WINEDEBUG",
        value: "fixme-all,+macdrv,+display",
        defaultOn: false
    )

    static let crossArchitecture = EnvSwitch(
        id: "game-setting-crossarchitecture",
        title: "CrossArchitecture",
        hint: "Runs the game's x86 code in Apple's CrossArchitecture, from the Game Porting Toolkit, instead of FEX: for a game that crashes or runs badly on FEX. 64-bit games only; 32-bit ones stay on FEX. This game only.",
        variable: "METALSHARP_CROSSARCHITECTURE",
        value: "1",
        defaultOn: false
    )

    static let rtxRemix = EnvSwitch(
        id: "game-setting-rtx-remix",
        title: "RTX Remix",
        hint: "For a Direct3D 9 game with NVIDIA's RTX Remix added to its folder: turns on the MoltenVK ray tracing that Remix draws with. Experimental. This game only.",
        variable: "MVK_CONFIG_ENABLE_EXPERIMENTAL_RAY_TRACING",
        value: "1",
        defaultOn: false
    )
}

/// A choice kept in one environment variable. The fallback choice leaves the variable unset.
protocol EnvChoice: RawRepresentable<String>, CaseIterable, Hashable {
    static var variable: String { get }
    static var fallback: Self { get }
    var title: String { get }
}

extension EnvChoice {
    init(env: String) {
        self = EnvText.value(of: env, name: Self.variable).flatMap(Self.init(rawValue:)) ?? Self.fallback
    }

    func applied(to env: String) -> String {
        EnvText.withVariable(env, name: Self.variable, value: self == Self.fallback ? nil : rawValue)
    }
}

enum D3DMetalCache: String, EnvChoice {
    case off = "0"
    case pipelines = "1"
    case metal8GB = "hack"
    /// Also keeps Metal 4's pipelines. Only set by hand in the environment.
    case full

    static let variable = "METALSHARP_PIPELINE_CACHE"
    static let fallback = Self.off

    /// The choices this runtime offers, plus `current` when it is not one of them.
    static func choices(for variant: Variant, current: Self) -> [Self] {
        var choices: [Self] = [.off, .pipelines]
        if variant.d3dMetalCacheNativeAvailable { choices.append(.metal8GB) }
        if !choices.contains(current) { choices.append(current) }
        return choices
    }

    var title: String {
        switch self {
        case .off: return "Off"
        case .pipelines: return "Pipelines"
        case .metal8GB: return "Metal 8 GB"
        case .full: return "Full"
        }
    }
}

enum MetalReflex: String, EnvChoice {
    case game
    case on = "1"
    case boost = "2"
    case off

    static let variable = "METALSHARP_REFLEX"
    static let fallback = Self.game

    var title: String {
        switch self {
        case .game: return "Game"
        case .on: return "On"
        case .boost: return "Boost"
        case .off: return "Off"
        }
    }
}

enum EnvText {
    static func value(of text: String, name: String) -> String? {
        entries(text)?.reversed().first(where: { $0.name == name })?.value
    }

    static func withVariable(_ text: String, name: String, value: String?) -> String {
        if let value {
            return added(text, "\(name)=\(value)")
        }
        return without(text, name)
    }

    static func without(_ text: String, _ name: String) -> String {
        guard var all = entries(text) else { return text }
        all.removeAll { $0.name == name }
        return all.map(\.text).joined(separator: " ")
    }

    static func added(_ text: String, _ typed: String) -> String {
        guard var all = entries(text), let extra = entries(typed) else { return text }
        for entry in extra {
            all.removeAll { $0.name == entry.name }
            all.append(entry)
        }
        return all.map(\.text).joined(separator: " ")
    }

    struct Entry {
        var name: String
        var value: String?
        var text: String
    }

    static func entries(_ text: String) -> [Entry]? {
        var out: [Entry] = []
        var raw = ""
        var plain = ""
        var quote: Character?
        let chars = Array(text)
        var index = 0
        while index < chars.count {
            let c = chars[index]
            if quote == nil && c.isWhitespace {
                if !raw.isEmpty {
                    out.append(entry(raw, plain))
                    raw = ""
                    plain = ""
                }
                index += 1
                continue
            }
            raw.append(c)
            if quote == nil && (c == "\"" || c == "'") {
                quote = c
            } else if let open = quote, c == open {
                quote = nil
            } else if quote == "\"", c == "\\", index + 1 < chars.count, chars[index + 1] == "\"" || chars[index + 1] == "\\" {
                index += 1
                raw.append(chars[index])
                plain.append(chars[index])
                index += 1
                continue
            } else {
                plain.append(c)
            }
            index += 1
        }
        if quote != nil { return nil }
        if !raw.isEmpty { out.append(entry(raw, plain)) }
        return out
    }

    private static func entry(_ text: String, _ plain: String) -> Entry {
        if plain.hasPrefix("-") {
            return Entry(name: String(plain.dropFirst()), value: nil, text: text)
        }
        if let eq = plain.firstIndex(of: "=") {
            return Entry(name: String(plain[..<eq]), value: String(plain[plain.index(after: eq)...]), text: text)
        }
        return Entry(name: plain, value: nil, text: text)
    }
}
