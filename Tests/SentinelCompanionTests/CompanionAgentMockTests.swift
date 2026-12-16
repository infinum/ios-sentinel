//
//  CompanionAgentMockTests.swift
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
@Suite("Agent access: mocks")
struct CompanionAgentMockTests {

    private let isolatedDefaults = IsolatedUserDefaults()
    private let appMock = APIMock(
        name: "Products",
        method: .get,
        url: .wildcard("/products"),
        body: .json("[]")
    )

    @Test("Mocks list the device's own first, saying which can be edited")
    func list() throws {
        let (device, _) = makeDevice()
        let access = makeAccess(device)

        let created = try access.createMock(fields(name: "Login", pattern: "/login"))
        let list = try access.mocks()

        #expect(created.id.hasPrefix("local."))
        #expect(list.isMockingEnabled)
        #expect(list.mocks.map(\.name) == ["Login", "Products"])
        #expect(list.mocks.map(\.isEditable) == [true, false])
        #expect(list.mocks.map(\.isEnabled) == [true, false])
        #expect(list.mocks.map(\.method) == ["ANY", "GET"])
        #expect(list.mocks.first?.response == "200")
    }

    @Test("A mock's details mask its secrets")
    func detailMasked() throws {
        let (device, _) = makeDevice()
        let access = makeAccess(device)
        var new = fields(name: "Login", pattern: "/login")
        new.headers = ["Authorization": "Bearer abc"]
        new.body = #"{"token":"abc","id":1}"#

        let created = try access.createMock(new)
        let detail = try access.mock(id: created.id)

        #expect(detail.headers?["Authorization"] == "Bearer •••• (redacted, 3 characters)")
        #expect(detail.body?.contains("abc") == false)
        #expect(detail.body?.contains("\"id\"") == true)
        #expect(detail.isEditable)
    }

    @Test("A new mock answers any method with 200, starts on, and reaches the device")
    func create() throws {
        let (device, loopback) = makeDevice()

        let detail = try makeAccess(device).createMock(fields(name: "Login", pattern: "/login"))

        let saved = try #require(loopback.localMocks.first)
        #expect(saved.id == detail.id)
        #expect(saved.name == "Login")
        #expect(saved.method == nil)
        #expect(saved.url == .wildcard("/login"))
        #expect(saved.response == .http(statusCode: 200, headers: [:], body: .json("")))
        #expect(loopback.enabledIDs == [saved.id])
        #expect(detail.isEnabled)
        #expect(detail.statusCode == 200)
    }

    @Test("A mock the device couldn't use is refused, naming the argument")
    func invalid() {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        func expectInvalid(_ name: String, _ reason: String, _ configure: (inout AgentMockFields) -> Void) {
            var mockFields = self.fields(name: "Login", pattern: "/login")
            configure(&mockFields)
            #expect(throws: AgentAccessError.invalidArgument(name, reason)) {
                try access.createMock(mockFields)
            }
        }

        expectInvalid("name", "A mock needs a name.") { $0.name = "  " }
        expectInvalid("url_pattern", "The URL pattern is empty.") { $0.urlPattern = "" }
        expectInvalid("url_pattern", "Invalid regular expression.") {
            $0.matchKind = "regex"
            $0.urlPattern = "("
        }
        expectInvalid("match_kind", "Expected wildcard or regex.") { $0.matchKind = "glob" }
        expectInvalid("status_code", "Expected a status code from 100 to 599.") { $0.statusCode = 700 }
        expectInvalid("network_error", "Give either status_code or network_error, not both.") {
            $0.statusCode = 500
            $0.networkError = "timedOut"
        }
        expectInvalid("network_error", "Expected one of notConnectedToInternet, timedOut, cannotConnectToHost, cannotFindHost, networkConnectionLost, secureConnectionFailed.") {
            $0.networkError = "offline"
        }
        expectInvalid("method", "Expected ANY or one of GET, POST, PUT, PATCH, DELETE, HEAD, OPTIONS.") { $0.method = "FETCH" }
        expectInvalid("delay", "Expected seconds from 0 to 3600.") { $0.delay = -1 }
        expectInvalid("headers", "Authorization holds a masked value, which can't be saved.") {
            $0.headers = ["Authorization": "Bearer •••• (redacted, 3 characters)"]
        }
        #expect(loopback.localMocks.isEmpty)
    }

    @Test("A mock can fail requests with a network error after a delay")
    func networkError() throws {
        let (device, loopback) = makeDevice()
        var new = fields(name: "Offline", pattern: "/orders")
        new.networkError = "timedOut"
        new.delay = 2

        let detail = try makeAccess(device).createMock(new)

        let saved = try #require(loopback.localMocks.first)
        #expect(saved.response == .networkError(.timedOut))
        #expect(saved.delay == 2)
        #expect(detail.networkError == "timedOut")
        #expect(detail.statusCode == nil)
    }

    @Test("A mock from a request answers like the request was answered, with the fields given")
    func fromRequest() throws {
        let (device, loopback) = makeDevice()
        let entry = RemoteNetworkEntry.sample(
            method: "POST",
            url: "https://api.example.com/v1/orders?page=1",
            statusCode: 201,
            responseHeaders: [
                "Content-Type": "application/json",
                "Content-Length": "8"
            ],
            responseBody: Data(#"{"id":7}"#.utf8)
        )
        device.handle(.networkEntry(entry))
        var overrides = AgentMockFields()
        overrides.statusCode = 500

        _ = try makeAccess(device).createMock(fromRequest: entry.id.uuidString, fields: overrides)

        let saved = try #require(loopback.localMocks.first)
        #expect(saved.name == "POST /v1/orders")
        #expect(saved.method == .post)
        #expect(saved.url == .wildcard("/v1/orders"))
        guard case .http(let status, let headers, .json(let body)) = saved.response else {
            Issue.record("Expected an HTTP response, got \(saved.response)")
            return
        }
        #expect(status == 500)
        #expect(headers == ["Content-Type": "application/json"])
        #expect(body.contains("\"id\""))
        #expect(throws: AgentAccessError.requestNotShared(entry.id.uuidString)) {
            try makeAccess(device, mode: .selected).createMock(fromRequest: entry.id.uuidString, fields: AgentMockFields())
        }
    }

    @Test("An update changes only the fields given")
    func update() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        var new = fields(name: "Login", pattern: "/login")
        new.body = #"{"ok":true}"#
        new.group = "Auth"
        new.method = "POST"
        new.delay = 2
        new.enabled = false
        let created = try access.createMock(new)
        var change = AgentMockFields()
        change.statusCode = 401

        let detail = try access.updateMock(id: created.id, fields: change)

        let saved = try #require(loopback.localMocks.first)
        #expect(loopback.localMocks.count == 1)
        #expect(saved.name == "Login")
        #expect(saved.url == .wildcard("/login"))
        #expect(saved.response == .http(statusCode: 401, headers: [:], body: .json(#"{"ok":true}"#)))
        #expect(saved.group == "Auth")
        #expect(saved.method == .post)
        #expect(saved.delay == 2)
        #expect(!loopback.enabledIDs.contains(saved.id))
        #expect(!detail.isEnabled)
    }

    @Test("A body holding a mask is refused unless it's the masked current body, which keeps the current one")
    func maskedBody() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        var new = fields(name: "Login", pattern: "/login")
        new.body = #"{"token":"real","id":1}"#
        let created = try access.createMock(new)
        let shownBody = try #require(try access.mock(id: created.id).body)
        var changed = AgentMockFields()
        changed.body = shownBody.replacingOccurrences(of: "1", with: "2")

        #expect(throws: AgentAccessError.invalidArgument("body", "The body holds a masked value; leave body out to keep the current one, or send it without masks.")) {
            try access.updateMock(id: created.id, fields: changed)
        }
        var unchanged = AgentMockFields()
        unchanged.body = shownBody
        unchanged.statusCode = 201
        _ = try access.updateMock(id: created.id, fields: unchanged)

        let saved = try #require(loopback.localMocks.first)
        #expect(saved.response == .http(statusCode: 201, headers: [:], body: .json(#"{"token":"real","id":1}"#)))
        var masked = fields(name: "Other", pattern: "/other")
        masked.body = shownBody
        #expect(throws: AgentAccessError.invalidArgument("body", "The body holds a masked value; leave body out to keep the current one, or send it without masks.")) {
            try access.createMock(masked)
        }
    }

    @Test("A URL pattern is shown masked, and kept when the masked one comes back")
    func maskedPattern() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        let created = try access.createMock(fields(name: "Search", pattern: "/search?token=secret*"))
        let shown = try access.mock(id: created.id).urlPattern

        #expect(!shown.contains("secret"))
        #expect(try access.mocks().mocks.first?.urlPattern == shown)

        var same = AgentMockFields()
        same.urlPattern = shown
        same.statusCode = 404
        _ = try access.updateMock(id: created.id, fields: same)
        #expect(loopback.localMocks.first?.url == .wildcard("/search?token=secret*"))

        var other = AgentMockFields()
        other.urlPattern = "/other?" + shown.split(separator: "?").last.map(String.init)!
        #expect(throws: AgentAccessError.invalidArgument("url_pattern", "The pattern holds a masked value; leave url_pattern out to keep the current one, or send it without masks.")) {
            try access.updateMock(id: created.id, fields: other)
        }
    }

    @Test("A masked header is matched to the current one whatever its case")
    func maskedHeaderCase() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        var new = fields(name: "Login", pattern: "/login")
        new.headers = ["Authorization": "Bearer real"]
        let created = try access.createMock(new)
        let shown = try #require(try access.mock(id: created.id).headers?["Authorization"])
        var change = AgentMockFields()
        change.headers = ["authorization": shown]

        _ = try access.updateMock(id: created.id, fields: change)

        #expect(loopback.localMocks.first?.response == .http(statusCode: 200, headers: ["authorization": "Bearer real"], body: .json("")))
    }

    @Test("Smart quotes in a body are straightened, as the editor does")
    func repairedQuotes() throws {
        let (device, loopback) = makeDevice()
        var new = fields(name: "Login", pattern: "/login")
        new.body = "{“ok”: true}"
        new.group = "  "

        _ = try makeAccess(device).createMock(new)

        let saved = try #require(loopback.localMocks.first)
        #expect(saved.response == .http(statusCode: 200, headers: [:], body: .json(#"{"ok": true}"#)))
        #expect(saved.group == nil)
    }

    @Test("A mock from a request keeps the device's real body, the secrets in it included")
    func fromRequestSecrets() throws {
        let (device, loopback) = makeDevice()
        let entry = RemoteNetworkEntry.sample(
            url: "https://api.example.com/v1/token",
            responseHeaders: ["Content-Type": "application/json"],
            responseBody: Data(#"{"access_token":"x"}"#.utf8)
        )
        device.handle(.networkEntry(entry))

        _ = try makeAccess(device).createMock(fromRequest: entry.id.uuidString, fields: AgentMockFields())

        guard case .http(_, _, .json(let body)) = try #require(loopback.localMocks.first).response else {
            Issue.record("Expected an HTTP response")
            return
        }
        #expect(body.contains(#""access_token""#))
        #expect(body.contains(#""x""#))
        #expect(!AgentRedactor.containsMask(body))
    }

    @Test("A mock from a request with a body the Mac can't use as text starts with no body")
    func fromRequestUnusableBody() throws {
        let (device, loopback) = makeDevice()
        let binary = RemoteNetworkEntry.sample(
            url: "https://api.example.com/v1/logo",
            responseBody: Data([0x89, 0x50, 0x4E, 0x47, 0xFF, 0xD8])
        )
        let large = RemoteNetworkEntry.sample(
            url: "https://api.example.com/v1/export",
            responseBody: Data(repeating: UInt8(ascii: "a"), count: RemoteNetworkEntry.maximumBodySize + 1)
        )
        device.handle(.networkEntry(binary))
        device.handle(.networkEntry(large))
        let access = makeAccess(device)

        _ = try access.createMock(fromRequest: binary.id.uuidString, fields: AgentMockFields())
        _ = try access.createMock(fromRequest: large.id.uuidString, fields: AgentMockFields())

        #expect(loopback.localMocks.count == 2)
        for mock in loopback.localMocks {
            #expect(mock.response == .http(statusCode: 200, headers: [:], body: .json("")))
        }
    }

    @Test("A mock from a request answered with a status the editor wouldn't save is refused")
    func fromRequestBadStatus() {
        let (device, loopback) = makeDevice()
        let entry = RemoteNetworkEntry.sample(statusCode: 999)
        device.handle(.networkEntry(entry))

        #expect(throws: AgentAccessError.invalidArgument("status_code", "Expected a status code from 100 to 599.")) {
            try makeAccess(device).createMock(fromRequest: entry.id.uuidString, fields: AgentMockFields())
        }
        #expect(loopback.localMocks.isEmpty)
    }

    @Test("A mock can't start from a request still waiting for its response")
    func fromRequestInFlight() {
        let (device, loopback) = makeDevice()
        let entry = RemoteNetworkEntry.sample(isCompleted: false)
        device.handle(.networkEntry(entry))

        #expect(throws: AgentAccessError.requestNotFinished(entry.id.uuidString)) {
            try makeAccess(device).createMock(fromRequest: entry.id.uuidString, fields: AgentMockFields())
        }
        #expect(!AgentAccessError.requestNotFinished(entry.id.uuidString).isInvalidArgument)
        #expect(loopback.localMocks.isEmpty)
    }

    @Test("A header or body still holding the mask keeps its value")
    func maskKept() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        var new = fields(name: "Login", pattern: "/login")
        new.headers = [
            "Authorization": "Bearer real",
            "Accept": "a"
        ]
        new.body = #"{"token":"real"}"#
        let created = try access.createMock(new)
        let detail = try access.mock(id: created.id)
        var headers = try #require(detail.headers)
        headers["Accept"] = "b"
        var change = AgentMockFields()
        change.headers = headers
        change.body = detail.body

        _ = try access.updateMock(id: created.id, fields: change)

        let saved = try #require(loopback.localMocks.first)
        let expectedHeaders = [
            "Authorization": "Bearer real",
            "Accept": "b"
        ]
        #expect(saved.response == .http(statusCode: 200, headers: expectedHeaders, body: .json(#"{"token":"real"}"#)))
    }

    @Test("A mock defined in the app's code can only be switched on or off")
    func definedInCode() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)

        #expect(throws: AgentAccessError.mockDefinedInCode) {
            try access.updateMock(id: appMock.id, fields: AgentMockFields())
        }
        #expect(throws: AgentAccessError.mockDefinedInCode) {
            try access.deleteMock(id: appMock.id)
        }
        #expect(throws: AgentAccessError.mockNotFound("nope")) {
            try access.mock(id: "nope")
        }

        let summary = try access.setMockEnabled(id: appMock.id, isEnabled: true)

        #expect(summary.isEnabled)
        #expect(loopback.enabledIDs.contains(appMock.id))

        let off = try access.setMockEnabled(id: appMock.id, isEnabled: false)

        #expect(!off.isEnabled)
        #expect(!off.isEditable)
        #expect(!loopback.enabledIDs.contains(appMock.id))
    }

    @Test("A mock made on the Mac can be deleted")
    func delete() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        let created = try access.createMock(fields(name: "Login", pattern: "/login"))

        let message = try access.deleteMock(id: created.id)

        #expect(message == "Deleted the mock Login.")
        #expect(loopback.localMocks.isEmpty)
        #expect(!loopback.enabledIDs.contains(created.id))
    }

    @Test("While the device is disconnected, mocks can be read but not changed")
    func disconnected() throws {
        let (device, _) = makeDevice()
        device.mockStore.isEditable = false
        let access = makeAccess(device)

        #expect(try access.mocks().mocks.count == 1)
        #expect(throws: AgentAccessError.disconnected) {
            try access.createMock(fields(name: "Login", pattern: "/login"))
        }
        #expect(throws: AgentAccessError.disconnected) {
            try access.setMockingEnabled(false)
        }
    }

    @Test("Mocking can be switched off as a whole")
    func mockingSwitch() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)

        let message = try access.setMockingEnabled(false)

        #expect(message == "Mocking is off.")
        #expect(!loopback.isMockingEnabled)
        #expect(try !access.mocks().isMockingEnabled)
    }

    // MARK: - Helpers

    private func makeDevice() -> (RemoteDevice, MockLoopback) {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let loopback = MockLoopback.attach(to: device, appMocks: [appMock])
        return (device, loopback)
    }

    private func makeAccess(
        _ device: RemoteDevice,
        mode: AgentAccessSettings.SharingMode = .all
    ) -> CompanionAgentAccess {
        let settings = AgentAccessSettings(defaults: isolatedDefaults.defaults, tokenStore: AgentMemoryTokenStore())
        settings.mode = mode
        return CompanionAgentAccess(settings: settings) { device }
    }

    private func fields(name: String, pattern: String) -> AgentMockFields {
        var fields = AgentMockFields()
        fields.name = name
        fields.urlPattern = pattern
        return fields
    }
}
#endif
