//
//  CompanionAgentAccess.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation
import Sentinel
import SentinelRemote

/// What an AI agent can read and change through the app's MCP server: the captured traffic of the device open
/// in the window, and its API mocks.
///
/// It applies the sharing mode and masks secrets before anything leaves it; there is no way to the device's data
/// that skips either. Only ``requestBody(id:part:maxBytes:)`` returns a body.
@MainActor
public final class CompanionAgentAccess {

    static let defaultLimit = 50
    static let maximumLimit = 200
    static let summaryLength = 300

    let settings: AgentAccessSettings
    private let openDevice: () -> RemoteDevice?

    /// Access to the device open in Sentinel Companion's window.
    public convenience init(settings: AgentAccessSettings) {
        self.init(settings: settings) { CompanionWindowModel.shared.openDevice }
    }

    init(settings: AgentAccessSettings, openDevice: @escaping () -> RemoteDevice?) {
        self.settings = settings
        self.openDevice = openDevice
    }
}

// MARK: - Device

public extension CompanionAgentAccess {

    func device() throws -> AgentDeviceSnapshot {
        let device = try currentDevice()
        return AgentDeviceSnapshot(
            appName: device.info.appName,
            appVersion: device.info.appVersion,
            bundleID: device.info.bundleID,
            deviceName: device.info.deviceName,
            systemVersion: device.info.systemVersion,
            isConnected: device.state == .connected,
            connection: Self.connectionText(device.state),
            sharingMode: settings.mode.rawValue,
            requestCount: device.timeline.items.count + device.timeline.pendingItems.count,
            sharedRequestCount: sharedRequests(of: device).count,
            logMessageCount: device.logs.items.count + device.logs.pendingItems.count,
            sharedLogMessageCount: sharedMessages(of: device).count,
            droppedEventCount: device.droppedEventCount,
            isPaused: device.isPaused,
            isMockingEnabled: device.mockStore.isMockingEnabled
        )
    }
}

// MARK: - Requests

public extension CompanionAgentAccess {

    func requests(_ query: AgentRequestQuery) throws -> AgentPage<AgentRequestSummary> {
        let device = try currentDevice()
        let redactor = settings.redactor
        var entries = sharedRequests(of: device)
        if let since = query.since {
            entries = try Self.entries(
                entries,
                after: since,
                date: \.createdAt,
                notShared: AgentAccessError.requestNotShared
            )
        }
        let filter = try AgentRequestFilter(query, redactor: redactor)
        let matching = Array(entries.filter(filter.matches).reversed())
        let limit = try Self.limit(query.limit)
        return AgentPage(
            items: matching.prefix(limit).map { summary(of: $0, redactor: redactor) },
            more: max(matching.count - limit, 0)
        )
    }

    func request(id: String) throws -> AgentRequestDetail {
        let entry = try sharedRequest(id, of: currentDevice())
        let redactor = settings.redactor
        return AgentRequestDetail(
            id: entry.id.uuidString,
            time: AgentTime.string(from: entry.createdAt),
            method: entry.method.uppercased(),
            url: redactor.url(entry.url),
            status: entry.statusCode,
            error: entry.errorDescription.map(redactor.text),
            durationMs: Self.milliseconds(entry.duration),
            mock: Self.mockName(of: entry),
            requestHeaders: redactor.headers(entry.requestHeaders),
            responseHeaders: redactor.headers(entry.responseHeaders),
            requestBody: Self.bodyInfo(entry.requestBody, headers: entry.requestHeaders),
            responseBody: Self.bodyInfo(entry.responseBody, headers: entry.responseHeaders),
            curl: Self.curl(for: entry, redactor: redactor)
        )
    }

    /// One body, masked, cut off at `maxBytes` (16 KB when `nil`, at most the 1 MB the device sends).
    func requestBody(id: String, part: AgentBodyPart, maxBytes: Int?) throws -> AgentBody {
        let entry = try sharedRequest(id, of: currentDevice())
        let limit = try AgentRequestBodyLimit.bytes(maxBytes)
        let body: RemoteNetworkEntry.Body?
        let headers: [String: String]
        switch part {
        case .request:
            body = entry.requestBody
            headers = entry.requestHeaders
        case .response:
            body = entry.responseBody
            headers = entry.responseHeaders
        }
        let contentType = Self.header("Content-Type", in: headers)
        guard let body, body.size > 0 else {
            return AgentBody(
                requestID: entry.id.uuidString,
                part: part.rawValue,
                contentType: contentType,
                size: 0,
                text: nil,
                isCutOff: false,
                note: "The \(part.rawValue) has no body."
            )
        }
        let size = ByteCountFormatter.string(fromByteCount: Int64(body.size), countStyle: .file)
        guard let text = body.readableText else {
            return AgentBody(
                requestID: entry.id.uuidString,
                part: part.rawValue,
                contentType: contentType,
                size: body.size,
                text: nil,
                isCutOff: false,
                note: "\(contentType ?? "Binary data"), \(size)"
            )
        }
        // Masked before it's cut, so a cut can't leave part of a secret behind.
        let (shown, isCutOff) = Self.prefix(settings.redactor.body(text), maxBytes: limit)
        var notes: [String] = []
        if body.isTruncated {
            let sent = ByteCountFormatter.string(fromByteCount: Int64(body.data.count), countStyle: .file)
            notes.append("The device sent only the first \(sent) of \(size).")
        }
        if isCutOff, limit < AgentRequestBodyLimit.maximumBytes {
            notes.append("Cut off at \(limit) bytes. Ask again with a larger max_bytes, up to \(AgentRequestBodyLimit.maximumBytes), for more.")
        } else if isCutOff {
            notes.append("Cut off at \(limit) bytes, the most that can be returned.")
        }
        return AgentBody(
            requestID: entry.id.uuidString,
            part: part.rawValue,
            contentType: contentType,
            size: body.size,
            text: shown,
            isCutOff: isCutOff,
            note: notes.isEmpty ? nil : notes.joined(separator: " ")
        )
    }
}

// MARK: - Log messages

public extension CompanionAgentAccess {

    func logMessages(_ query: AgentLogQuery) throws -> AgentPage<AgentLogSummary> {
        let device = try currentDevice()
        let redactor = settings.redactor
        var messages = sharedMessages(of: device)
        if let since = query.since {
            messages = try Self.entries(
                messages,
                after: since,
                date: \.createdAt,
                notShared: AgentAccessError.messageNotShared
            )
        }
        let minimumLevel = try query.minLevel.map(Self.level(named:))
        let label = query.label?.lowercased()
        let search = query.search?.trimmingCharacters(in: .whitespaces)
        let matching = messages.reversed().filter { message in
            if let minimumLevel, message.level < minimumLevel {
                return false
            }
            if let label, message.label.lowercased() != label {
                return false
            }
            if let search, !search.isEmpty {
                // The masked text, so a search can't be used to guess a secret.
                return message.label.range(of: search, options: .caseInsensitive) != nil
                    || redactor.text(message.text).range(of: search, options: .caseInsensitive) != nil
            }
            return true
        }
        let limit = try Self.limit(query.limit)
        return AgentPage(
            items: matching.prefix(limit).map { message in
                let text = redactor.text(message.text)
                return AgentLogSummary(
                    id: message.id.uuidString,
                    time: AgentTime.string(from: message.createdAt),
                    level: message.level.rawValue,
                    label: message.label,
                    text: String(text.prefix(Self.summaryLength)),
                    isLonger: text.count > Self.summaryLength
                )
            },
            more: max(matching.count - limit, 0)
        )
    }

    func logMessage(id: String) throws -> AgentLogDetail {
        let device = try currentDevice()
        guard let uuid = UUID(uuidString: id),
              let message = sharedMessages(of: device).first(where: { $0.id == uuid })
        else { throw AgentAccessError.messageNotShared(id) }
        let redactor = settings.redactor
        return AgentLogDetail(
            id: message.id.uuidString,
            time: AgentTime.string(from: message.createdAt),
            level: message.level.rawValue,
            label: message.label,
            text: redactor.text(message.text),
            isCutOffOnDevice: message.isTruncated,
            metadata: redactor.metadata(message.metadata),
            file: message.file,
            line: message.line,
            function: message.function
        )
    }
}

// MARK: - Sharing

extension CompanionAgentAccess {

    func currentDevice() throws -> RemoteDevice {
        guard settings.mode != .off else { throw AgentAccessError.sharingOff }
        guard let device = openDevice() else { throw AgentAccessError.noDevice }
        return device
    }

    /// The requests the agent may see, oldest first, including those waiting while the view is paused.
    func sharedRequests(of device: RemoteDevice) -> [RemoteNetworkEntry] {
        let entries = (device.timeline.items + device.timeline.pendingItems).compactMap(\.request)
        switch settings.mode {
        case .off:
            return []
        case .all:
            return entries
        case .selected:
            return entries.filter { device.sharedRequestIDs.contains($0.id) }
        }
    }

    func sharedMessages(of device: RemoteDevice) -> [RemoteLogMessage] {
        let messages = device.logs.items + device.logs.pendingItems
        switch settings.mode {
        case .off:
            return []
        case .all:
            return messages
        case .selected:
            return messages.filter { device.sharedMessageIDs.contains($0.id) }
        }
    }

    func sharedRequest(_ id: String, of device: RemoteDevice) throws -> RemoteNetworkEntry {
        guard let uuid = UUID(uuidString: id),
              let entry = sharedRequests(of: device).first(where: { $0.id == uuid })
        else { throw AgentAccessError.requestNotShared(id) }
        return entry
    }
}

// MARK: - Helpers

extension CompanionAgentAccess {

    /// The entries after `since`: the ID of an entry the agent can see, or an ISO 8601 time.
    static func entries<Entry: Identifiable>(
        _ entries: [Entry],
        after since: String,
        date: KeyPath<Entry, Date>,
        notShared: (String) -> AgentAccessError
    ) throws -> [Entry] where Entry.ID == UUID {
        if let id = UUID(uuidString: since) {
            guard let index = entries.firstIndex(where: { $0.id == id }) else { throw notShared(since) }
            return Array(entries[(index + 1)...])
        }
        guard let time = AgentTime.date(from: since) else {
            throw AgentAccessError.invalidArgument("since", "Expected an ISO 8601 time or the ID of an entry.")
        }
        return entries.filter { $0[keyPath: date] > time }
    }

    static func limit(_ limit: Int?) throws -> Int {
        guard let limit else { return defaultLimit }
        guard limit > 0 else {
            throw AgentAccessError.invalidArgument("limit", "Expected a number from 1 to \(maximumLimit).")
        }
        return min(limit, maximumLimit)
    }

    static func level(named name: String) throws -> RemoteLogMessage.Level {
        guard let level = RemoteLogMessage.Level(rawValue: name.lowercased()) else {
            let names = RemoteLogMessage.Level.allCases.map(\.rawValue).joined(separator: ", ")
            throw AgentAccessError.invalidArgument("min_level", "Expected one of \(names).")
        }
        return level
    }

    static func header(_ name: String, in headers: [String: String]) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    static func connectionText(_ state: RemoteDevice.State) -> String {
        switch state {
        case .connected:
            return "connected"
        case .pairing:
            return "waiting for pairing"
        case .disconnected(let message, _):
            return "disconnected: \(message)"
        }
    }

    static func milliseconds(_ duration: TimeInterval?) -> Int? {
        duration.map { Int(($0 * 1000).rounded()) }
    }

    /// The mock that answered: its name from the response, or `mock` when the response doesn't say.
    static func mockName(of entry: RemoteNetworkEntry) -> String? {
        guard entry.isMocked else { return nil }
        return header(APIMockHeader.mockName, in: entry.responseHeaders) ?? "mock"
    }

    static func bodyInfo(_ body: RemoteNetworkEntry.Body?, headers: [String: String]) -> AgentBodyInfo? {
        guard let body, body.size > 0 else { return nil }
        return AgentBodyInfo(
            size: body.size,
            contentType: header("Content-Type", in: headers),
            isText: body.readableText != nil,
            isCutOffOnDevice: body.isTruncated
        )
    }

    /// The `curl` command, masked and without the body, which only `get_request_body` returns.
    static func curl(for entry: RemoteNetworkEntry, redactor: AgentRedactor) -> String {
        var bare = entry
        bare.url = redactor.url(entry.url)
        bare.requestHeaders = redactor.headers(entry.requestHeaders)
        bare.requestBody = nil
        return CurlCommand.make(for: bare)
    }

    /// The longest run of whole characters from the start of `text` within `maxBytes` bytes of UTF-8.
    static func prefix(_ text: String, maxBytes: Int) -> (String, Bool) {
        guard text.utf8.count > maxBytes else { return (text, false) }
        var count = 0
        var end = text.startIndex
        for index in text.indices {
            let length = text[index].utf8.count
            guard count + length <= maxBytes else { break }
            count += length
            end = text.index(after: index)
        }
        return (String(text[..<end]), true)
    }

    func summary(of entry: RemoteNetworkEntry, redactor: AgentRedactor) -> AgentRequestSummary {
        AgentRequestSummary(
            id: entry.id.uuidString,
            time: AgentTime.string(from: entry.createdAt),
            method: entry.method.uppercased(),
            url: redactor.url(entry.url),
            status: entry.statusCode,
            error: entry.errorDescription.map(redactor.text),
            durationMs: Self.milliseconds(entry.duration),
            responseSize: entry.responseBody?.size,
            mock: Self.mockName(of: entry),
            isInFlight: !entry.isCompleted
        )
    }
}

// MARK: - Body limit

/// How much of a body `get_request_body` returns.
enum AgentRequestBodyLimit {

    static let defaultBytes = 16 * 1024
    /// What the device sends of a body.
    static let maximumBytes = RemoteNetworkEntry.maximumBodySize

    static func bytes(_ maxBytes: Int?) throws -> Int {
        guard let maxBytes else { return defaultBytes }
        guard maxBytes > 0 else {
            throw AgentAccessError.invalidArgument("max_bytes", "Expected a number from 1 to \(maximumBytes).")
        }
        return min(maxBytes, maximumBytes)
    }
}

// MARK: - Times

/// Times as agents read and write them: ISO 8601, with milliseconds.
enum AgentTime {

    static func string(from date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    static func date(from string: String) -> Date? {
        if let date = try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
            return date
        }
        return try? Date(string, strategy: Date.ISO8601FormatStyle())
    }
}

// MARK: - Request filter

/// The filters of `list_requests`, checked once and then applied to each request.
struct AgentRequestFilter {

    private let method: String?
    private let host: String?
    private let pathContains: String?
    private let statuses: ClosedRange<Int>?
    private let errorsOnly: Bool
    private let mockedOnly: Bool
    private let search: String?
    private let redactor: AgentRedactor

    init(_ query: AgentRequestQuery, redactor: AgentRedactor) throws {
        method = query.method?.uppercased()
        host = query.host?.lowercased()
        pathContains = query.pathContains
        statuses = try query.status.map(Self.statuses(from:))
        errorsOnly = query.errorsOnly
        mockedOnly = query.mockedOnly
        let search = query.search?.trimmingCharacters(in: .whitespaces)
        self.search = search?.isEmpty == true ? nil : search
        self.redactor = redactor
    }

    func matches(_ entry: RemoteNetworkEntry) -> Bool {
        let components = URLComponents(string: entry.url)
        if let method, entry.method.uppercased() != method {
            return false
        }
        if let host, components?.host?.lowercased() != host {
            return false
        }
        if let pathContains, components?.path.range(of: pathContains, options: .caseInsensitive) == nil {
            return false
        }
        if let statuses, !(entry.statusCode.map(statuses.contains) ?? false) {
            return false
        }
        if errorsOnly, entry.errorDescription == nil, (entry.statusCode ?? 0) < 400 {
            return false
        }
        if mockedOnly, !entry.isMocked {
            return false
        }
        if let search {
            // The masked URL, so a search can't be used to guess a secret.
            let fields = "\(entry.method) \(redactor.url(entry.url))"
            return fields.range(of: search, options: .caseInsensitive) != nil
        }
        return true
    }

    private static func statuses(from text: String) throws -> ClosedRange<Int> {
        let bounds = text.split(separator: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        if bounds.count == 1, let code = bounds[0] {
            return code...code
        }
        if bounds.count == 2, let lower = bounds[0], let upper = bounds[1], lower <= upper {
            return lower...upper
        }
        throw AgentAccessError.invalidArgument("status", "Expected a status code such as 404 or a range such as 400-499.")
    }
}

#endif
