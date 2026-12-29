import Foundation

enum LibraryPage: String, CaseIterable, Identifiable, Hashable {
    case steam
    case ubisoft
    case battleNet
    case rockstar
    case gog
    case epicLauncher
    case gameJolt
    case windowsPrograms
    case logs

    var id: String { storageId }

    static let launchers: [LibraryPage] = [
        .steam, .ubisoft, .battleNet, .rockstar, .gog, .epicLauncher, .gameJolt, .windowsPrograms,
    ]

    static let enabled: [LibraryPage] = [.windowsPrograms, .logs]

    var label: String {
        switch self {
        case .windowsPrograms: return "Windows Programs"
        case .logs: return "Logs"
        default: return englishLabel
        }
    }

    var englishLabel: String {
        switch self {
        case .steam: return "Steam"
        case .ubisoft: return "Ubisoft"
        case .battleNet: return "Battle.net"
        case .rockstar: return "Rockstar"
        case .gog: return "GOG"
        case .epicLauncher: return "Epic Games"
        case .windowsPrograms: return "Windows Programs"
        case .gameJolt: return "Game Jolt"
        case .logs: return "Logs"
        }
    }

    var icon: String {
        switch self {
        case .steam: return "icon-steam.svg"
        case .ubisoft: return "icon-ubisoft.svg"
        case .battleNet: return "icon-battlenet.svg"
        case .rockstar: return "icon-rockstar.svg"
        case .gog: return "source-gog.svg"
        case .epicLauncher: return "source-epic.svg"
        case .windowsPrograms: return "icon-windows.svg"
        case .gameJolt: return "icon-bolt.svg"
        case .logs: return "icon-logs.svg"
        }
    }

    var systemImage: String {
        switch self {
        case .windowsPrograms: return "macwindow"
        case .logs: return "doc.text"
        default: return "square.grid.2x2"
        }
    }

    var storageId: String {
        switch self {
        case .steam: return "steam"
        case .ubisoft: return "ubisoft"
        case .battleNet: return "battlenet"
        case .rockstar: return "rockstar"
        case .gog: return "gog"
        case .epicLauncher: return "epic"
        case .windowsPrograms: return "windows"
        case .gameJolt: return "gamejolt"
        case .logs: return "logs"
        }
    }

    static func fromStorageId(_ id: String) -> LibraryPage? {
        let id = id == "epiclauncher" ? "epic" : id
        return (launchers + [.logs]).first { $0.storageId == id }
    }
}
