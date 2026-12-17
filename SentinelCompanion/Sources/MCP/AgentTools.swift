//
//  AgentTools.swift
//  SentinelCompanion
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import MCP
import SentinelCompanionKit

/// The tools Sentinel Companion offers AI agents. Each one turns its arguments into a call on
/// ``CompanionAgentAccess`` and the answer into JSON text, and keeps no state. A failure the agent can act on
/// is an error result; only bad arguments are JSON-RPC errors.
enum AgentTools {

    static let instructions = """
        Sentinel Companion shows the network requests and log messages of an app running on a device or in the \
        Simulator, and manages the app's API mocks. You see only what the developer chose to share, with secrets \
        masked as "•••• (redacted, N characters)". List requests and log messages first, then read the ones you \
        need by ID. Fetch a body with get_request_body only when the headers and status aren't enough.
        """

    static func register(on server: Server, access: CompanionAgentAccess) async {
        for tool in all {
            let run = tool.run
            let known = AgentSchema.propertyNames(of: tool.definition.inputSchema)
            await server.addTool(tool.definition) { arguments, _ in
                // A misspelt filter would otherwise be dropped and the agent would get everything.
                if let unknown = arguments.keys.sorted().first(where: { !known.contains($0) }) {
                    throw AgentArguments.invalid(unknown, "Unknown argument.")
                }
                return try await run(AgentArguments(arguments), access)
            }
        }
    }
}

// MARK: - Running

/// A tool's definition and what it does.
struct AgentTool: Sendable {
    let definition: Tool
    let run: @Sendable (AgentArguments, CompanionAgentAccess) async throws -> CallTool.Result
}

extension AgentTools {

    /// Runs `body` on the main actor, where the facade lives, and turns its answer into text or its error into
    /// an error result. A bad argument is thrown as `invalidParams`.
    static func answer<Answer: Encodable & Sendable>(
        _ access: CompanionAgentAccess,
        _ body: @escaping @MainActor @Sendable (CompanionAgentAccess) throws -> Answer
    ) async throws -> CallTool.Result {
        do {
            let answer = try await MainActor.run {
                try body(access)
            }
            return CallTool.Result.text(try encode(answer))
        } catch let error as AgentAccessError {
            if error.isInvalidArgument {
                throw MCPError.invalidParams(error.message)
            }
            return CallTool.Result.error(error.message)
        }
    }

    /// A sentence as it is; anything else as JSON.
    static func encode(_ answer: some Encodable) throws -> String {
        if let text = answer as? String {
            return text
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(answer), as: UTF8.self)
    }
}

// MARK: - Tools

extension AgentTools {

    static let all: [AgentTool] = [
        getDevice,
        listRequests,
        getRequest,
        getRequestBody,
        listLogMessages,
        getLogMessage,
        listMocks,
        getMock,
        createMock,
        createMockFromRequest,
        updateMock,
        setMockEnabled,
        setMockingEnabled,
        deleteMock
    ]

    static let getDevice = AgentTool(
        definition: Tool(
            name: "get_device",
            description: "The app and device open in Sentinel Companion: names, versions, whether it's connected, how many requests and log messages were captured and are shared, whether the view is paused and whether API mocking is on.",
            inputSchema: AgentSchema.object([:]),
            annotations: [.readOnly, .closedWorld]
        ),
        run: { _, access in
            try await AgentTools.answer(access) { try $0.device() }
        }
    )

    static let listRequests = AgentTool(
        definition: Tool(
            name: "list_requests",
            description: "The captured network requests, newest first: ID, time, method, URL, status or error, duration, response size and the mock that answered. No headers or bodies. Says how many more match than were returned. Secrets are masked. In Selected mode only entries the developer marked are listed.",
            inputSchema: AgentSchema.object([
                "method": AgentSchema.string("Only this HTTP method, such as GET."),
                "host": AgentSchema.string("Only this host, such as api.example.com."),
                "path_contains": AgentSchema.string("Only URLs whose path contains this text."),
                "status": AgentSchema.stringOrInteger("A status code such as 404, or a range such as 400-499."),
                "errors_only": AgentSchema.boolean("Only requests that failed or answered 400 or more."),
                "mocked_only": AgentSchema.boolean("Only requests an API mock answered."),
                "search": AgentSchema.string("Text to find in the method or URL. Bodies aren't searched."),
                "since": AgentSchema.string("An ISO 8601 time, or the ID of a request to list the ones after."),
                "limit": AgentSchema.integer("How many to return; 50 by default, at most 200.")
            ]),
            annotations: [.readOnly, .closedWorld]
        ),
        run: { arguments, access in
            let query = try arguments.requestQuery()
            return try await AgentTools.answer(access) { try $0.requests(query) }
        }
    )

    static let getRequest = AgentTool(
        definition: Tool(
            name: "get_request",
            description: "One request's headers, timing, body sizes and content types, error, and a cURL command without the body. Bodies aren't included; use get_request_body.",
            inputSchema: AgentSchema.object(
                ["id": AgentSchema.string("The request's ID from list_requests.")],
                required: ["id"]
            ),
            annotations: [.readOnly, .closedWorld]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            return try await AgentTools.answer(access) { try $0.request(id: id) }
        }
    )

    static let getRequestBody = AgentTool(
        definition: Tool(
            name: "get_request_body",
            description: "One body of a request, the request's or the response's, as text with JSON pretty-printed; a binary body is described instead. Fetch a body only when the headers and status from get_request aren't enough, and keep max_bytes small.",
            inputSchema: AgentSchema.object(
                [
                    "id": AgentSchema.string("The request's ID from list_requests."),
                    "part": AgentSchema.enumeration(["request", "response"], "Which body."),
                    "max_bytes": AgentSchema.integer("Where to cut the body off; 16384 by default, at most 1048576.")
                ],
                required: ["id", "part"]
            ),
            annotations: [.readOnly, .closedWorld]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            let part = try arguments.bodyPart()
            let maxBytes = try arguments.int("max_bytes")
            return try await AgentTools.answer(access) {
                try $0.requestBody(
                    id: id,
                    part: part,
                    maxBytes: maxBytes
                )
            }
        }
    )

    static let listLogMessages = AgentTool(
        definition: Tool(
            name: "list_log_messages",
            description: "The app's captured log messages, newest first: ID, time, level, label and the first 300 characters of the text. Says how many more match than were returned. Secrets are masked. In Selected mode only entries the developer marked are listed.",
            inputSchema: AgentSchema.object([
                "min_level": AgentSchema.enumeration(
                    ["trace", "debug", "info", "notice", "warning", "error", "critical"],
                    "Only messages at this level or above."
                ),
                "label": AgentSchema.string("Only messages with this label."),
                "search": AgentSchema.string("Text to find in the message or its label."),
                "since": AgentSchema.string("An ISO 8601 time, or the ID of a message to list the ones after."),
                "limit": AgentSchema.integer("How many to return; 50 by default, at most 200.")
            ]),
            annotations: [.readOnly, .closedWorld]
        ),
        run: { arguments, access in
            let query = try arguments.logQuery()
            return try await AgentTools.answer(access) { try $0.logMessages(query) }
        }
    )

    static let getLogMessage = AgentTool(
        definition: Tool(
            name: "get_log_message",
            description: "One log message: its whole text, its metadata, and the file, line and function it was logged from.",
            inputSchema: AgentSchema.object(
                ["id": AgentSchema.string("The message's ID from list_log_messages.")],
                required: ["id"]
            ),
            annotations: [.readOnly, .closedWorld]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            return try await AgentTools.answer(access) { try $0.logMessage(id: id) }
        }
    )

    static let listMocks = AgentTool(
        definition: Tool(
            name: "list_mocks",
            description: "The app's API mocks: ID, name, group, whether it's on, method, URL pattern, response, delay and whether it can be edited (mocks defined in the app's code can only be switched on or off); and whether mocking is on at all.",
            inputSchema: AgentSchema.object([:]),
            annotations: [.readOnly, .closedWorld]
        ),
        run: { _, access in
            try await AgentTools.answer(access) { try $0.mocks() }
        }
    )

    static let getMock = AgentTool(
        definition: Tool(
            name: "get_mock",
            description: "One mock with its response headers and body.",
            inputSchema: AgentSchema.object(
                ["id": AgentSchema.string("The mock's ID from list_mocks.")],
                required: ["id"]
            ),
            annotations: [.readOnly, .closedWorld]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            return try await AgentTools.answer(access) { try $0.mock(id: id) }
        }
    )

    static let createMock = AgentTool(
        definition: Tool(
            name: "create_mock",
            description: "Creates an API mock on the device: it answers requests whose method and URL match with the given status, headers and body, or fails them with a network error, after the delay. It starts on unless enabled is false, and switches off mocks for the same endpoint.",
            inputSchema: AgentSchema.object(AgentSchema.mockProperties, required: ["name", "url_pattern"]),
            annotations: [.closedWorld]
        ),
        run: { arguments, access in
            let fields = try arguments.mockFields()
            return try await AgentTools.answer(access) { try $0.createMock(fields) }
        }
    )

    static let createMockFromRequest = AgentTool(
        definition: Tool(
            name: "create_mock_from_request",
            description: "Creates a mock that answers like a captured request was answered: the same method and path, status, headers and full response body, which you don't need to fetch first. Any field given overrides the captured one. The request must be shared.",
            inputSchema: AgentSchema.object(
                AgentSchema.mockProperties.merging(
                    ["request_id": AgentSchema.string("The request's ID from list_requests.")]
                ) { _, new in new },
                required: ["request_id"]
            ),
            annotations: [.closedWorld]
        ),
        run: { arguments, access in
            let requestID = try arguments.requiredString("request_id")
            let fields = try arguments.mockFields()
            return try await AgentTools.answer(access) { try $0.createMock(fromRequest: requestID, fields: fields) }
        }
    )

    static let updateMock = AgentTool(
        definition: Tool(
            name: "update_mock",
            description: "Changes the fields given of a mock made on the device; the others keep their values. A header or body still holding a masked value keeps its real value.",
            inputSchema: AgentSchema.object(
                AgentSchema.mockProperties.merging(
                    ["id": AgentSchema.string("The mock's ID from list_mocks.")]
                ) { _, new in new },
                required: ["id"]
            ),
            annotations: [.closedWorld]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            let fields = try arguments.mockFields()
            return try await AgentTools.answer(access) { try $0.updateMock(id: id, fields: fields) }
        }
    )

    static let setMockEnabled = AgentTool(
        definition: Tool(
            name: "set_mock_enabled",
            description: "Switches one mock on or off. Switching one on switches off the mocks for the same endpoint.",
            inputSchema: AgentSchema.object(
                [
                    "id": AgentSchema.string("The mock's ID from list_mocks."),
                    "enabled": AgentSchema.boolean("On or off.")
                ],
                required: ["id", "enabled"]
            ),
            annotations: [.idempotent, .closedWorld]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            let isEnabled = try arguments.requiredBool("enabled")
            return try await AgentTools.answer(access) { try $0.setMockEnabled(id: id, isEnabled: isEnabled) }
        }
    )

    static let setMockingEnabled = AgentTool(
        definition: Tool(
            name: "set_mocking_enabled",
            description: "Switches API mocking on or off as a whole; while it's off, no mock answers.",
            inputSchema: AgentSchema.object(
                ["enabled": AgentSchema.boolean("On or off.")],
                required: ["enabled"]
            ),
            annotations: [.idempotent, .closedWorld]
        ),
        run: { arguments, access in
            let isEnabled = try arguments.requiredBool("enabled")
            return try await AgentTools.answer(access) { try $0.setMockingEnabled(isEnabled) }
        }
    )

    static let deleteMock = AgentTool(
        definition: Tool(
            name: "delete_mock",
            description: "Deletes a mock made on the device. Mocks defined in the app's code can't be deleted.",
            inputSchema: AgentSchema.object(
                ["id": AgentSchema.string("The mock's ID from list_mocks.")],
                required: ["id"]
            ),
            annotations: [.destructive, .closedWorld]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            return try await AgentTools.answer(access) { try $0.deleteMock(id: id) }
        }
    )
}

// MARK: - Schemas

/// The pieces of the tools' input schemas.
enum AgentSchema {

    static let mockProperties: [String: Value] = [
        "name": string("The name shown in the mock list."),
        "group": string("The group the mock is listed in; empty for none."),
        "method": string("ANY, GET, POST, PUT, PATCH, DELETE, HEAD or OPTIONS. ANY by default."),
        "match_kind": enumeration(["wildcard", "regex"], "How url_pattern matches; wildcard by default."),
        "url_pattern": string("A wildcard pattern matching the end of the URL, where * stands for any text, such as /api/v2/products*; or a regular expression matched anywhere in the URL."),
        "status_code": integer("The response's status, 100 to 599; 200 by default."),
        "headers": stringMap("The response's headers."),
        "body": string("The response's body, usually JSON."),
        "network_error": enumeration(
            [
                "notConnectedToInternet",
                "timedOut",
                "cannotConnectToHost",
                "cannotFindHost",
                "networkConnectionLost",
                "secureConnectionFailed"
            ],
            "Fail the request with this error instead of answering; not together with status_code."
        ),
        "delay": number("Seconds to wait before answering, 0 to 3600."),
        "enabled": boolean("Whether the mock is on; on by default for a new mock.")
    ]

    static func object(_ properties: [String: Value], required: [String] = []) -> Value {
        var schema: [String: Value] = [
            "type": Value.string("object"),
            "properties": Value.object(properties)
        ]
        if !required.isEmpty {
            schema["required"] = Value.array(required.map(Value.string))
        }
        return Value.object(schema)
    }

    static func string(_ description: String) -> Value {
        property("string", description)
    }

    static func integer(_ description: String) -> Value {
        property("integer", description)
    }

    static func number(_ description: String) -> Value {
        property("number", description)
    }

    static func boolean(_ description: String) -> Value {
        property("boolean", description)
    }

    static func enumeration(_ cases: [String], _ description: String) -> Value {
        Value.object([
            "type": Value.string("string"),
            "enum": Value.array(cases.map(Value.string)),
            "description": Value.string(description)
        ])
    }

    static func stringOrInteger(_ description: String) -> Value {
        Value.object([
            "type": Value.array([Value.string("string"), Value.string("integer")]),
            "description": Value.string(description)
        ])
    }

    static func stringMap(_ description: String) -> Value {
        Value.object([
            "type": Value.string("object"),
            "additionalProperties": Value.object(["type": Value.string("string")]),
            "description": Value.string(description)
        ])
    }

    static func propertyNames(of schema: Value) -> Set<String> {
        Set((schema.objectValue?["properties"]?.objectValue ?? [:]).keys)
    }

    private static func property(_ type: String, _ description: String) -> Value {
        Value.object([
            "type": Value.string(type),
            "description": Value.string(description)
        ])
    }
}

// MARK: - Arguments

/// A tool call's arguments. A missing required argument, or one of the wrong type, is `invalidParams` naming it.
struct AgentArguments: Sendable {

    let values: [String: Value]

    init(_ values: [String: Value]) {
        self.values = values
    }

    func string(_ name: String) throws -> String? {
        guard let value = present(name) else { return nil }
        guard let string = value.stringValue else { throw Self.invalid(name, "Expected a string.") }
        return string
    }

    func requiredString(_ name: String) throws -> String {
        guard let string = try string(name) else { throw Self.invalid(name, "Required.") }
        return string
    }

    func int(_ name: String) throws -> Int? {
        guard let value = present(name) else { return nil }
        if let int = value.intValue {
            return int
        }
        // Some clients send every number as a double.
        if let double = value.doubleValue, double.rounded() == double, abs(double) < 1e15 {
            return Int(double)
        }
        throw Self.invalid(name, "Expected a whole number.")
    }

    func double(_ name: String) throws -> Double? {
        guard let value = present(name) else { return nil }
        guard let number = value.numberValue else { throw Self.invalid(name, "Expected a number.") }
        return number
    }

    func bool(_ name: String) throws -> Bool? {
        guard let value = present(name) else { return nil }
        guard let bool = value.boolValue else { throw Self.invalid(name, "Expected true or false.") }
        return bool
    }

    func requiredBool(_ name: String) throws -> Bool {
        guard let bool = try bool(name) else { throw Self.invalid(name, "Required.") }
        return bool
    }

    func stringMap(_ name: String) throws -> [String: String]? {
        guard let value = present(name) else { return nil }
        guard let object = value.objectValue else { throw Self.invalid(name, "Expected an object of strings.") }
        var map: [String: String] = [:]
        for (key, value) in object {
            guard let string = value.stringValue else { throw Self.invalid("\(name).\(key)", "Expected a string.") }
            map[key] = string
        }
        return map
    }

    /// The argument, or `nil` when it's missing or `null`.
    private func present(_ name: String) -> Value? {
        guard let value = values[name], !value.isNull else { return nil }
        return value
    }

    /// In the facade's form, so every bad argument reads the same.
    static func invalid(_ name: String, _ reason: String) -> MCPError {
        MCPError.invalidParams(AgentAccessError.invalidArgument(name, reason).message)
    }
}

extension AgentArguments {

    func requestQuery() throws -> AgentRequestQuery {
        var query = AgentRequestQuery()
        query.method = try string("method")
        query.host = try string("host")
        query.pathContains = try string("path_contains")
        // A code may come as a number.
        if values["status"]?.numberValue != nil {
            query.status = try int("status").map(String.init)
        } else {
            query.status = try string("status")
        }
        query.errorsOnly = try bool("errors_only") ?? false
        query.mockedOnly = try bool("mocked_only") ?? false
        query.search = try string("search")
        query.since = try string("since")
        query.limit = try int("limit")
        return query
    }

    func logQuery() throws -> AgentLogQuery {
        var query = AgentLogQuery()
        query.minLevel = try string("min_level")
        query.label = try string("label")
        query.search = try string("search")
        query.since = try string("since")
        query.limit = try int("limit")
        return query
    }

    func bodyPart() throws -> AgentBodyPart {
        let name = try requiredString("part")
        guard let part = AgentBodyPart(rawValue: name) else {
            throw Self.invalid("part", "Expected request or response.")
        }
        return part
    }

    func mockFields() throws -> AgentMockFields {
        var fields = AgentMockFields()
        fields.name = try string("name")
        fields.group = try string("group")
        fields.method = try string("method")
        fields.matchKind = try string("match_kind")
        fields.urlPattern = try string("url_pattern")
        fields.statusCode = try int("status_code")
        fields.headers = try stringMap("headers")
        fields.body = try string("body")
        fields.networkError = try string("network_error")
        fields.delay = try double("delay")
        fields.enabled = try bool("enabled")
        return fields
    }
}
