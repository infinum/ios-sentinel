//
//  AgentToolsTests.swift
//  SentinelCompanionAppTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import MCP
@_spi(AgentTesting) import SentinelCompanionKit
import Testing
@testable import SentinelCompanion

@MainActor
@Suite("Agent tools")
struct AgentToolsTests {

    @Test("Every tool is offered")
    func listed() async throws {
        let connection = try await connect()

        let names = try await connection.client.listTools().tools.map(\.name)

        #expect(Set(names) == [
            "get_device",
            "list_requests",
            "get_request",
            "get_request_body",
            "list_log_messages",
            "get_log_message",
            "list_mocks",
            "get_mock",
            "create_mock",
            "create_mock_from_request",
            "update_mock",
            "set_mock_enabled",
            "set_mocking_enabled",
            "delete_mock"
        ])
    }

    @Test("get_device describes the open device")
    func device() async throws {
        let connection = try await connect()

        let result = try await connection.client.callTool(name: "get_device")
        let device = try decode(DeviceAnswer.self, from: result)

        #expect(device.appName == "Demo App")
        #expect(device.requestCount == 4)
        #expect(device.sharingMode == "all")
    }

    @Test("list_requests lists newest first with secrets in URLs masked")
    func listRequests() async throws {
        let connection = try await connect()

        let page = try await requests(connection)

        #expect(page.items.map(\.url).last == "https://api.example.com/v1/search?q=shoes&token=•••• (redacted, 10 characters)")
        #expect(page.items.first?.url == "https://api.example.com/v1/orders")
        #expect(page.more == 0)
        let errors = try await connection.client.callTool(
            name: "list_requests",
            arguments: ["errors_only": true]
        )
        #expect(try decode(Page<RequestRow>.self, from: errors).items.map(\.url) == ["https://api.example.com/v1/orders"])
    }

    @Test("get_request masks headers and leaves the body out; get_request_body masks the body")
    func requestAndBody() async throws {
        let connection = try await connect()
        let page = try await requests(connection)
        let login = try #require(page.items.first { $0.url.hasSuffix("/login") })

        let detail = try await connection.client.callTool(
            name: "get_request",
            arguments: ["id": .string(login.id)]
        )
        let body = try await connection.client.callTool(
            name: "get_request_body",
            arguments: [
                "id": .string(login.id),
                "part": "request"
            ]
        )

        #expect(!text(of: detail).contains("hunter2"))
        #expect(!text(of: detail).contains("demo-access"))
        let response = try await connection.client.callTool(
            name: "get_request_body",
            arguments: [
                "id": .string(login.id),
                "part": "response"
            ]
        )
        let responseBody = try decode(BodyAnswer.self, from: response)

        #expect(text(of: body).contains("password"))
        #expect(!text(of: body).contains("hunter2"))
        #expect(responseBody.part == "response")
        #expect(responseBody.text?.contains("access_token") == true)
        #expect(responseBody.text?.contains("3600") == true)
        #expect(responseBody.text?.contains("demo-access") == false)
    }

    @Test("In Selected mode nothing unmarked is shared")
    func selected() async throws {
        let connection = try await connect(mode: .selected)
        let id = UUID().uuidString

        let page = try await requests(connection)
        let result = try await connection.client.callTool(
            name: "get_request",
            arguments: ["id": .string(id)]
        )

        #expect(page.items.isEmpty)
        #expect(result.isError)
        #expect(text(of: result) == "Request \(id) isn't shared.")
    }

    @Test("In Selected mode a marked request is listed and read")
    func marked() async throws {
        let url = "https://api.example.com/v1/login"
        let connection = try await connect(mode: .selected, sharedURLs: [url])

        let page = try await requests(connection)
        let id = try #require(page.items.first?.id)
        let detail = try await connection.client.callTool(
            name: "get_request",
            arguments: ["id": .string(id)]
        )

        #expect(page.items.map(\.url) == [url])
        #expect(!detail.isError)
        #expect(text(of: detail).contains(url))
    }

    @Test("Bad arguments are invalidParams errors naming the argument, not results")
    func badArguments() async throws {
        let connection = try await connect()
        let id = UUID().uuidString

        await expectInvalid(connection, "get_request", [:], "id: Required.")
        await expectInvalid(
            connection,
            "list_requests",
            ["status": "4xx"],
            "status: Expected a status code such as 404 or a range such as 400-499."
        )
        await expectInvalid(
            connection,
            "get_request_body",
            [
                "id": .string(id),
                "part": "headers"
            ],
            "part: Expected request or response."
        )
        await expectInvalid(
            connection,
            "list_requests",
            ["errors_only": "true"],
            "errors_only: Expected true or false."
        )
        await expectInvalid(
            connection,
            "list_requests",
            ["limit": "ten"],
            "limit: Expected a whole number."
        )
        await expectInvalid(
            connection,
            "list_requests",
            ["path": "/v1"],
            "path: Unknown argument."
        )
        await expectInvalid(
            connection,
            "create_mock",
            [
                "name": "Headers",
                "url_pattern": "/v1/a",
                "headers": ["Accept": 1]
            ],
            "headers.Accept: Expected a string."
        )
    }

    @Test("Numbers may come as whole decimals, and limits are checked and clamped")
    func numbers() async throws {
        let connection = try await connect()
        let page = try await requests(connection)
        let login = try #require(page.items.first { $0.url.hasSuffix("/login") })

        let byNumber = try await connection.client.callTool(
            name: "list_requests",
            arguments: ["status": 200]
        )
        let limited = try await connection.client.callTool(
            name: "list_requests",
            arguments: ["limit": 1]
        )
        let clamped = try await connection.client.callTool(
            name: "list_requests",
            arguments: ["limit": 500]
        )
        let cut = try await connection.client.callTool(
            name: "get_request_body",
            arguments: [
                "id": .string(login.id),
                "part": "request",
                "max_bytes": 10
            ]
        )
        let body = try decode(BodyAnswer.self, from: cut)

        #expect(try decode(Page<RequestRow>.self, from: byNumber).items.count == 3)
        #expect(try decode(Page<RequestRow>.self, from: limited).more == 3)
        #expect(try decode(Page<RequestRow>.self, from: clamped).items.count == 4)
        #expect(body.isCutOff)
        #expect(body.text?.utf8.count ?? 0 <= 10)
        #expect(body.note == "Cut off at 10 bytes. Ask again with a larger max_bytes, up to 1048576, for more.")
        await expectInvalid(
            connection,
            "list_requests",
            ["limit": 0],
            "limit: Expected a number from 1 to 200."
        )
        // JSON writes a whole double without its fraction, so these reach the tools only from the arguments.
        let decimals = AgentArguments([
            "limit": Value.double(10.0),
            "status": Value.double(404.0)
        ])
        let query = try decimals.requestQuery()
        #expect(query.limit == 10)
        #expect(query.status == "404")
        #expect(throws: MCPError.invalidParams("limit: Expected a whole number.")) {
            try AgentArguments(["limit": Value.double(10.5)]).int("limit")
        }
    }

    @Test("since lists only what came after a request or a time")
    func since() async throws {
        let connection = try await connect()
        let page = try await requests(connection)
        let login = try #require(page.items.first { $0.url.hasSuffix("/login") })

        let afterLogin = try await connection.client.callTool(
            name: "list_requests",
            arguments: ["since": .string(login.id)]
        )
        let afterPast = try await connection.client.callTool(
            name: "list_requests",
            arguments: ["since": "2000-01-01T00:00:00Z"]
        )
        let afterFuture = try await connection.client.callTool(
            name: "list_log_messages",
            arguments: ["since": "2100-01-01T00:00:00Z"]
        )

        #expect(try decode(Page<RequestRow>.self, from: afterLogin).items.map(\.url) == [
            "https://api.example.com/v1/orders",
            "https://cdn.example.com/logo.png"
        ])
        #expect(try decode(Page<RequestRow>.self, from: afterPast).items.count == 4)
        #expect(try decode(Page<MessageRow>.self, from: afterFuture).items.isEmpty)
    }

    @Test("Log messages are listed and read with secrets masked")
    func logMessages() async throws {
        let connection = try await connect()

        let list = try await connection.client.callTool(
            name: "list_log_messages",
            arguments: ["min_level": "warning"]
        )
        let page = try decode(Page<MessageRow>.self, from: list)
        let id = try #require(page.items.first?.id)
        let detail = try await connection.client.callTool(
            name: "get_log_message",
            arguments: ["id": .string(id)]
        )

        #expect(page.items.count == 1)
        #expect(!text(of: list).contains("demo-refresh"))
        #expect(!text(of: detail).contains("demo-token"))
        #expect(text(of: detail).contains("Home"))
    }

    @Test("Mocks are created, changed, switched and deleted")
    func mocks() async throws {
        let connection = try await connect()
        let client = connection.client

        let created = try await client.callTool(
            name: "create_mock",
            arguments: [
                "name": "Login fails",
                "method": "POST",
                "url_pattern": "/v1/login",
                "status_code": 401,
                "body": #"{"error":"expired"}"#
            ]
        )
        let mock = try decode(MockRow.self, from: created)
        let updated = try await client.callTool(
            name: "update_mock",
            arguments: [
                "id": .string(mock.id),
                "status_code": 403
            ]
        )
        let switched = try await client.callTool(
            name: "set_mock_enabled",
            arguments: [
                "id": .string(mock.id),
                "enabled": false
            ]
        )
        let listed = try decode(MockList.self, from: try await client.callTool(name: "list_mocks"))
        let deleted = try await client.callTool(
            name: "delete_mock",
            arguments: ["id": .string(mock.id)]
        )
        let afterDelete = try decode(MockList.self, from: try await client.callTool(name: "list_mocks"))

        #expect(!created.isError)
        #expect(text(of: updated).contains("403"))
        #expect(try decode(MockRow.self, from: switched).isEnabled == false)
        #expect(listed.mocks.map(\.name) == ["Login fails", "Products"])
        #expect(text(of: deleted) == "Deleted the mock Login fails.")
        #expect(afterDelete.mocks.map(\.name) == ["Products"])
    }

    @Test("A mock can start from a captured request, and code-defined mocks can't be deleted")
    func mockFromRequestAndCodeMock() async throws {
        let connection = try await connect()
        let client = connection.client
        let page = try await requests(connection)
        let login = try #require(page.items.first { $0.url.hasSuffix("/login") })

        let created = try await client.callTool(
            name: "create_mock_from_request",
            arguments: ["request_id": .string(login.id)]
        )
        let list = try decode(MockList.self, from: try await client.callTool(name: "list_mocks"))
        let products = try #require(list.mocks.first { !$0.isEditable })
        let refused = try await client.callTool(
            name: "delete_mock",
            arguments: ["id": .string(products.id)]
        )
        let mockingOff = try await client.callTool(
            name: "set_mocking_enabled",
            arguments: ["enabled": false]
        )

        #expect(!created.isError)
        #expect(list.mocks.map(\.name) == ["POST /v1/login", "Products"])
        #expect(refused.isError)
        #expect(text(of: refused) == "This mock is defined in the app's code and can only be switched on or off.")
        #expect(text(of: mockingOff) == "Mocking is off.")
    }

    @Test("get_mock masks secrets, and update_mock keeps the real value behind a mask sent back")
    func maskedMock() async throws {
        let connection = try await connect()
        let client = connection.client
        let created = try decode(
            MockRow.self,
            from: try await client.callTool(
                name: "create_mock",
                arguments: [
                    "name": "Session",
                    "url_pattern": "/v1/session",
                    "headers": ["Authorization": "Bearer 1234567890abcdef"],
                    "body": #"{"token":"abcdefghijklmnop","id":1}"#
                ]
            )
        )
        let shown = try decode(
            MockDetail.self,
            from: try await client.callTool(
                name: "get_mock",
                arguments: ["id": .string(created.id)]
            )
        )
        let authorization = try #require(shown.headers?["Authorization"])
        let body = try #require(shown.body)

        let updated = try await client.callTool(
            name: "update_mock",
            arguments: [
                "id": .string(created.id),
                "headers": [
                    "Authorization": .string(authorization),
                    "Accept": "application/json"
                ],
                "body": .string(body),
                "status_code": 201
            ]
        )
        let after = try decode(
            MockDetail.self,
            from: try await client.callTool(
                name: "get_mock",
                arguments: ["id": .string(created.id)]
            )
        )

        #expect(!authorization.contains("1234567890abcdef"))
        #expect(!body.contains("abcdefghijklmnop"))
        #expect(body.contains("token"))
        #expect(!updated.isError)
        #expect(after.statusCode == 201)
        #expect(after.headers?["Accept"] == "application/json")
        // Had the mask itself been saved, it would be masked again with its own, different length.
        #expect(after.headers?["Authorization"] == authorization)
        #expect(after.body == body)
    }

    @Test("A mock from a request with a secret in its response shows the body masked")
    func mockFromRequestMasked() async throws {
        let connection = try await connect()
        let page = try await requests(connection)
        let login = try #require(page.items.first { $0.url.hasSuffix("/login") })

        let created = try await connection.client.callTool(
            name: "create_mock_from_request",
            arguments: ["request_id": .string(login.id)]
        )
        let mock = try decode(MockDetail.self, from: created)

        #expect(mock.body?.contains("access_token") == true)
        #expect(!text(of: created).contains("demo-access"))
    }

    @Test("Without a device, or with one that went away, the tools answer with error results")
    func noDeviceAndDisconnected() async throws {
        let settings = AgentAccessSettings.inMemory(mode: .all)
        let none = try await connect(access: CompanionAgentAccess.withoutDevice(settings: settings), settings: settings)
        let gone = try await connect(isConnected: false)

        let device = try await none.client.callTool(name: "get_device")
        let list = try await gone.client.callTool(name: "list_requests")
        let mockingOff = try await gone.client.callTool(
            name: "set_mocking_enabled",
            arguments: ["enabled": false]
        )

        #expect(device.isError)
        #expect(text(of: device) == "No device is open in Sentinel Companion.")
        #expect(!list.isError)
        #expect(mockingOff.isError)
        #expect(text(of: mockingOff) == "The device is disconnected.")
    }

    @Test("Read tools are marked read-only, delete_mock destructive, and none reaches beyond the device")
    func annotations() async throws {
        let connection = try await connect()

        let tools = try await connection.client.listTools().tools
        let readOnly = Set(tools.filter { $0.annotations.readOnlyHint == true }.map(\.name))
        let destructive = Set(tools.filter { $0.annotations.destructiveHint == true }.map(\.name))
        let idempotent = Set(tools.filter { $0.annotations.idempotentHint == true }.map(\.name))

        #expect(readOnly == [
            "get_device",
            "list_requests",
            "get_request",
            "get_request_body",
            "list_log_messages",
            "get_log_message",
            "list_mocks",
            "get_mock"
        ])
        #expect(destructive == ["delete_mock"])
        #expect(idempotent == ["set_mock_enabled", "set_mocking_enabled"])
        #expect(tools.allSatisfy { $0.annotations.openWorldHint == false })
    }

    @Test("Sharing switched off answers with an error result")
    func sharingOff() async throws {
        let connection = try await connect()
        connection.settings.mode = .off

        let result = try await connection.client.callTool(name: "list_mocks")

        #expect(result.isError)
        #expect(text(of: result) == "Sharing with agents is off in Sentinel Companion.")
    }

    // MARK: - Helpers

    private struct Connection {
        let client: Client
        let server: Server
        let settings: AgentAccessSettings
    }

    private func connect(
        mode: AgentAccessSettings.SharingMode = .all,
        sharedURLs: Set<String> = [],
        isConnected: Bool = true
    ) async throws -> Connection {
        let settings = AgentAccessSettings.inMemory(mode: mode)
        let access = CompanionAgentAccess.demo(
            settings: settings,
            sharedURLs: sharedURLs,
            isConnected: isConnected
        )
        return try await connect(access: access, settings: settings)
    }

    private func connect(access: CompanionAgentAccess, settings: AgentAccessSettings) async throws -> Connection {
        let server = Server(name: "Test", version: "1.0")
        await AgentTools.register(on: server, access: access)
        let transports = InMemoryTransport.makePair()
        try await server.start(transport: transports.server)
        let client = Client(name: "Tests", version: "1.0")
        try await client.connect(transport: transports.client)
        return Connection(
            client: client,
            server: server,
            settings: settings
        )
    }

    private func expectInvalid(
        _ connection: Connection,
        _ tool: String,
        _ arguments: [String: Value],
        _ message: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        await #expect(throws: MCPError.invalidParams(message), sourceLocation: sourceLocation) {
            try await connection.client.callTool(name: tool, arguments: arguments)
        }
    }

    private func requests(_ connection: Connection) async throws -> Page<RequestRow> {
        try decode(Page<RequestRow>.self, from: try await connection.client.callTool(name: "list_requests"))
    }

    private func text(of result: CallTool.Result) -> String {
        result.content.compactMap(\.textValue).joined()
    }

    private func decode<Answer: Decodable>(_ type: Answer.Type, from result: CallTool.Result) throws -> Answer {
        try JSONDecoder().decode(type, from: Data(text(of: result).utf8))
    }
}

// MARK: - Answers

private struct Page<Item: Decodable>: Decodable {
    let items: [Item]
    let more: Int
}

private struct RequestRow: Decodable {
    let id: String
    let url: String
}

private struct MessageRow: Decodable {
    let id: String
}

private struct DeviceAnswer: Decodable {
    let appName: String
    let requestCount: Int
    let sharingMode: String
}

private struct MockRow: Decodable {
    let id: String
    let name: String
    let isEnabled: Bool
    let isEditable: Bool
}

private struct MockDetail: Decodable {
    let statusCode: Int?
    let headers: [String: String]?
    let body: String?
}

private struct BodyAnswer: Decodable {
    let part: String
    let text: String?
    let isCutOff: Bool
    let note: String?
}

private struct MockList: Decodable {
    let isMockingEnabled: Bool
    let mocks: [MockRow]
}
