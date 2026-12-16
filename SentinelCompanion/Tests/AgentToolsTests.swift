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
        #expect(text(of: body).contains("password"))
        #expect(!text(of: body).contains("hunter2"))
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

    @Test("Bad arguments are protocol errors, not results")
    func badArguments() async throws {
        let connection = try await connect()

        await #expect(throws: (any Error).self) {
            try await connection.client.callTool(name: "get_request")
        }
        await #expect(throws: (any Error).self) {
            try await connection.client.callTool(
                name: "list_requests",
                arguments: ["status": "4xx"]
            )
        }
        await #expect(throws: (any Error).self) {
            try await connection.client.callTool(
                name: "get_request_body",
                arguments: [
                    "id": .string(UUID().uuidString),
                    "part": "headers"
                ]
            )
        }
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
        #expect(text(of: switched).contains(#""isEnabled" : false"#))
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

    private func connect(mode: AgentAccessSettings.SharingMode = .all) async throws -> Connection {
        let settings = AgentAccessSettings.inMemory(mode: mode)
        let access = CompanionAgentAccess.demo(settings: settings)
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
    let isEditable: Bool
}

private struct MockList: Decodable {
    let isMockingEnabled: Bool
    let mocks: [MockRow]
}
