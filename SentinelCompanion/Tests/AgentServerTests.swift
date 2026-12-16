//
//  AgentServerTests.swift
//  SentinelCompanionAppTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import Network
@_spi(AgentTesting) import SentinelCompanionKit
import Testing
@testable import SentinelCompanion

@MainActor
@Suite("Agent server", .serialized)
struct AgentServerTests {

    @Test("The server listens on 127.0.0.1 while sharing is on, and stops when it's off")
    func followsMode() async throws {
        let (server, settings) = makeServer(mode: .off)
        server.followSettings()
        defer { server.stop() }

        #expect(settings.serverStatus == .stopped)
        settings.mode = .all
        let port = try await waitForPort(settings)
        settings.mode = .off

        #expect(port > 0)
        #expect(settings.serverStatus == .stopped)
        #expect(settings.serverURL == nil)
    }

    @Test("A port in use is skipped for the next one")
    func nextPort() async throws {
        let (first, firstSettings) = makeServer(mode: .all)
        first.followSettings()
        let taken = try await waitForPort(firstSettings)
        defer { first.stop() }

        let (second, secondSettings) = makeServer(mode: .all, ports: [taken, 0])
        second.followSettings()
        let port = try await waitForPort(secondSettings)
        defer { second.stop() }

        #expect(port != taken)
    }

    @Test("With every port in use, the server fails and sharing goes back to off")
    func noFreePort() async throws {
        let (first, firstSettings) = makeServer(mode: .all)
        first.followSettings()
        let taken = try await waitForPort(firstSettings)
        defer { first.stop() }

        let (second, secondSettings) = makeServer(mode: .all, ports: [taken])
        second.followSettings()
        defer { second.stop() }
        try await waitUntil {
            if case .failed = secondSettings.serverStatus {
                return true
            }
            return false
        }

        #expect(secondSettings.mode == .off)
        #expect(secondSettings.serverURL == nil)
    }

    @Test("A restart right after serving, or a quick off and on, keeps the port")
    func keepsPort() async throws {
        let (first, firstSettings) = makeServer(mode: .all)
        first.followSettings()
        let port = try await waitForPort(firstSettings)
        first.stop()

        let (server, settings) = makeServer(mode: .all, ports: [port, 0])
        server.followSettings()
        defer { server.stop() }
        let restarted = try await waitForPort(settings)
        _ = try await initialize(port: restarted, token: settings.token)
        settings.mode = .off
        settings.mode = .all
        let reopened = try await waitForPort(settings)

        #expect(restarted == port)
        #expect(reopened == port)
    }

    @Test("Requests without the token, or outside /mcp, are refused")
    func refused() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }

        let (_, noToken) = try await post(port: port, token: nil, body: initializeBody)
        let (_, wrongToken) = try await post(port: port, token: "wrong", body: initializeBody)
        let (_, wrongPath) = try await post(
            port: port,
            path: "/other",
            token: settings.token,
            body: initializeBody
        )
        let (_, trailingSlash) = try await post(
            port: port,
            path: "/mcp/",
            token: settings.token,
            body: initializeBody
        )
        let oldToken = settings.token
        settings.regenerateToken()
        let (_, regenerated) = try await post(port: port, token: oldToken, body: initializeBody)

        #expect(noToken.statusCode == 401)
        #expect(noToken.value(forHTTPHeaderField: "WWW-Authenticate") == "Bearer")
        #expect(wrongToken.statusCode == 401)
        #expect(wrongPath.statusCode == 404)
        #expect(trailingSlash.statusCode == 404)
        #expect(regenerated.statusCode == 401)
    }

    @Test("A missing, malformed or wrong token gets the same 401, which repeats nothing it was sent")
    func sameUnauthorized() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }

        let missing = await exchange(port: port, rawRequest(port: port, authorization: nil))
        let malformed = await exchange(port: port, rawRequest(port: port, authorization: "Basic c2VjcmV0LWd1ZXNz"))
        let empty = await exchange(port: port, rawRequest(port: port, authorization: "Bearer "))
        let wrong = await exchange(port: port, rawRequest(port: port, authorization: "Bearer secret-guess"))

        #expect(missing.hasPrefix("HTTP/1.1 401 "))
        #expect(missing.contains("\r\nWWW-Authenticate: Bearer\r\n"))
        #expect(malformed == missing)
        #expect(empty == missing)
        #expect(wrong == missing)
        #expect(!wrong.contains("secret-guess"))
        #expect(!malformed.contains("c2VjcmV0LWd1ZXNz"))
    }

    @Test("A request from a page on another port, or naming another host, is refused")
    func foreignOrigins() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }
        let authorization = "Bearer \(settings.token)"
        let otherPort = port == 1 ? 2 : 1

        let sameOrigin = await exchange(
            port: port,
            rawRequest(
                port: port,
                authorization: authorization,
                extraHeaders: ["Origin: http://localhost:\(port)"]
            )
        )
        let otherOrigin = await exchange(
            port: port,
            rawRequest(
                port: port,
                authorization: authorization,
                extraHeaders: ["Origin: http://127.0.0.1:\(otherPort)"]
            )
        )
        let otherHost = await exchange(
            port: port,
            rawRequest(
                port: port,
                host: "attacker.example:\(port)",
                authorization: authorization
            )
        )
        let otherHostPort = await exchange(
            port: port,
            rawRequest(
                port: port,
                host: "127.0.0.1:\(otherPort)",
                authorization: authorization
            )
        )

        #expect(sameOrigin.hasPrefix("HTTP/1.1 200 "))
        #expect(otherOrigin.hasPrefix("HTTP/1.1 403 "))
        #expect(otherHost.hasPrefix("HTTP/1.1 421 "))
        #expect(otherHostPort.hasPrefix("HTTP/1.1 421 "))
    }

    @Test("A preflight is never answered with CORS headers")
    func noCORS() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }
        let preflight = [
            "Origin: http://localhost:\(port)",
            "Access-Control-Request-Method: POST",
            "Access-Control-Request-Headers: authorization, content-type"
        ]

        let anonymous = await exchange(
            port: port,
            rawRequest(
                port: port,
                method: "OPTIONS",
                authorization: nil,
                extraHeaders: preflight,
                body: nil
            )
        )
        let authorized = await exchange(
            port: port,
            rawRequest(
                port: port,
                method: "OPTIONS",
                authorization: "Bearer \(settings.token)",
                extraHeaders: preflight,
                body: nil
            )
        )

        #expect(anonymous.hasPrefix("HTTP/1.1 401 "))
        #expect(authorized.hasPrefix("HTTP/1.1 4"))
        #expect(!anonymous.lowercased().contains("access-control-"))
        #expect(!authorized.lowercased().contains("access-control-"))
    }

    @Test("A client starts a session and calls a tool")
    func session() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }

        let session = try await initialize(port: port, token: settings.token)
        let (body, response) = try await post(
            port: port,
            token: settings.token,
            session: session,
            body: #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_device","arguments":{}}}"#
        )

        #expect(response.statusCode == 200)
        #expect(body.contains("Demo App"))
    }

    @Test("Ending a session forgets it")
    func endSession() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }
        let session = try await initialize(port: port, token: settings.token)

        let (_, deleted) = try await send(
            "DELETE",
            port: port,
            token: settings.token,
            session: session,
            body: nil
        )
        let (_, after) = try await post(
            port: port,
            token: settings.token,
            session: session,
            body: #"{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{}}"#
        )
        let (_, unknown) = try await post(
            port: port,
            token: settings.token,
            session: SessionInfo(id: "nope", protocolVersion: session.protocolVersion),
            body: #"{"jsonrpc":"2.0","id":4,"method":"tools/list","params":{}}"#
        )

        #expect((200..<300).contains(deleted.statusCode))
        #expect(after.statusCode == 404)
        #expect(unknown.statusCode == 404)
    }

    @Test("A new token ends the sessions started with the old one")
    func tokenEndsSessions() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }
        let session = try await initialize(port: port, token: settings.token)

        settings.regenerateToken()
        let (_, after) = try await post(
            port: port,
            token: settings.token,
            session: session,
            body: #"{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{}}"#
        )

        #expect(after.statusCode == 404)
        #expect(settings.serverStatus == .listening(port: port))
    }

    @Test("A client that leaves a stream frees it for the next one")
    func clientLeavesStream() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }
        let session = try await initialize(port: port, token: settings.token)
        let streamRequest = rawRequest(
            port: port,
            method: "GET",
            authorization: "Bearer \(settings.token)",
            extraHeaders: [
                "Accept: text/event-stream",
                "Mcp-Session-Id: \(session.id)",
                "MCP-Protocol-Version: \(session.protocolVersion)"
            ],
            body: nil
        )

        let first = RawConnection(port: port)
        await first.send(streamRequest)
        let firstHead = await first.readHead()
        // The session allows one GET stream, so another is refused while the first is open.
        let second = RawConnection(port: port)
        await second.send(streamRequest)
        let secondHead = await second.readHead()
        second.cancel()
        // A client that closes its end politely, rather than resetting the connection.
        await first.finishSending()
        defer { first.cancel() }
        var reopened = ""
        for _ in 0..<250 {
            let next = RawConnection(port: port)
            await next.send(streamRequest)
            reopened = await next.readHead()
            next.cancel()
            if !reopened.hasPrefix("HTTP/1.1 409 ") {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(firstHead.hasPrefix("HTTP/1.1 200 "))
        #expect(firstHead.contains("Content-Type: text/event-stream"))
        #expect(!firstHead.contains("Content-Length"))
        #expect(secondHead.hasPrefix("HTTP/1.1 409 "))
        #expect(reopened.hasPrefix("HTTP/1.1 200 "))
    }

    @Test("A connection whose request doesn't arrive in time is closed")
    func readTimeout() async throws {
        let (server, settings) = makeServer(mode: .all, readTimeout: .milliseconds(300))
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }
        let clock = ContinuousClock()
        let start = clock.now

        let connection = RawConnection(port: port)
        await connection.send("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n")
        let answer = await connection.readAll(timeout: .seconds(5))
        let elapsed = clock.now - start

        #expect(answer.isEmpty)
        #expect(elapsed < .seconds(4))
        try await waitUntil { server.connectionCount == 0 }
    }

    @Test("Connections past the limit are refused")
    func connectionLimit() async throws {
        let (server, settings) = makeServer(mode: .all, maximumConnections: 2)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }

        let idle = [RawConnection(port: port), RawConnection(port: port)]
        for connection in idle {
            await connection.send("POST /mcp HTTP/1.1\r\n")
        }
        try await waitUntil { server.connectionCount == 2 }
        let refusedConnection = RawConnection(port: port)
        await refusedConnection.send(rawRequest(port: port, authorization: nil))
        let refused = await refusedConnection.readHead()
        refusedConnection.cancel()
        for connection in idle {
            connection.cancel()
        }
        try await waitUntil { server.connectionCount == 0 }
        let accepted = await exchange(port: port, rawRequest(port: port, authorization: nil))

        #expect(refused.hasPrefix("HTTP/1.1 503 "))
        #expect(accepted.hasPrefix("HTTP/1.1 401 "))
    }

    @Test("Past the session limit, the least recently used session ends")
    func sessionLimit() async throws {
        let (server, settings) = makeServer(mode: .all, maximumSessions: 2)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }
        let first = try await initialize(port: port, token: settings.token)
        let second = try await initialize(port: port, token: settings.token)
        let (_, firstUsed) = try await post(
            port: port,
            token: settings.token,
            session: first,
            body: #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#
        )

        let third = try await initialize(port: port, token: settings.token)
        var statuses: [Int] = []
        for session in [first, second, third] {
            let (_, response) = try await post(
                port: port,
                token: settings.token,
                session: session,
                body: #"{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{}}"#
            )
            statuses.append(response.statusCode)
        }

        #expect(firstUsed.statusCode == 200)
        #expect(statuses == [200, 404, 200])
    }

    @Test("A request without the token, or for another path, is refused before its body arrives")
    func refusedBeforeBody() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }
        let largeHead = { (path: String) in
            "POST \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nContent-Type: application/json\r\nContent-Length: 4000000\r\n\r\n{"
        }

        let anonymous = RawConnection(port: port)
        await anonymous.send(largeHead("/mcp"))
        let unauthorized = await anonymous.readHead()
        anonymous.cancel()
        let elsewhere = RawConnection(port: port)
        await elsewhere.send(largeHead("/other"))
        let notFound = await elsewhere.readHead()
        elsewhere.cancel()

        #expect(unauthorized.hasPrefix("HTTP/1.1 401 "))
        #expect(notFound.hasPrefix("HTTP/1.1 404 "))
    }

    @Test("A refused request's answer arrives though its body wasn't read")
    func answerSurvivesUnreadBody() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { server.stop() }
        let head = [
            "POST /mcp HTTP/1.1",
            "Host: 127.0.0.1:\(port)",
            "Authorization: Bearer \(settings.token)",
            "Content-Type: application/json",
            "Content-Length: \(AgentHTTPRequestParser.maximumBodyBytes + 1)"
        ].joined(separator: "\r\n") + "\r\n\r\n"

        let connection = RawConnection(port: port)
        await connection.send(head + String(repeating: "x", count: 256 * 1024))
        let answer = await connection.readHead()
        connection.cancel()

        #expect(answer.hasPrefix("HTTP/1.1 413 "))
    }

    // MARK: - Helpers

    private struct SessionInfo {
        let id: String
        let protocolVersion: String
    }

    private let initializeBody = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"Tests","version":"1.0"}}}"#

    private func makeServer(
        mode: AgentAccessSettings.SharingMode,
        ports: [UInt16] = [0],
        readTimeout: Duration = .seconds(10),
        maximumConnections: Int = 32,
        maximumSessions: Int = 16
    ) -> (AgentServer, AgentAccessSettings) {
        let settings = AgentAccessSettings.inMemory(mode: mode)
        let server = AgentServer(
            settings: settings,
            access: CompanionAgentAccess.demo(settings: settings),
            ports: ports,
            readTimeout: readTimeout,
            maximumConnections: maximumConnections,
            maximumSessions: maximumSessions
        )
        return (server, settings)
    }

    private func waitForPort(_ settings: AgentAccessSettings) async throws -> UInt16 {
        for _ in 0..<250 {
            if case .listening(let port) = settings.serverStatus {
                return port
            }
            if case .failed(let message) = settings.serverStatus {
                Issue.record("The server failed: \(message)")
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("The server didn't start listening")
        throw CancellationError()
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<250 {
            if condition() {
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("The condition didn't hold in time")
    }

    /// Initialises a session and sends the `initialized` notification, as a client does.
    private func initialize(port: UInt16, token: String) async throws -> SessionInfo {
        let (body, response) = try await post(port: port, token: token, body: initializeBody)
        let id = try #require(response.value(forHTTPHeaderField: "Mcp-Session-Id"))
        let line = try #require(body.split(separator: "\n").first { $0.hasPrefix("data:") && $0.contains("{") || $0.hasPrefix("{") })
        let json = line.hasPrefix("data:") ? line.dropFirst(5) : line
        let message = try JSONDecoder().decode(InitializeAnswer.self, from: Data(json.utf8))
        let session = SessionInfo(id: id, protocolVersion: message.result.protocolVersion)
        let (_, notified) = try await post(
            port: port,
            token: token,
            session: session,
            body: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#
        )
        #expect(response.statusCode == 200)
        #expect(notified.statusCode == 202)
        return session
    }

    private func post(
        port: UInt16,
        path: String = "/mcp",
        token: String?,
        session: SessionInfo? = nil,
        body: String
    ) async throws -> (String, HTTPURLResponse) {
        try await send(
            "POST",
            port: port,
            path: path,
            token: token,
            session: session,
            body: body
        )
    }

    private func send(
        _ method: String,
        port: UInt16,
        path: String = "/mcp",
        token: String?,
        session: SessionInfo?,
        body: String?
    ) async throws -> (String, HTTPURLResponse) {
        let url = try #require(URL(string: "http://127.0.0.1:\(port)\(path)"))
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let session {
            request.setValue(session.id, forHTTPHeaderField: "Mcp-Session-Id")
            request.setValue(session.protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
        }
        request.httpBody = body.map { Data($0.utf8) }
        let (data, response) = try await URLSession.shared.data(for: request)
        let httpResponse = try #require(response as? HTTPURLResponse)
        return (String(decoding: data, as: UTF8.self), httpResponse)
    }

    /// A request as bytes, for the headers `URLSession` won't send as given.
    private func rawRequest(
        port: UInt16,
        method: String = "POST",
        host: String? = nil,
        authorization: String?,
        extraHeaders: [String] = [],
        body: String? = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"Tests","version":"1.0"}}}"#
    ) -> String {
        var lines = [
            "\(method) /mcp HTTP/1.1",
            "Host: \(host ?? "127.0.0.1:\(port)")",
            "Accept: application/json, text/event-stream"
        ]
        if let authorization {
            lines.append("Authorization: \(authorization)")
        }
        lines += extraHeaders
        if let body {
            lines.append("Content-Type: application/json")
            lines.append("Content-Length: \(body.utf8.count)")
        }
        return lines.joined(separator: "\r\n") + "\r\n\r\n" + (body ?? "")
    }

    /// Sends the request and reads the response head, closing the connection.
    private func exchange(port: UInt16, _ request: String) async -> String {
        let connection = RawConnection(port: port)
        await connection.send(request)
        let head = await connection.readHead()
        connection.cancel()
        return head
    }
}

private struct InitializeAnswer: Decodable {
    struct Result: Decodable {
        let protocolVersion: String
    }

    let result: Result
}

/// A TCP connection to the server that writes and reads raw bytes.
private final class RawConnection: Sendable {

    private let connection: NWConnection

    init(port: UInt16) {
        connection = NWConnection(
            host: NWEndpoint.Host.ipv4(IPv4Address.loopback),
            port: NWEndpoint.Port(rawValue: port) ?? NWEndpoint.Port.any,
            using: NWParameters.tcp
        )
        connection.start(queue: DispatchQueue(label: "AgentServerTests.RawConnection"))
    }

    func send(_ text: String) async {
        let connection = connection
        await withCheckedContinuation { continuation in
            connection.send(
                content: Data(text.utf8),
                completion: NWConnection.SendCompletion.contentProcessed { _ in
                    continuation.resume()
                }
            )
        }
    }

    /// The bytes up to the end of the response head, or all until the server closes.
    func readHead(timeout: Duration = .seconds(5)) async -> String {
        let headEnd = Data("\r\n\r\n".utf8)
        let received = await read(timeout: timeout) { $0.range(of: headEnd) != nil }
        let head = received.range(of: headEnd).map { received[..<$0.upperBound] } ?? received[...]
        return String(decoding: head, as: UTF8.self)
    }

    /// Everything until the server closes the connection.
    func readAll(timeout: Duration) async -> String {
        String(decoding: await read(timeout: timeout) { _ in false }, as: UTF8.self)
    }

    /// Closes the sending side, as a client that leaves cleanly does.
    func finishSending() async {
        let connection = connection
        await withCheckedContinuation { continuation in
            connection.send(
                content: nil,
                contentContext: NWConnection.ContentContext.finalMessage,
                isComplete: true,
                completion: NWConnection.SendCompletion.contentProcessed { _ in
                    continuation.resume()
                }
            )
        }
    }

    func cancel() {
        connection.cancel()
    }

    private func read(timeout: Duration, until isEnough: (Data) -> Bool) async -> Data {
        let connection = connection
        let deadline = Task {
            try await Task.sleep(for: timeout)
            connection.cancel()
        }
        defer { deadline.cancel() }
        var received = Data()
        while !isEnough(received) {
            let (data, isDone) = await withCheckedContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
                    continuation.resume(returning: (data, isComplete || error != nil))
                }
            }
            if let data {
                received.append(data)
            }
            if isDone {
                break
            }
        }
        return received
    }
}
