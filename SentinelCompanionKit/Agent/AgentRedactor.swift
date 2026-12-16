//
//  AgentRedactor.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation

/// Masks secrets in what an AI agent receives, by name: header names, and keys in JSON bodies, query items,
/// form bodies, log metadata and `key=value` or `"key": "value"` pairs in free text.
///
/// A masked value says how long it was, `•••• (redacted, 412 characters)`, so an agent can tell an empty token
/// from a real one. `Authorization` and `Proxy-Authorization` keep their scheme.
struct AgentRedactor {

    static let marker = "••••"

    /// Headers whose value starts with a scheme worth keeping, such as `Bearer`.
    private static let schemeHeaders: Set<String> = ["authorization", "proxy-authorization"]

    private let headerNames: Set<String>
    private let keys: Set<String>
    /// `key=value` first, then `"key": "value"`; none when there are no keys.
    private let textPatterns: [NSRegularExpression]

    init(rules: AgentRedactionRules) {
        headerNames = Set(rules.headerNames.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        let keys = rules.keys
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
        self.keys = Set(keys)
        textPatterns = Self.makeTextPatterns(keys: keys)
    }

    static func mask(_ value: String) -> String {
        let count = value.count
        return "\(marker) (redacted, \(count) \(count == 1 ? "character" : "characters"))"
    }

    /// Whether `text` holds a masked value, which mustn't be written back as if it were the real one.
    static func containsMask(_ text: String) -> Bool {
        text.contains("\(marker) (redacted, ")
    }
}

// MARK: - Headers

extension AgentRedactor {

    func headers(_ headers: [String: String]) -> [String: String] {
        var redacted = headers
        for (name, value) in headers where headerNames.contains(name.lowercased()) {
            redacted[name] = headerValue(value, name: name)
        }
        return redacted
    }

    private func headerValue(_ value: String, name: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard Self.schemeHeaders.contains(name.lowercased()), let space = trimmed.firstIndex(of: " ") else {
            return Self.mask(value)
        }
        let credentials = trimmed[trimmed.index(after: space)...].trimmingCharacters(in: .whitespaces)
        return "\(trimmed[..<space]) \(Self.mask(credentials))"
    }
}

// MARK: - Text

extension AgentRedactor {

    /// The URL with the values of matching query items masked; the rest stays as it was sent.
    func url(_ url: String) -> String {
        guard let queryStart = url.firstIndex(of: "?") else { return url }
        let query = String(url[url.index(after: queryStart)...])
        return String(url[...queryStart]) + text(query)
    }

    /// Free text, such as a log message: only `key=value` and `"key": "value"` pairs are masked.
    func text(_ text: String) -> String {
        var result = text
        for pattern in textPatterns {
            let matches = pattern.matches(in: result, range: NSRange(result.startIndex..., in: result))
            // From the end, so the ranges of earlier matches stay valid.
            for match in matches.reversed() {
                guard let range = Range(match.range(at: 2), in: result) else { continue }
                result.replaceSubrange(range, with: Self.mask(String(result[range])))
            }
        }
        return result
    }

    func metadata(_ metadata: [String: String]) -> [String: String] {
        var redacted: [String: String] = [:]
        for (key, value) in metadata {
            redacted[key] = keys.contains(key.lowercased()) ? Self.mask(value) : text(value)
        }
        return redacted
    }

    private static func makeTextPatterns(keys: [String]) -> [NSRegularExpression] {
        guard !keys.isEmpty else { return [] }
        // Longest first, so `access_token` is tried before `token`.
        let alternatives = keys
            .sorted { $0.count > $1.count }
            .map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: "|")
        let sources = [
            // The key has to start a word, so `token` doesn't match in `mytoken=`.
            #"(?<![A-Za-z0-9_])(\#(alternatives))=([^&\s,;"']+)"#,
            #""(\#(alternatives))"\s*:\s*"((?:[^"\\]|\\.)*)""#
        ]
        return sources.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }
}

// MARK: - Bodies

extension AgentRedactor {

    /// A body with secrets masked: JSON by key at any depth, pretty-printed and still valid JSON; anything
    /// else, including JSON the device cut off, as text.
    func body(_ body: String) -> String {
        guard let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let output = try? JSONSerialization.data(
                  withJSONObject: json(object),
                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              )
        else { return text(body) }
        return String(decoding: output, as: UTF8.self)
    }

    private func json(_ value: Any) -> Any {
        switch value {
        case let object as [String: Any]:
            var redacted: [String: Any] = [:]
            for (key, child) in object {
                redacted[key] = keys.contains(key.lowercased()) ? Self.mask(Self.jsonText(child)) : json(child)
            }
            return redacted
        case let array as [Any]:
            return array.map(json)
        case let string as String:
            return text(string)
        default:
            return value
        }
    }

    /// A JSON value as the text it stands for: a string as it is, anything else as JSON.
    private static func jsonText(_ value: Any) -> String {
        if let string = value as? String {
            return string
        }
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]) else {
            return "\(value)"
        }
        return String(decoding: data, as: UTF8.self)
    }
}
