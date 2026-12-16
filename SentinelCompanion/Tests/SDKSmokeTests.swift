//
//  SDKSmokeTests.swift
//  SentinelCompanionAppTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import MCP
import Testing

/// The SDK's parts the Companion relies on, in memory. Fails first when an SDK update changes them.
@Suite("MCP SDK")
struct SDKSmokeTests {

    @Test("A tool registered on a server answers a client in memory")
    func roundTrip() async throws {
        let server = Server(name: "Smoke", version: "1.0")
        await server.addTool(
            Tool(
                name: "echo",
                description: "Echoes the text.",
                inputSchema: ["type": "object"]
            )
        ) { arguments, _ in
            CallTool.Result.text(arguments["text"]?.stringValue ?? "")
        }
        let transports = InMemoryTransport.makePair()
        try await server.start(transport: transports.server)
        let client = Client(name: "Smoke", version: "1.0")
        try await client.connect(transport: transports.client)

        let result = try await client.callTool(name: "echo", arguments: ["text": "hello"])

        #expect(result.content.compactMap(\.textValue) == ["hello"])
        #expect(!result.isError)
        await client.disconnect()
        await server.stop()
    }
}
