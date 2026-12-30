import Foundation

enum LibraryPage: CaseIterable, Identifiable {
    case steam
    case ubisoft
    case battleNet
    case rockstar
    case gog
    case epicLauncher
    case gameJolt
    case windowsPrograms
    case processManager
    case logs

    var id: Self { self }

    static let enabled: [LibraryPage] = [.windowsPrograms, .processManager, .logs]

    var label: String {
        switch self {
        case .steam: return "Steam"
        case .ubisoft: return "Ubisoft"
        case .battleNet: return "Battle.net"
        case .rockstar: return "Rockstar"
        case .gog: return "GOG"
        case .epicLauncher: return "Epic Games"
        case .gameJolt: return "Game Jolt"
        case .windowsPrograms: return "Programs"
        case .processManager: return "Process Manager"
        case .logs: return "Logs"
        }
    }

    var systemImage: String {
        switch self {
        case .windowsPrograms: return "macwindow"
        case .processManager: return "gauge.with.dots.needle.67percent"
        case .logs: return "doc.text"
        default: return "square.grid.2x2"
        }
    }
}
