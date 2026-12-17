//
//  AgentMockValues.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation
import Sentinel

/// A mock's fields as plain values, to apply an agent's changes to and check before the mock is sent.
struct AgentMockValues {

    var name: String
    var description: String
    var group: String?
    var method: APIMock.HTTPMethod?
    var matchKind: APIMock.URLPattern.Kind
    var pattern: String
    var response: APIMock.Response
    var delay: TimeInterval

    /// A new mock: any method, a wildcard pattern, 200 with no body.
    static let blank = AgentMockValues(
        name: "",
        description: "",
        group: nil,
        method: nil,
        matchKind: APIMock.URLPattern.Kind.wildcard,
        pattern: "",
        response: APIMock.Response.http(statusCode: 200, headers: [:], body: APIMock.Body.json("")),
        delay: 0
    )
}

// MARK: - Starting points

extension AgentMockValues {

    init(mock: APIMock) {
        name = mock.name
        description = mock.description
        group = mock.group
        method = mock.method
        matchKind = mock.url.kind
        pattern = mock.url.pattern
        response = mock.response
        delay = mock.delay
    }

    /// What *Mock This Response* would start from.
    init(draft: APIMockDraft) {
        name = draft.name
        description = ""
        group = nil
        method = draft.method
        matchKind = draft.matchKind
        pattern = draft.pattern
        switch draft.responseKind {
        case .http:
            response = APIMock.Response.http(
                statusCode: Int(draft.statusCode) ?? 200,
                headers: draft.headers,
                body: APIMock.Body.json(draft.body)
            )
        case .networkError:
            response = APIMock.Response.networkError(APIMock.NetworkError.notConnectedToInternet)
        }
        delay = 0
    }
}

// MARK: - Changes

extension AgentMockValues {

    /// Applies the fields the agent gave, so that an agent can't overwrite a real secret with the mask it was
    /// shown. A pattern or body sent back exactly as it was shown, masks and all, keeps its current value, and
    /// one holding a mask with anything else changed is refused. A header whose value holds a mask keeps the
    /// current value of the header with that name.
    mutating func apply(_ fields: AgentMockFields, redactor: AgentRedactor) throws {
        if let name = fields.name {
            self.name = name
        }
        if let group = fields.group {
            self.group = APIMock.groupName(from: group)
        }
        if let method = fields.method {
            self.method = try Self.method(named: method)
        }
        if let kind = fields.matchKind {
            guard let matchKind = APIMock.URLPattern.Kind(rawValue: kind.lowercased()) else {
                throw AgentAccessError.invalidArgument("match_kind", "Expected wildcard or regex.")
            }
            self.matchKind = matchKind
        }
        if let pattern = fields.urlPattern, !AgentRedactor.containsMask(pattern) {
            self.pattern = pattern
        } else if let pattern = fields.urlPattern, pattern != redactor.url(self.pattern) {
            throw AgentAccessError.invalidArgument(
                "url_pattern",
                "The pattern holds a masked value; leave url_pattern out to keep the current one, or send it without masks."
            )
        }
        try applyResponse(fields, redactor: redactor)
        if let delay = fields.delay {
            guard (0...APIMock.maximumDelay).contains(delay) else {
                throw AgentAccessError.invalidArgument("delay", "Expected seconds from 0 to \(Int(APIMock.maximumDelay)).")
            }
            self.delay = delay
        }
    }

    /// The mock to send, checked as the editor checks it before saving.
    func makeMock(id: String) throws -> APIMock {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw AgentAccessError.invalidArgument("name", "A mock needs a name.")
        }
        let url = APIMock.URLPattern(kind: matchKind, pattern: pattern)
        if let error = url.validationError {
            throw AgentAccessError.invalidArgument("url_pattern", error)
        }
        var response = response
        if case .http(let statusCode, let headers, .json(let body)) = response {
            // A status can also come from the request a mock is made from.
            guard Self.statusCodes.contains(statusCode) else { throw Self.invalidStatusCode }
            response = APIMock.Response.http(
                statusCode: statusCode,
                headers: headers,
                body: APIMock.Body.json(JSONFormatter.repairingQuotes(in: body))
            )
        }
        return APIMock(
            id: id,
            name: name,
            description: description,
            group: group,
            method: method,
            url: url,
            response: response,
            delay: delay
        )
    }

    private static let statusCodes = 100...599
    private static let invalidStatusCode = AgentAccessError.invalidArgument(
        "status_code",
        "Expected a status code from 100 to 599."
    )

    private mutating func applyResponse(_ fields: AgentMockFields, redactor: AgentRedactor) throws {
        if fields.networkError != nil, fields.statusCode != nil {
            throw AgentAccessError.invalidArgument("network_error", "Give either status_code or network_error, not both.")
        }
        if let name = fields.networkError {
            guard let error = APIMock.NetworkError(rawValue: name) else {
                let names = APIMock.NetworkError.allCases.map(\.rawValue).joined(separator: ", ")
                throw AgentAccessError.invalidArgument("network_error", "Expected one of \(names).")
            }
            response = APIMock.Response.networkError(error)
            return
        }
        guard fields.statusCode != nil || fields.headers != nil || fields.body != nil else { return }
        var statusCode = 200
        var headers: [String: String] = [:]
        var body = ""
        if case .http(let currentStatus, let currentHeaders, let currentBody) = response {
            statusCode = currentStatus
            headers = currentHeaders
            if case .json(let text) = currentBody {
                body = text
            }
        }
        if let newStatus = fields.statusCode {
            guard Self.statusCodes.contains(newStatus) else { throw Self.invalidStatusCode }
            statusCode = newStatus
        }
        if let newHeaders = fields.headers {
            headers = try Self.headers(newHeaders, keeping: headers)
        }
        // Compared whole, never merged key by key: which masked value is which can't be told for sure.
        if let newBody = fields.body, !AgentRedactor.containsMask(newBody) {
            body = newBody
        } else if let newBody = fields.body, newBody != redactor.body(body) {
            throw AgentAccessError.invalidArgument(
                "body",
                "The body holds a masked value; leave body out to keep the current one, or send it without masks."
            )
        }
        response = APIMock.Response.http(
            statusCode: statusCode,
            headers: headers,
            body: APIMock.Body.json(body)
        )
    }

    private static func method(named name: String) throws -> APIMock.HTTPMethod? {
        let name = name.uppercased()
        if name == "ANY" {
            return nil
        }
        guard let method = APIMock.HTTPMethod(rawValue: name) else {
            let names = APIMock.HTTPMethod.allCases.map(\.rawValue).joined(separator: ", ")
            throw AgentAccessError.invalidArgument("method", "Expected ANY or one of \(names).")
        }
        return method
    }

    /// The new headers, with a masked value replaced by the current one of the same name.
    private static func headers(_ new: [String: String], keeping current: [String: String]) throws -> [String: String] {
        var headers: [String: String] = [:]
        for (name, value) in new {
            guard AgentRedactor.containsMask(value) else {
                headers[name] = value
                continue
            }
            guard let kept = current.first(where: { $0.key.caseInsensitiveCompare(name) == .orderedSame })?.value else {
                throw AgentAccessError.invalidArgument("headers", "\(name) holds a masked value, which can't be saved.")
            }
            headers[name] = kept
        }
        return headers
    }
}

#endif
