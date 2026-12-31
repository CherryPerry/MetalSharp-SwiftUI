import Foundation

struct UIState: Codable, Equatable {
    var hidden: Set<String> = []
    var showHidden = false
    var selectedId: String? = nil

    static func path(home: URL) -> URL {
        home.appending(path: "swiftui-ui-state.json")
    }

    static func load(home: URL) -> UIState {
        guard let data = try? Data(contentsOf: path(home: home)),
              let state = try? JSONDecoder().decode(UIState.self, from: data)
        else { return UIState() }
        return state
    }

    func save(home: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: Self.path(home: home), options: .atomic)
    }
}
