//
//  AgentRedactor.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation

/// Masks secrets in what an AI agent receives, by name: headers, and keys in JSON bodies, URL query items and
/// fragments, form bodies, log metadata, and pairs, XML elements and multipart parts in free text; and the password
/// in a URL. See `AgentRedactionRules` for how names match.
///
/// A masked value says how long it was, `•••• (redacted, 412 characters)`, so an agent can tell an empty token
/// from a real one. `Authorization` and `Proxy-Authorization` keep their scheme.
struct AgentRedactor {

    static let marker = "••••"

    /// Rules at least this long, normalised, also match keys that end with them.
    static let suffixRuleLength = 5

    /// Headers whose value starts with a scheme worth keeping, such as `Bearer`.
    private static let schemeHeaders: Set<String> = ["authorization", "proxy-authorization"]

    private let headerNames: Set<String>
    /// Normalised rules shorter than `suffixRuleLength`, which match whole keys only.
    private let exactKeys: Set<String>
    /// Normalised rules that match keys ending with them.
    private let suffixKeys: [String]

    init(rules: AgentRedactionRules) {
        headerNames = Set(rules.headerNames.map(Self.headerName).filter { !$0.isEmpty })
        let keys = Set(rules.keys.map(Self.normalisedKey).filter { !$0.isEmpty })
        exactKeys = keys.filter { $0.count < Self.suffixRuleLength }
        suffixKeys = keys.filter { $0.count >= Self.suffixRuleLength }.sorted()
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

// MARK: - Names

extension AgentRedactor {

    /// Compares keys the way they're written in different conventions: `access_token`, `accessToken`,
    /// `access-token`, `ACCESS_TOKEN` and `Access Token` are the same key.
    private static func normalisedKey(_ key: String) -> String {
        key.lowercased().filter { $0 != "_" && $0 != "-" && !$0.isWhitespace }
    }

    private static func headerName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    private func isSecret(key: String) -> Bool {
        let key = Self.normalisedKey(key)
        return exactKeys.contains(key) || suffixKeys.contains { key.hasSuffix($0) }
    }

    private func isSecret(header name: String) -> Bool {
        headerNames.contains(Self.headerName(name)) || isSecret(key: name)
    }
}

// MARK: - Headers

extension AgentRedactor {

    /// Listed headers and those named like a key are masked; any other header's value is masked as a URL or as
    /// text, so a `Location` or `Referer` doesn't give a token away.
    func headers(_ headers: [String: String]) -> [String: String] {
        var redacted: [String: String] = [:]
        for (name, value) in headers {
            if isSecret(header: name) {
                redacted[name] = Self.mask(value, header: name)
            } else {
                redacted[name] = Self.isURL(value) ? url(value) : text(value)
            }
        }
        return redacted
    }

    private static func mask(_ value: String, header name: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard schemeHeaders.contains(headerName(name)), let space = trimmed.firstIndex(of: " ") else {
            return mask(value)
        }
        let credentials = trimmed[trimmed.index(after: space)...].trimmingCharacters(in: .whitespaces)
        return "\(trimmed[..<space]) \(mask(credentials))"
    }

    private static func isURL(_ value: String) -> Bool {
        guard let separator = value.range(of: "://") else { return value.hasPrefix("/") }
        let scheme = value[..<separator.lowerBound]
        return scheme.first?.isLetter == true && scheme.allSatisfy { $0.isLetter || $0.isNumber || "+.-".contains($0) }
    }
}

// MARK: - URLs

extension AgentRedactor {

    /// The URL with the password and the values of matching query and fragment items masked; the rest stays as
    /// it was sent.
    func url(_ url: String) -> String {
        let url = Self.replacing(Self.userInfoPassword, in: url) { match, source in
            Self.masked(match.range(at: 1), in: source)
        }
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

    /// The password in a URL that starts with `scheme://user:password@`; it runs to the last `@` before the path.
    private static let userInfoPassword = try! NSRegularExpression(
        pattern: #"^[A-Za-z][A-Za-z0-9+.\-]*://[^\s/?#@:]*:([^\s/?#]*)@"#
    )
}

// MARK: - Text

extension AgentRedactor {

    /// Free text, such as a log message. Masked are: values of XML elements and multipart parts named by a key,
    /// URLs as by `url(_:)`, and values after a key or header name and `=`, `:` or `=>`, quoted or not.
    func text(_ text: String) -> String {
        // Every pattern needs one of these, and most strings, such as JSON values, have none.
        guard text.utf8.contains(where: CodeUnit.textSeparators.contains) else { return text }
        // Whole elements and parts first, so a pair inside one isn't masked on its own and then again.
        var result = Self.replacing(Self.element, in: text) { match, source in
            let name = source.substring(with: match.range(at: 1))
            let localName = name.split(separator: ":").last.map(String.init) ?? name
            return isSecret(key: localName) ? Self.masked(match.range(at: 2), in: source) : nil
        }
        result = Self.replacing(Self.multipartPart, in: result) { match, source in
            isSecret(key: source.substring(with: match.range(at: 1))) ? Self.masked(match.range(at: 2), in: source) : nil
        }
        result = Self.replacing(Self.urlInText, in: result) { match, source in
            let original = source.substring(with: match.range)
            let redacted = url(original)
            return redacted == original ? nil : (match.range, redacted)
        }
        return Self.replacing(Self.pairKey, in: result) { match, source in
            let key = source.substring(with: match.range(at: 1))
            let brackets = source.substring(with: match.range(at: 2))
            let segments = [key] + brackets.split { $0 == "[" || $0 == "]" }.map(String.init)
            let header = headerNames.contains(Self.headerName(key)) ? key : nil
            guard header != nil || segments.contains(where: isSecret(key:)),
                  let range = Self.valueRange(in: source, at: NSMaxRange(match.range), toEndOfLine: header != nil)
            else { return nil }
            let value = source.substring(with: range)
            guard !value.hasPrefix(Self.marker) else { return nil }
            return (range, header.map { Self.mask(value, header: $0) } ?? Self.mask(value))
        }
    }

    func metadata(_ metadata: [String: String]) -> [String: String] {
        var redacted: [String: String] = [:]
        for (key, value) in metadata {
            redacted[key] = isSecret(key: key) ? Self.mask(value) : text(value)
        }
        return redacted
    }

    // Possessive quantifiers and a lookbehind keep these linear: each starts only at a word start and never
    // backtracks into what it has read.

    /// A key or header name, any brackets after it (`token[]`, `user[password]`), a closing quote, escaped or not,
    /// and `=`, `:` or `=>` with any whitespace around; not `==` or `::`. The value is read by `valueRange`.
    private static let pairKey = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_\-])([\p{L}\p{N}_\-]++)\]?((?:\[[^\[\]\s]*+\])*+)(?:\\?["'])?\s*+(?:=>|=(?!=)|:(?!:))\s*+"#
    )

    /// A URL with a scheme, up to whitespace, a quote or an angle bracket.
    private static let urlInText = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}+.\-])[A-Za-z][A-Za-z0-9+.\-]*+://[^\s"'<>]++"#
    )

    /// An XML element's name and its text up to the next tag; not a self-closing one.
    private static let element = try! NSRegularExpression(
        pattern: #"<([\p{L}\p{N}_\-.:]++)(?:\s[^<>]*+)?(?<!/)>([^<]*+)"#
    )

    /// A multipart part's name and the first line of its body, after its headers and a blank line.
    private static let multipartPart = try! NSRegularExpression(
        pattern: #"\bname="([^"\r\n]*+)"[^\r\n]*+(?:\r?\n[^\r\n]++)*+\r?\n\r?\n([^\r\n]*+)"#
    )

    /// The range to mask of the value starting at `start`: inside quotes, plain or escaped (`\"value\"`), to the
    /// end if the closing quote was cut off; a whole object or array; or a bare word, or the rest of the line for
    /// a header. Swift's `Optional(…)` around the value is skipped.
    private static func valueRange(in source: NSString, at start: Int, toEndOfLine: Bool) -> NSRange? {
        let length = source.length
        var start = start
        let optional = "Optional("
        if source.length - start >= optional.utf16.count,
           source.substring(with: NSRange(location: start, length: optional.utf16.count)) == optional {
            start += optional.utf16.count
        }
        guard start < length else { return nil }
        let first = source.character(at: start)
        let range: NSRange
        switch first {
        case CodeUnit.doubleQuote, CodeUnit.singleQuote:
            let end = endOfString(in: source, from: start + 1, quote: first)
            range = NSRange(location: start + 1, length: end - start - 1)
        case CodeUnit.backslash where start + 1 < length && source.character(at: start + 1) == CodeUnit.doubleQuote:
            var end = start + 2
            while end < length {
                if source.character(at: end) == CodeUnit.backslash {
                    if end + 1 < length, source.character(at: end + 1) == CodeUnit.doubleQuote { break }
                    end += 1
                }
                end += 1
            }
            end = min(end, length)
            range = NSRange(location: start + 2, length: end - start - 2)
        case CodeUnit.openBrace, CodeUnit.openBracket:
            range = NSRange(location: start, length: endOfBrackets(in: source, from: start) - start)
        default:
            let terminators = toEndOfLine ? CodeUnit.lineBreaks : CodeUnit.bareValueTerminators
            var end = start
            while end < length, !terminators.contains(source.character(at: end)) {
                end += 1
            }
            range = NSRange(location: start, length: end - start)
        }
        return range.length > 0 ? range : nil
    }

    /// The index of the closing quote, or the end of the text.
    private static func endOfString(in source: NSString, from start: Int, quote: unichar) -> Int {
        var index = start
        while index < source.length {
            let character = source.character(at: index)
            if character == quote {
                return index
            }
            index += character == CodeUnit.backslash ? 2 : 1
        }
        return source.length
    }

    /// The index after the bracket that closes the one at `start`, skipping strings; the end of the text if
    /// it was cut off.
    private static func endOfBrackets(in source: NSString, from start: Int) -> Int {
        var depth = 0
        var index = start
        while index < source.length {
            switch source.character(at: index) {
            case CodeUnit.doubleQuote:
                index = endOfString(in: source, from: index + 1, quote: CodeUnit.doubleQuote)
            case CodeUnit.backslash:
                index += 1
            case CodeUnit.openBrace, CodeUnit.openBracket:
                depth += 1
            case CodeUnit.closeBrace, CodeUnit.closeBracket:
                depth -= 1
                if depth == 0 {
                    return index + 1
                }
            default:
                break
            }
            index += 1
        }
        return source.length
    }

    private static func masked(_ range: NSRange, in source: NSString) -> (range: NSRange, text: String)? {
        guard range.location != NSNotFound, range.length > 0 else { return nil }
        return (range, mask(source.substring(with: range)))
    }

    /// `text` with what `replacement` returns for each match, in one pass. A replacement may reach past its
    /// match; matches starting inside an earlier replacement are skipped.
    private static func replacing(
        _ pattern: NSRegularExpression,
        in text: String,
        with replacement: (NSTextCheckingResult, NSString) -> (range: NSRange, text: String)?
    ) -> String {
        let source = text as NSString
        let result = NSMutableString()
        var copied = 0
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            guard match.range.location >= copied,
                  let (range, masked) = replacement(match, source),
                  range.location >= copied
            else { continue }
            result.append(source.substring(with: NSRange(location: copied, length: range.location - copied)))
            result.append(masked)
            copied = NSMaxRange(range)
        }
        guard copied > 0 else { return text }
        result.append(source.substring(from: copied))
        return result as String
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

// MARK: - Characters

/// Code units the text patterns and the value scanner look for.
private enum CodeUnit {

    static let doubleQuote = unichar(UInt8(ascii: "\""))
    static let singleQuote = unichar(UInt8(ascii: "'"))
    static let backslash = unichar(UInt8(ascii: "\\"))
    static let openBrace = unichar(UInt8(ascii: "{"))
    static let closeBrace = unichar(UInt8(ascii: "}"))
    static let openBracket = unichar(UInt8(ascii: "["))
    static let closeBracket = unichar(UInt8(ascii: "]"))
    static let lineBreaks: Set<unichar> = [unichar(UInt8(ascii: "\r")), unichar(UInt8(ascii: "\n"))]
    /// Where a bare value ends in free text: whitespace and `& , ; " ' ) ] }`.
    static let bareValueTerminators: Set<unichar> = Set(" \t\r\n&,;\"')]}".utf16)
    /// UTF-8 bytes every text pattern needs one of.
    static let textSeparators: Set<UInt8> = Set("=:<".utf8)
}
