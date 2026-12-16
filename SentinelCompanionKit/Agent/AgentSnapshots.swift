//
//  AgentSnapshots.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation

// What the facade hands the MCP tools: plain values, already redacted, safe to send across actors and to encode
// as the tools' JSON answers.

// MARK: - Device

/// The open device, as an agent sees it.
public struct AgentDeviceSnapshot: Encodable, Equatable, Sendable {
    public let appName: String
    public let appVersion: String
    public let bundleID: String
    public let deviceName: String
    public let systemVersion: String
    public let isConnected: Bool
    /// `connected`, `waiting for pairing`, or `disconnected:` and the reason.
    public let connection: String
    /// `off`, `all` or `selected`.
    public let sharingMode: String
    public let requestCount: Int
    public let sharedRequestCount: Int
    public let logMessageCount: Int
    public let sharedLogMessageCount: Int
    /// Requests and messages the device left out because the connection fell behind.
    public let droppedEventCount: Int
    public let isPaused: Bool
    public let isMockingEnabled: Bool
}

// MARK: - Lists

/// A page of a list, newest first.
public struct AgentPage<Item: Encodable & Equatable & Sendable>: Encodable, Equatable, Sendable {
    public let items: [Item]
    /// How many more entries match than were returned.
    public let more: Int
}

// MARK: - Requests

public struct AgentRequestSummary: Encodable, Equatable, Sendable {
    public let id: String
    public let time: String
    public let method: String
    public let url: String
    public let status: Int?
    public let error: String?
    public let durationMs: Int?
    public let responseSize: Int?
    /// The mock that answered, if one did.
    public let mock: String?
    public let isInFlight: Bool
}

public struct AgentRequestDetail: Encodable, Equatable, Sendable {
    public let id: String
    public let time: String
    public let method: String
    public let url: String
    public let status: Int?
    public let error: String?
    public let durationMs: Int?
    public let mock: String?
    public let requestHeaders: [String: String]
    public let responseHeaders: [String: String]
    public let requestBody: AgentBodyInfo?
    public let responseBody: AgentBodyInfo?
    /// The request as a `curl` command, without its body.
    public let curl: String
}

/// What a body is, without the body.
public struct AgentBodyInfo: Encodable, Equatable, Sendable {
    public let size: Int
    public let contentType: String?
    public let isText: Bool
    /// The device sends at most 1 MB of a body.
    public let isCutOffOnDevice: Bool
}

public enum AgentBodyPart: String, CaseIterable, Sendable {
    case request
    case response
}

public struct AgentBody: Encodable, Equatable, Sendable {
    public let requestID: String
    public let part: String
    public let contentType: String?
    public let size: Int
    /// The body as text, JSON pretty-printed; `nil` for a binary or missing body, which ``note`` describes.
    public let text: String?
    public let isCutOff: Bool
    public let note: String?
}

// MARK: - Log messages

public struct AgentLogSummary: Encodable, Equatable, Sendable {
    public let id: String
    public let time: String
    public let level: String
    public let label: String
    /// The first 300 characters.
    public let text: String
    public let isLonger: Bool
}

public struct AgentLogDetail: Encodable, Equatable, Sendable {
    public let id: String
    public let time: String
    public let level: String
    public let label: String
    public let text: String
    /// The device sends at most 64 KB of a message.
    public let isCutOffOnDevice: Bool
    public let metadata: [String: String]
    public let file: String
    public let line: Int
    public let function: String
}

// MARK: - Mocks

public struct AgentMockList: Encodable, Equatable, Sendable {
    public let isMockingEnabled: Bool
    /// The device's own mocks first, then those defined in the app's code.
    public let mocks: [AgentMockSummary]
}

public struct AgentMockSummary: Encodable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let group: String?
    public let isEnabled: Bool
    /// `ANY` or an HTTP method.
    public let method: String
    /// `wildcard` or `regex`.
    public let matchKind: String
    public let urlPattern: String
    /// The status code, or `network error` and its name.
    public let response: String
    public let delay: Double
    /// `false` for mocks defined in the app's code, which can only be switched on or off.
    public let isEditable: Bool
    public let warning: String?
}

public struct AgentMockDetail: Encodable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let description: String
    public let group: String?
    public let isEnabled: Bool
    public let isEditable: Bool
    public let method: String
    public let matchKind: String
    public let urlPattern: String
    public let statusCode: Int?
    public let headers: [String: String]?
    public let body: String?
    public let networkError: String?
    public let delay: Double
    public let warning: String?
}

// MARK: - Queries

/// The filters of `list_requests`. `nil` leaves a filter out.
public struct AgentRequestQuery: Sendable {
    public var method: String?
    public var host: String?
    public var pathContains: String?
    /// A code such as `404`, or a range such as `400-499`.
    public var status: String?
    public var errorsOnly = false
    public var mockedOnly = false
    public var search: String?
    /// An ISO 8601 time, or the ID of a request to start after.
    public var since: String?
    public var limit: Int?

    public init() {}
}

/// The filters of `list_log_messages`. `nil` leaves a filter out.
public struct AgentLogQuery: Sendable {
    public var minLevel: String?
    public var label: String?
    public var search: String?
    /// An ISO 8601 time, or the ID of a message to start after.
    public var since: String?
    public var limit: Int?

    public init() {}
}

/// The fields of a mock an agent gives. `nil` keeps the current value, or the default for a new mock.
public struct AgentMockFields: Equatable, Sendable {
    public var name: String?
    public var group: String?
    /// `ANY` or an HTTP method.
    public var method: String?
    /// `wildcard` or `regex`.
    public var matchKind: String?
    public var urlPattern: String?
    public var statusCode: Int?
    public var headers: [String: String]?
    public var body: String?
    /// A name from `APIMock.NetworkError`, in place of a status code.
    public var networkError: String?
    public var delay: Double?
    public var enabled: Bool?

    public init() {}
}

#endif
