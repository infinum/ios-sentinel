//
//  CompanionAgentAccessTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)
import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit
@testable import SentinelRemote

@MainActor
@Suite("Agent access: reading")
struct CompanionAgentAccessTests {

    private let isolatedDefaults = IsolatedUserDefaults()

    // MARK: - Modes

    @Test("Nothing is shared while sharing is off")
    func off() {
        let access = makeAccess(.off, RemoteDevice(info: RemoteLoopback.device))

        #expect(throws: AgentAccessError.sharingOff) {
            try access.device()
        }
    }

    @Test("Without an open device, the tools say so")
    func noDevice() {
        let access = CompanionAgentAccess(settings: makeSettings(.all)) { nil }

        #expect(throws: AgentAccessError.noDevice) {
            try access.requests(AgentRequestQuery())
        }
    }

    @Test("All shares every request, newest first, also those waiting while paused")
    func all() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteNetworkEntry.sample(url: "https://api.example.com/first")
        let second = RemoteNetworkEntry.sample(url: "https://api.example.com/second")
        let waiting = RemoteNetworkEntry.sample(url: "https://api.example.com/waiting")
        device.handle(.networkEntry(first))
        device.handle(.networkEntry(second))
        device.setPaused(true)
        device.handle(.networkEntry(waiting))

        let page = try makeAccess(.all, device).requests(AgentRequestQuery())

        #expect(page.items.map(\.id) == [waiting, second, first].map(\.id.uuidString))
        #expect(page.more == 0)
    }

    @Test("Selected shares only marked entries, and an unmarked entry reads like a missing one")
    func selected() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let shared = RemoteNetworkEntry.sample()
        let hidden = RemoteNetworkEntry.sample()
        let message = RemoteLogMessage.sample()
        device.handle(.networkEntry(shared))
        device.handle(.networkEntry(hidden))
        device.handle(.logMessage(message))
        device.setShared(true, requests: [shared.id])
        let access = makeAccess(.selected, device)
        let missing = UUID().uuidString

        #expect(try access.requests(AgentRequestQuery()).items.map(\.id) == [shared.id.uuidString])
        #expect(throws: AgentAccessError.requestNotShared(hidden.id.uuidString)) {
            try access.request(id: hidden.id.uuidString)
        }
        #expect(throws: AgentAccessError.requestNotShared(missing)) {
            try access.request(id: missing)
        }
        #expect(throws: AgentAccessError.messageNotShared(message.id.uuidString)) {
            try access.logMessage(id: message.id.uuidString)
        }
        #expect(throws: AgentAccessError.requestNotShared(hidden.id.uuidString)) {
            var query = AgentRequestQuery()
            query.since = hidden.id.uuidString
            return try access.requests(query)
        }
        #expect(throws: AgentAccessError.requestNotShared(hidden.id.uuidString)) {
            try access.requestBody(
                id: hidden.id.uuidString,
                part: .response,
                maxBytes: nil
            )
        }
        #expect(try access.logMessages(AgentLogQuery()).items.isEmpty)
        #expect(AgentAccessError.requestNotShared(missing).message == "Request \(missing) isn't shared.")
    }

    // MARK: - Requests

    @Test("A list stops at the limit and says how many more match")
    func limit() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        for _ in 0..<210 {
            device.handle(.networkEntry(RemoteNetworkEntry.sample()))
        }
        let access = makeAccess(.all, device)
        var query = AgentRequestQuery()

        let page = try access.requests(query)
        #expect(page.items.count == 50)
        #expect(page.more == 160)

        query.limit = 500
        let longest = try access.requests(query)
        #expect(longest.items.count == 200)
        #expect(longest.more == 10)

        query.limit = 0
        #expect(throws: AgentAccessError.invalidArgument("limit", "Expected a number from 1 to 200.")) {
            try access.requests(query)
        }
    }

    @Test("Requests filter by method, host, path, status, errors and mocks")
    func filters() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let get = RemoteNetworkEntry.sample(url: "https://api.example.com/v1/users?page=2")
        let post = RemoteNetworkEntry.sample(
            method: "POST",
            url: "https://auth.example.com/login",
            statusCode: 401
        )
        let failed = RemoteNetworkEntry.sample(
            url: "https://api.example.com/v1/orders",
            statusCode: nil,
            errorDescription: "The Internet connection appears to be offline."
        )
        let mocked = RemoteNetworkEntry.sample(
            url: "https://api.example.com/v1/products",
            responseHeaders: ["X-Sentinel-Mock": "Products"],
            isMocked: true
        )
        for entry in [get, post, failed, mocked] {
            device.handle(.networkEntry(entry))
        }
        let access = makeAccess(.all, device)
        func ids(_ configure: (inout AgentRequestQuery) -> Void) throws -> [UUID] {
            var query = AgentRequestQuery()
            configure(&query)
            return try access.requests(query).items.compactMap { UUID(uuidString: $0.id) }
        }

        #expect(try ids { $0.method = "post" } == [post.id])
        #expect(try ids { $0.host = "AUTH.example.com" } == [post.id])
        #expect(try ids { $0.pathContains = "/v1/" } == [mocked.id, failed.id, get.id])
        #expect(try ids { $0.status = "401" } == [post.id])
        #expect(try ids { $0.status = "400-499" } == [post.id])
        #expect(try ids { $0.errorsOnly = true } == [failed.id, post.id])
        #expect(try ids { $0.mockedOnly = true } == [mocked.id])
        #expect(try ids { $0.search = "ORDERS" } == [failed.id])
        #expect(throws: AgentAccessError.invalidArgument("status", "Expected a status code such as 404 or a range such as 400-499.")) {
            try ids { $0.status = "4xx" }
        }
    }

    @Test("Search looks at the method and the masked URL, never at bodies")
    func searchSkipsBodiesAndSecrets() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample(
            url: "https://api.example.com/search?token=abc123",
            responseBody: Data("needle".utf8)
        )
        device.handle(.networkEntry(entry))
        let access = makeAccess(.all, device)
        var query = AgentRequestQuery()

        query.search = "needle"
        #expect(try access.requests(query).items.isEmpty)
        query.search = "abc123"
        #expect(try access.requests(query).items.isEmpty)
        query.search = "search"
        #expect(try access.requests(query).items.count == 1)
    }

    @Test("Since takes the ID of an entry or a time")
    func since() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteNetworkEntry.sample(createdAt: Date(timeIntervalSince1970: 1000))
        let second = RemoteNetworkEntry.sample(createdAt: Date(timeIntervalSince1970: 2000))
        let third = RemoteNetworkEntry.sample(createdAt: Date(timeIntervalSince1970: 3000))
        for entry in [first, second, third] {
            device.handle(.networkEntry(entry))
        }
        let access = makeAccess(.all, device)
        var query = AgentRequestQuery()
        let missing = UUID().uuidString

        query.since = first.id.uuidString
        #expect(try access.requests(query).items.map(\.id) == [third, second].map(\.id.uuidString))

        query.since = "1970-01-01T00:25:00Z"
        #expect(try access.requests(query).items.map(\.id) == [third, second].map(\.id.uuidString))

        query.since = missing
        #expect(throws: AgentAccessError.requestNotShared(missing)) {
            try access.requests(query)
        }

        query.since = "yesterday"
        #expect(throws: AgentAccessError.invalidArgument("since", "Expected an ISO 8601 time or the ID of an entry.")) {
            try access.requests(query)
        }
    }

    @Test("A request's details mask secrets and leave the bodies out")
    func detail() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample(
            method: "POST",
            url: "https://api.example.com/login?token=abc123",
            requestHeaders: [
                "Authorization": "Bearer secret-value",
                "Content-Type": "application/json"
            ],
            requestBody: Data(#"{"password":"hunter2"}"#.utf8),
            responseHeaders: [
                "Set-Cookie": "session=1",
                "Content-Type": "application/json"
            ],
            responseBody: Data(#"{"name":"Ana"}"#.utf8)
        )
        device.handle(.networkEntry(entry))

        let detail = try makeAccess(.all, device).request(id: entry.id.uuidString)

        #expect(detail.url == "https://api.example.com/login?token=•••• (redacted, 6 characters)")
        #expect(detail.requestHeaders["Authorization"] == "Bearer •••• (redacted, 12 characters)")
        #expect(detail.responseHeaders["Set-Cookie"] == "•••• (redacted, 9 characters)")
        #expect(
            detail.requestBody
                == AgentBodyInfo(
                    size: 22,
                    contentType: "application/json",
                    isText: true,
                    isCutOffOnDevice: false
                )
        )
        #expect(detail.curl.contains("-X POST"))
        #expect(!detail.curl.contains("secret-value"))
        #expect(!detail.curl.contains("--data-raw"))
        let encoded = String(decoding: try JSONEncoder().encode(detail), as: UTF8.self)
        #expect(!encoded.contains("hunter2"))
        #expect(!encoded.contains("Ana"))
    }

    @Test("An error's text comes back masked, in the list and in the details")
    func maskedError() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample(
            statusCode: nil,
            errorDescription: "Request failed: token=abc"
        )
        device.handle(.networkEntry(entry))
        let access = makeAccess(.all, device)

        let summary = try #require(access.requests(AgentRequestQuery()).items.first)
        let detail = try access.request(id: entry.id.uuidString)

        #expect(summary.error == "Request failed: token=•••• (redacted, 3 characters)")
        #expect(detail.error == summary.error)
    }

    @Test("A mocked request names the mock that answered")
    func mockName() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        device.handle(.networkEntry(RemoteNetworkEntry.sample(responseHeaders: ["x-sentinel-mock": "Products"], isMocked: true)))

        let summary = try #require(makeAccess(.all, device).requests(AgentRequestQuery()).items.first)

        #expect(summary.mock == "Products")
        #expect(summary.status == 200)
        #expect(summary.durationMs == 200)
    }

    // MARK: - Bodies

    @Test("A JSON body comes pretty-printed with secrets masked")
    func jsonBody() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample(
            responseHeaders: ["Content-Type": "application/json"],
            responseBody: Data(#"{"user":{"name":"Ana","token":"abc"}}"#.utf8)
        )
        device.handle(.networkEntry(entry))

        let body = try makeAccess(.all, device).requestBody(
            id: entry.id.uuidString,
            part: .response,
            maxBytes: nil
        )

        let text = try #require(body.text)
        let object = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String: String]])
        #expect(object["user"] == ["name": "Ana", "token": "•••• (redacted, 3 characters)"])
        #expect(text.contains("\n"))
        #expect(body.contentType == "application/json")
        #expect(body.size == 37)
        #expect(!body.isCutOff)
        #expect(body.note == nil)
    }

    @Test("A binary body is described, not sent")
    func binaryBody() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample(
            responseHeaders: ["Content-Type": "image/png"],
            responseBody: Data([0x89, 0x50, 0x4E, 0x47, 0xFF, 0xD8, 0x00, 0x01])
        )
        device.handle(.networkEntry(entry))

        let body = try makeAccess(.all, device).requestBody(
            id: entry.id.uuidString,
            part: .response,
            maxBytes: nil
        )

        #expect(body.text == nil)
        #expect(body.note == "image/png, 8 bytes")
    }

    @Test("A body is cut off at max_bytes, and one the device cut off says so")
    func cutOffBody() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let short = RemoteNetworkEntry.sample(responseBody: Data(String(repeating: "a", count: 100).utf8))
        let long = RemoteNetworkEntry.sample(responseBody: Data(repeating: UInt8(ascii: "b"), count: RemoteNetworkEntry.maximumBodySize + 10))
        device.handle(.networkEntry(short))
        device.handle(.networkEntry(long))
        let access = makeAccess(.all, device)

        let cut = try access.requestBody(
            id: short.id.uuidString,
            part: .response,
            maxBytes: 10
        )
        #expect(cut.text == "aaaaaaaaaa")
        #expect(cut.isCutOff)
        #expect(cut.note?.contains("Cut off at 10 bytes") == true)

        let truncated = try access.requestBody(
            id: long.id.uuidString,
            part: .response,
            maxBytes: nil
        )
        #expect(truncated.text?.utf8.count == AgentRequestBodyLimit.defaultBytes)
        #expect(truncated.note?.contains("The device sent only the first") == true)

        #expect(throws: AgentAccessError.invalidArgument("max_bytes", "Expected a number from 1 to 1048576.")) {
            try access.requestBody(
                id: short.id.uuidString,
                part: .response,
                maxBytes: 0
            )
        }
    }

    @Test("A cut keeps whole characters")
    func cutOnCharacterBoundary() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample(responseBody: Data("ééé".utf8))
        device.handle(.networkEntry(entry))

        let body = try makeAccess(.all, device).requestBody(
            id: entry.id.uuidString,
            part: .response,
            maxBytes: 3
        )

        #expect(body.text == "é")
        #expect(body.isCutOff)
    }

    @Test("A body cut off at the most that can be returned doesn't ask for more")
    func cutOffAtMaximum() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        // Masking makes each value longer, so the masked text outgrows the largest max_bytes.
        let pairs = String(repeating: "token=abc&", count: RemoteNetworkEntry.maximumBodySize / 10)
        let entry = RemoteNetworkEntry.sample(responseBody: Data(pairs.utf8))
        device.handle(.networkEntry(entry))

        let body = try makeAccess(.all, device).requestBody(
            id: entry.id.uuidString,
            part: .response,
            maxBytes: AgentRequestBodyLimit.maximumBytes + 1
        )

        #expect(body.isCutOff)
        #expect(body.text?.utf8.count ?? 0 <= AgentRequestBodyLimit.maximumBytes)
        #expect(body.note == "Cut off at \(AgentRequestBodyLimit.maximumBytes) bytes, the most that can be returned.")
    }

    @Test("A body names its request by the entry's ID, however the agent wrote it")
    func bodyRequestID() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample()
        device.handle(.networkEntry(entry))

        let body = try makeAccess(.all, device).requestBody(
            id: entry.id.uuidString.lowercased(),
            part: .request,
            maxBytes: nil
        )

        #expect(body.requestID == entry.id.uuidString)
    }

    @Test("A missing body says so")
    func emptyBody() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample()
        device.handle(.networkEntry(entry))

        let body = try makeAccess(.all, device).requestBody(
            id: entry.id.uuidString,
            part: .request,
            maxBytes: nil
        )

        #expect(body.text == nil)
        #expect(body.size == 0)
        #expect(body.note == "The request has no body.")
    }

    // MARK: - Log messages

    @Test("Log messages filter by level, label and search, newest first, with the start of the text")
    func logs() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let debug = RemoteLogMessage.sample(level: .debug, label: "network", text: "Fetching")
        let warning = RemoteLogMessage.sample(level: .warning, label: "auth", text: "Token refresh failed: token=abc123")
        let error = RemoteLogMessage.sample(level: .error, label: "auth", text: String(repeating: "x", count: 400))
        for message in [debug, warning, error] {
            device.handle(.logMessage(message))
        }
        let access = makeAccess(.all, device)
        func ids(_ configure: (inout AgentLogQuery) -> Void) throws -> [UUID] {
            var query = AgentLogQuery()
            configure(&query)
            return try access.logMessages(query).items.compactMap { UUID(uuidString: $0.id) }
        }

        #expect(try ids { _ in } == [error.id, warning.id, debug.id])
        #expect(try ids { $0.minLevel = "warning" } == [error.id, warning.id])
        #expect(try ids { $0.label = "AUTH" } == [error.id, warning.id])
        #expect(try ids { $0.search = "refresh" } == [warning.id])
        #expect(try ids { $0.search = "abc123" }.isEmpty)
        let summaries = try access.logMessages(AgentLogQuery()).items
        #expect(summaries[1].text == "Token refresh failed: token=•••• (redacted, 6 characters)")
        #expect(summaries[0].text.count == 300)
        #expect(summaries[0].isLonger)
        #expect(throws: AgentAccessError.invalidArgument("min_level", "Expected one of trace, debug, info, notice, warning, error, critical.")) {
            try ids { $0.minLevel = "loud" }
        }
    }

    @Test("A log message's detail has its whole text and masked metadata")
    func logDetail() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let message = RemoteLogMessage.sample(
            level: .warning,
            text: "Retrying with refresh_token=r1",
            metadata: ["token": "abc", "screen": "Home"]
        )
        device.handle(.logMessage(message))

        let detail = try makeAccess(.all, device).logMessage(id: message.id.uuidString)

        #expect(detail.text == "Retrying with refresh_token=•••• (redacted, 2 characters)")
        #expect(detail.metadata == ["token": "•••• (redacted, 3 characters)", "screen": "Home"])
        #expect(detail.level == "warning")
        #expect(detail.file == "Session.swift")
        #expect(detail.line == 42)
        #expect(detail.function == "signIn()")
    }

    // MARK: - Device

    @Test("The device summary counts what's captured and what's shared")
    func deviceSummary() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let shared = RemoteNetworkEntry.sample()
        device.handle(.networkEntry(shared))
        device.handle(.networkEntry(RemoteNetworkEntry.sample()))
        device.handle(.logMessage(RemoteLogMessage.sample()))
        device.handle(.droppedEvents(3))
        device.setShared(true, requests: [shared.id])

        let snapshot = try makeAccess(.selected, device).device()

        #expect(snapshot.appName == "Test App")
        #expect(snapshot.deviceName == "Test iPhone")
        #expect(snapshot.sharingMode == "selected")
        #expect(snapshot.requestCount == 2)
        #expect(snapshot.sharedRequestCount == 1)
        #expect(snapshot.logMessageCount == 1)
        #expect(snapshot.sharedLogMessageCount == 0)
        #expect(snapshot.droppedEventCount == 3)
        #expect(!snapshot.isConnected)
        #expect(snapshot.connection == "disconnected: Not connected yet.")
        #expect(!snapshot.isPaused)
    }

    // MARK: - Helpers

    private func makeSettings(_ mode: AgentAccessSettings.SharingMode) -> AgentAccessSettings {
        let settings = AgentAccessSettings(defaults: isolatedDefaults.defaults, tokenStore: AgentMemoryTokenStore())
        settings.mode = mode
        return settings
    }

    private func makeAccess(_ mode: AgentAccessSettings.SharingMode, _ device: RemoteDevice) -> CompanionAgentAccess {
        CompanionAgentAccess(settings: makeSettings(mode)) { device }
    }
}
#endif
