import Foundation

/// Any JSON value: the input of an agent command.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

/// An agent command's named inputs, with typed getters that explain bad input.
public struct Input: Sendable {
    public var values: [String: JSONValue]

    public init(_ values: [String: JSONValue] = [:]) {
        self.values = values
    }

    public init(json: String) throws {
        let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { self.init(); return }
        guard let data = trimmed.data(using: .utf8),
              case .object(let o)? = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            throw PanelerError(.badInput, "The input must be a JSON object.")
        }
        self.init(o)
    }

    public func has(_ key: String) -> Bool {
        if case .null? = values[key] { return false }
        return values[key] != nil
    }

    public func string(_ key: String) throws -> String? {
        switch values[key] {
        case nil, .null?: return nil
        case .string(let s)?: return s
        case .number(let n)?: return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .bool(let b)?: return String(b)
        default: throw PanelerError(.badInput, "\(key) must be text.")
        }
    }

    /// A list of text: a JSON array, or one string split on commas.
    public func stringList(_ key: String) throws -> [String] {
        switch values[key] {
        case nil, .null?: return []
        case .array(let a)?:
            return try a.map {
                guard case .string(let s) = $0 else { throw PanelerError(.badInput, "\(key) must be a list of text.") }
                return s
            }
        case .string(let s)?:
            return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        default: throw PanelerError(.badInput, "\(key) must be a list of text.")
        }
    }

    public func requireString(_ key: String) throws -> String {
        guard let s = try string(key), !s.isEmpty else { throw PanelerError(.badInput, "\(key) is required.") }
        return s
    }

    public func double(_ key: String) throws -> Double? {
        switch values[key] {
        case nil, .null?: return nil
        case .number(let n)? where n.isFinite: return n
        case .string(let s)?:
            guard let n = Double(s), n.isFinite else { throw PanelerError(.badInput, "\(key) must be a number, not \"\(s)\".") }
            return n
        default: throw PanelerError(.badInput, "\(key) must be a number.")
        }
    }

    public func requireDouble(_ key: String) throws -> Double {
        guard let n = try double(key) else { throw PanelerError(.badInput, "\(key) is required.") }
        return n
    }

    public func int(_ key: String) throws -> Int? {
        guard let d = try double(key) else { return nil }
        guard d == d.rounded(), abs(d) < 1e15 else { throw PanelerError(.badInput, "\(key) must be a whole number.") }
        return Int(d)
    }

    public func bool(_ key: String) throws -> Bool? {
        switch values[key] {
        case nil, .null?: return nil
        case .bool(let b)?: return b
        case .string(let s)?:
            switch s.lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: throw PanelerError(.badInput, "\(key) must be true or false.")
            }
        default: throw PanelerError(.badInput, "\(key) must be true or false.")
        }
    }

    public func enumValue<E: RawRepresentable & CaseIterable>(_ key: String, _: E.Type) throws -> E? where E.RawValue == String {
        guard let s = try string(key) else { return nil }
        guard let e = E(rawValue: s) else {
            throw PanelerError(.badInput, "\(key) must be one of: \(E.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        return e
    }
}
