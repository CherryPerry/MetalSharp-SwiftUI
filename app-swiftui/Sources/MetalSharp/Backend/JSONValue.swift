import Foundation

enum BackendError: LocalizedError, Equatable, Sendable {
    case timeout
    case transport(String)
    case http(Int, String)
    /// The backend answered and refused the request.
    case rejected(String?)
    case malformedReply

    var errorDescription: String? {
        switch self {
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

/// A POST body or reply with no fields of its own.
struct EmptyPayload: Codable, Sendable {}

/// Decodes a JSON array, skipping any element that fails to decode.
struct LossyArray<Element: Decodable>: Decodable {
    var elements: [Element]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [Element] = []
        while !container.isAtEnd {
            if let element = try? container.decode(Element.self) {
                decoded.append(element)
            } else {
                _ = try container.decode(AnyDecodable.self)
            }
        }
        elements = decoded
    }
}

extension LossyArray: Sendable where Element: Sendable {}

/// A number that may arrive as an Int or a Double.
struct LenientNumber: Decodable, Sendable {
    var doubleValue: Double
    var intValue: Int { Int(doubleValue) }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Int.self) {
            doubleValue = Double(value)
        } else if let value = try? container.decode(Double.self) {
            doubleValue = value
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected a number")
        }
    }
}

/// The `ok` / `error` / `data` header of a backend reply.
struct EnvelopeHeader: Decodable {
    var ok: Bool?
    var error: String?
    var hasData: Bool

    private enum CodingKeys: String, CodingKey {
        case ok, error, data
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = try? container.decode(Bool.self, forKey: .ok)
        error = try? container.decode(String.self, forKey: .error)
        hasData = (try? container.nestedContainer(keyedBy: JSONCodingKey.self, forKey: .data)) != nil
    }
}

private struct DataEnvelope<T: Decodable>: Decodable {
    var data: T
}

extension BackendClient {
    /// Unwraps a backend reply and decodes `T` from `data` or from the top-level object.
    static func decode<T: Decodable>(_ response: BackendResponse, as type: T.Type = T.self) throws(BackendError) -> T {
        let decoder = JSONDecoder()
        let header: EnvelopeHeader
        do {
            header = try decoder.decode(EnvelopeHeader.self, from: response.body)
        } catch {
            if !(200..<300).contains(response.status) {
                throw .http(response.status, "")
            }
            throw .malformedReply
        }

        let error = header.error ?? ""
        if header.ok == false {
            throw .rejected(error.isEmpty ? nil : error)
        }
        guard (200..<300).contains(response.status) else {
            throw .http(response.status, error)
        }

        do {
            if header.hasData {
                return try decoder.decode(DataEnvelope<T>.self, from: response.body).data
            }
            guard header.ok == true else { throw BackendError.malformedReply }
            return try decoder.decode(T.self, from: response.body)
        } catch let error as BackendError {
            throw error
        } catch {
            throw .malformedReply
        }
    }
}

extension KeyedDecodingContainer {
    func decodeLenientString(forKey key: Key) -> String {
        (try? decode(String.self, forKey: key)) ?? ""
    }

    func decodeLenientBool(forKey key: Key) -> Bool {
        (try? decode(Bool.self, forKey: key)) == true
    }

    func decodeLenientInt(forKey key: Key, default defaultValue: Int = 0) -> Int {
        (try? decode(LenientNumber.self, forKey: key))?.intValue ?? defaultValue
    }

    func decodeLenientDouble(forKey key: Key) -> Double? {
        (try? decode(LenientNumber.self, forKey: key))?.doubleValue
    }

    func decodeLossyArray<T: Decodable>(_ type: T.Type = T.self, forKey key: Key) -> [T] {
        (try? decode(LossyArray<T>.self, forKey: key))?.elements ?? []
    }

    func decodeLossyStrings(forKey key: Key) -> [String] {
        decodeLossyArray(String.self, forKey: key)
    }
}

/// Consumes any JSON value so a failed element decode can still advance an unkeyed container.
private struct AnyDecodable: Decodable {
    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: JSONCodingKey.self) {
            for key in container.allKeys {
                _ = try container.decode(AnyDecodable.self, forKey: key)
            }
            return
        }
        if var container = try? decoder.unkeyedContainer() {
            while !container.isAtEnd {
                _ = try container.decode(AnyDecodable.self)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

struct JSONCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        self.stringValue = "\(intValue)"
        self.intValue = intValue
    }
}
