import Foundation
import SwiftUI

enum SettingsCopy {
    private static let lock = NSLock()
    private static var loaded = false
    private static var english: [String: String] = [:]
    private static var settingsEnglish: [String: String] = [:]

    /// English text from the original GPUI locale file. The key is the English source string.
    static func text(_ englishKey: String) -> String {
        load()
        return collapse(english[englishKey] ?? englishKey)
    }

    /// English text from the original Settings locale file.
    static func settings(_ key: String) -> String {
        load()
        return collapse(settingsEnglish[key] ?? key)
    }

    static func hiddenProgramsDescription(count: Int) -> String {
        switch count {
        case 0:
            return text("Games hidden in Game Settings > Presentation are listed again. None are hidden.")
        case 1:
            return text("Games hidden in Game Settings > Presentation are listed again. 1 game is hidden.")
        default:
            return text("Games hidden in Game Settings > Presentation are listed again. {0} games are hidden.")
                .replacingOccurrences(of: "{0}", with: "\(count)")
        }
    }

    static func launchExecutableDescription(path: String) -> String {
        let name = URL(fileURLWithPath: path).lastPathComponent
        if name.isEmpty {
            return text("The program MetalSharp starts for this game: Automatically detected.")
        }
        return text("The program MetalSharp starts for this game: {0}.")
            .replacingOccurrences(of: "{0}", with: name)
    }

    private static func load() {
        lock.lock()
        defer { lock.unlock() }
        if loaded { return }
        loaded = true
        english = readMap(named: "locales/en.json")
        if let root = readObject(named: "settings-locales.json"),
           let en = root["en"] as? [String: String]
        {
            settingsEnglish = en
        }
    }

    private static func readMap(named relative: String) -> [String: String] {
        (readObject(named: relative) as? [String: String]) ?? [:]
    }

    private static func readObject(named relative: String) -> [String: Any]? {
        for url in candidateURLs(relative) {
            guard let data = try? Data(contentsOf: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            return json
        }
        return nil
    }

    private static func candidateURLs(_ relative: String) -> [URL] {
        var urls: [URL] = []
        if let resources = Bundle.main.resourceURL {
            urls.append(resources.appendingPathComponent(relative))
        }
        let repo = HostConfig.repoRoot().appendingPathComponent("app-gpui/assets")
        urls.append(repo.appendingPathComponent(relative))
        let packaged = URL(fileURLWithPath: CommandLine.arguments[0])
            .resolvingSymlinksInPath()
            .deletingLastPathComponent()
            .appendingPathComponent("../Resources")
            .standardizedFileURL
        urls.append(packaged.appendingPathComponent(relative))
        return urls
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

struct SettingLabel: View {
    var title: String
    var description: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if !description.isEmpty {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
