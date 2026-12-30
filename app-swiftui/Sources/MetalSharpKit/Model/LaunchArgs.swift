import Foundation

/// Launch arguments typed on one line: split at spaces, with "double quotes" around an argument that has spaces.
enum LaunchArgs {
    static func parse(_ line: String) -> [String] {
        var args: [String] = []
        var current = ""
        var quoted = false
        var started = false
        for character in line {
            if character == "\"" {
                quoted.toggle()
                started = true
            } else if character.isWhitespace && !quoted {
                if started {
                    args.append(current)
                    current = ""
                    started = false
                }
            } else {
                current.append(character)
                started = true
            }
        }
        if started { args.append(current) }
        return args
    }

    static func format(_ args: [String]) -> String {
        args.map { $0.isEmpty || $0.contains(where: \.isWhitespace) ? "\"\($0)\"" : $0 }.joined(separator: " ")
    }
}
