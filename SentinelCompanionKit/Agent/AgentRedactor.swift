//
//  AgentRedactor.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation

/// Masks secrets in what an AI agent receives, by name: header names, and keys in JSON bodies, URL query items and
/// fragments, form bodies, log metadata and `key=value`, `key: value` or `"key": "value"` pairs in free text, and
/// the password in a URL.
///
/// A masked value says how long it was, `•••• (redacted, 412 characters)`, so an agent can tell an empty token
/// from a real one. `Authorization` and `Proxy-Authorization` keep their scheme.
struct AgentRedactor {

    static let marker = "••••"

    /// Headers whose value starts with a scheme worth keeping, such as `Bearer`.
    private static let schemeHeaders: Set<String> = ["authorization", "proxy-authorization"]

    private let headerNames: Set<String>
    /// Normalised, see `normalisedKey(_:)`.
    private let keys: Set<String>
    /// Key-value pairs in free text; none when there are no keys.
    private let textPatterns: [NSRegularExpression]

    init(rules: AgentRedactionRules) {
        headerNames = Set(rules.headerNames.map(Self.headerName))
        keys = Set(rules.keys.map(Self.normalisedKey).filter { !$0.isEmpty })
        textPatterns = Self.makeTextPatterns(keys: Array(keys))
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
        for (name, value) in headers where headerNames.contains(Self.headerName(name)) {
            redacted[name] = headerValue(value, name: name)
        }
        return redacted
    }

    private func headerValue(_ value: String, name: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard Self.schemeHeaders.contains(Self.headerName(name)), let space = trimmed.firstIndex(of: " ") else {
            return Self.mask(value)
        }
        let credentials = trimmed[trimmed.index(after: space)...].trimmingCharacters(in: .whitespaces)
        return "\(trimmed[..<space]) \(Self.mask(credentials))"
    }

    private static func headerName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }
}

// MARK: - Text

extension AgentRedactor {

    /// The URL with the password and the values of matching query and fragment items masked; the rest stays as
    /// it was sent.
    func url(_ url: String) -> String {
        let url = Self.mask(Self.userInfoPassword, in: url)
        guard let fragmentStart = url.firstIndex(of: "#") else { return query(url) }
        // A fragment holds either pairs (the OAuth implicit flow) or a route that can have its own query.
        let fragment = String(url[url.index(after: fragmentStart)...])
        let fragmentRedacted = fragment.contains("?") ? query(fragment) : pairs(fragment)
        return query(String(url[..<fragmentStart])) + "#" + fragmentRedacted
    }

    /// The pairs after the first `?` masked.
    private func query(_ text: String) -> String {
        guard let queryStart = text.firstIndex(of: "?") else { return text }
        return String(text[...queryStart]) + pairs(String(text[text.index(after: queryStart)...]))
    }

    /// Free text, such as a log message: only `key=value` and `key: value` pairs, quoted or not, and passwords
    /// in URLs are masked.
    func text(_ text: String) -> String {
        var result = text
        for pattern in textPatterns + [Self.userInfoPassword] {
            result = Self.mask(pattern, in: result)
        }
        return result
    }

    func metadata(_ metadata: [String: String]) -> [String: String] {
        var redacted: [String: String] = [:]
        for (key, value) in metadata {
            redacted[key] = isSecret(key: key) ? Self.mask(value) : text(value)
        }
        return redacted
    }

    /// Compares keys the way they're written in different conventions: `access_token`, `accessToken`,
    /// `access-token` and `ACCESS_TOKEN` are the same key. Whole keys only, so `token` doesn't match `tokenizer`
    /// or `accessToken`.
    private static func normalisedKey(_ key: String) -> String {
        key.trimmingCharacters(in: .whitespaces)
            .lowercased()
            .filter { $0 != "_" && $0 != "-" }
    }

    private func isSecret(key: String) -> Bool {
        keys.contains(Self.normalisedKey(key))
    }

    /// `&`-separated pairs, from a query string, a fragment or a form body. A value ends only at `&`, and a
    /// key matches if it or any part in brackets does, so `user[password]` and `token[]` are masked too.
    private func pairs(_ pairs: String) -> String {
        pairs
            .split(separator: "&", omittingEmptySubsequences: false)
            .map { pair in
                guard let equals = pair.firstIndex(of: "=") else { return String(pair) }
                let key = pair[..<equals]
                let value = String(pair[pair.index(after: equals)...])
                let decodedKey = key.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(key)
                let isSecret = decodedKey
                    .split { $0 == "[" || $0 == "]" }
                    .contains { self.isSecret(key: String($0)) }
                guard isSecret else { return "\(key)=\(text(value))" }
                return value.isEmpty ? String(pair) : "\(key)=\(Self.mask(value))"
            }
            .joined(separator: "&")
    }

    /// Masks the first group of each match that took part in it, from the end, so earlier ranges stay valid.
    private static func mask(_ pattern: NSRegularExpression, in text: String) -> String {
        var result = text
        let matches = pattern.matches(in: result, range: NSRange(result.startIndex..., in: result))
        for match in matches.reversed() {
            let groups = (1..<match.numberOfRanges).map { match.range(at: $0) }
            guard let group = groups.first(where: { $0.location != NSNotFound }),
                  let range = Range(group, in: result),
                  !range.isEmpty
            else { continue }
            result.replaceSubrange(range, with: Self.mask(String(result[range])))
        }
        return result
    }

    /// The password in `scheme://user:password@host`; the password runs to the last `@` before the path.
    private static let userInfoPassword = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9+.\-])[A-Za-z][A-Za-z0-9+.\-]*://[^\s/?#@:]*:([^\s/?#]*)@"#
    )

    private static func makeTextPatterns(keys: [String]) -> [NSRegularExpression] {
        guard !keys.isEmpty else { return [] }
        // Each key with any number of `_` and `-` around and between its characters, longest first, so
        // `access_token` is tried before `token`.
        let alternatives = keys
            .sorted { $0.count > $1.count }
            .map { key in
                let characters = key.map { NSRegularExpression.escapedPattern(for: String($0)) }
                return "[_-]*" + characters.joined(separator: "[_-]*") + "[_-]*"
            }
            .joined(separator: "|")
        let source = [
            // The key has to start a key name (`[`, `"` or `(` may come before it), so `token` doesn't match
            // in `mytoken=` or `accessToken:`.
            #"(?<![\p{L}\p{N}_\-])(?:\#(alternatives))"#,
            // An optional `]` closing `user[password`, brackets such as `token[]`, and a closing quote, escaped
            // or not, as in `"token":` and `{\"token\":`.
            #"\]?(?:\[[^\]\s]*\])*(?:\\?["'])?"#,
            #"[ \t]*[=:][ \t]*"#,
            // Swift prints optionals as `Optional("value")`.
            #"(?:Optional\()?"#,
            // The value: a double-quoted string, an escaped one (`\"value\"`), a single-quoted one, each running
            // to the end if it was cut off, an object or array up to its first closing bracket, or a bare word up
            // to a separator.
            #"(?:"((?:[^"\\]|\\[\s\S]?)*)(?:"|$)"#,
            #"|\\"((?:[^"\\]|\\[^"])*)(?:\\"|$)"#,
            #"|'((?:[^'\\]|\\[\s\S]?)*)(?:'|$)"#,
            #"|(\{[^}]*\}?|\[[^\]]*\]?)"#,
            #"|([^&\s,;"'\)\]}]+))"#
        ].joined()
        return [try! NSRegularExpression(pattern: source, options: [.caseInsensitive])]
    }
}

// MARK: - Bodies

extension AgentRedactor {

    /// A body with secrets masked: JSON by key at any depth, pretty-printed and still valid JSON; a form body
    /// by key; anything else, including JSON the device cut off, as text.
    func body(_ body: String) -> String {
        guard let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let output = try? JSONSerialization.data(
                  withJSONObject: json(object),
                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              )
        else { return Self.isForm(body) ? pairs(body) : text(body) }
        return String(decoding: output, as: UTF8.self)
    }

    private func json(_ value: Any) -> Any {
        switch value {
        case let object as [String: Any]:
            var redacted: [String: Any] = [:]
            for (key, child) in object {
                redacted[key] = isSecret(key: key) ? Self.mask(Self.jsonText(child)) : json(child)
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

    /// Form bodies have no whitespace, as it's encoded, and don't start like JSON, cut off or not.
    private static func isForm(_ body: String) -> Bool {
        guard let first = body.first, !"{[\"".contains(first), body.contains("=") else { return false }
        return !body.contains { $0.isWhitespace }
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
