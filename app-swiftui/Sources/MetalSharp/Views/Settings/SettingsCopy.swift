import Foundation
import SwiftUI

enum SettingsCopy {
    private static let settingsEnglish = readSettingsEnglish()

    /// English source text. This launcher is English-only, so the key is the displayed string.
    static func text(_ englishKey: String) -> String {
        collapse(englishKey)
    }

    /// English text from the original Settings locale file.
    static func settings(_ key: String) -> String {
        collapse(settingsEnglish[key] ?? key)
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

    private static func readSettingsEnglish() -> [String: String] {
        for url in candidateURLs("settings-locales.json") {
            guard let data = try? Data(contentsOf: url), !data.isEmpty,
                  let value = try? JSONDecoder().decode([String: [String: String]].self, from: data)
            else { continue }
            return value["en"] ?? [:]
        }
        return [:]
    }

    private static func candidateURLs(_ relative: String) -> [URL] {
        [Bundle.main.resourceURL, HostConfig.repoRoot.appending(path: "app-gpui/assets")]
            .compactMap { $0?.appending(path: relative) }
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// A control's label in a grouped `Form`, which styles the second text as a subtitle.
struct SettingLabel: View {
    var title: String
    var description: String

    var body: some View {
        Text(title)
        Text(description)
    }
}
