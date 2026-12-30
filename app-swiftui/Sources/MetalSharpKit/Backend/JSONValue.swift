import Foundation

enum JSON {
    static func object(from data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// The object in a JSON file, or an empty one when the file is missing or unreadable.
    static func object(contentsOf file: URL) -> [String: Any] {
        object(from: (try? Data(contentsOf: file)) ?? Data())
    }

    static func string(_ value: [String: Any], _ key: String) -> String {
        value[key] as? String ?? ""
    }

    static func bool(_ value: [String: Any], _ key: String) -> Bool {
        value[key] as? Bool == true
    }

    static func int(_ value: [String: Any], _ key: String) -> Int {
        (value[key] as? NSNumber)?.intValue ?? 0
    }

    static func double(_ value: [String: Any], _ key: String) -> Double? {
        (value[key] as? NSNumber)?.doubleValue
    }

    static func array(_ value: [String: Any], _ key: String) -> [[String: Any]] {
        (value[key] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
    }

    static func strings(_ value: [String: Any], _ key: String) -> [String] {
        (value[key] as? [Any] ?? []).compactMap { $0 as? String }
    }

    static func queryEscape(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

enum BackendError: LocalizedError, Equatable {
    case invalidRoute
    case timeout
    case transport(String)
    case http(Int, String)
    /// The backend answered and refused the request.
    case rejected(String?)
    case malformedReply

    var errorDescription: String? {
        switch self {
        case .invalidRoute: return "Invalid backend route"
        case .timeout: return "request timeout"
        case .transport(let message): return message
        case .http(let status, let message):
            return message.isEmpty ? "Backend returned HTTP \(status)" : message
        case .rejected(let message): return message ?? "The backend refused the request"
        case .malformedReply: return "The backend sent an unexpected reply"
        }
    }
}

extension Error {
    /// What the backend said went wrong, or `fallback` when it said nothing.
    func message(or fallback: String) -> String {
        switch self as? BackendError {
        case .rejected(let message?): return message
        case .http(let status, let message): return message.isEmpty ? "Backend returned HTTP \(status)" : message
        default: return fallback
        }
    }
}
