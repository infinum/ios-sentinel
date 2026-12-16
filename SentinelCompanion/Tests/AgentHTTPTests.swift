//
//  AgentHTTPTests.swift
//  SentinelCompanionAppTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import MCP
import Testing
@testable import SentinelCompanion

@Suite("Agent HTTP")
struct AgentHTTPTests {

    @Test("A whole request is read, with the query left off the path")
    func complete() throws {
        let data = request(
            "POST /mcp?debug=1 HTTP/1.1",
            headers: [
                "Host: 127.0.0.1:47654",
                "content-type: application/json",
                "Content-Length: 2"
            ],
            body: "{}"
        )

        guard case .request(let request) = AgentHTTPRequestParser.parse(data) else {
            Issue.record("Expected a request")
            return
        }

        #expect(request.method == "POST")
        #expect(request.path == "/mcp")
        #expect(request.value(forHeader: "Content-Type") == "application/json")
        #expect(request.body == Data("{}".utf8))
        #expect(request.mcpRequest.value(forHeader: "Content-Type") == "application/json")
        #expect(request.mcpRequest.body == Data("{}".utf8))
    }

    @Test("A request whose head hasn't all arrived waits for more")
    func incompleteHead() {
        let data = Data("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\n".utf8)

        #expect(isIncomplete(AgentHTTPRequestParser.parse(data)))
    }

    @Test("A request whose body hasn't all arrived waits for more")
    func incompleteBody() {
        let whole = request(
            "POST /mcp HTTP/1.1",
            headers: ["Content-Length: 10"],
            body: "0123456789"
        )

        #expect(isIncomplete(AgentHTTPRequestParser.parse(whole.dropLast(4))))
        guard case .request(let request) = AgentHTTPRequestParser.parse(whole) else {
            Issue.record("Expected a request")
            return
        }
        #expect(request.body.count == 10)
    }

    @Test("A malformed request line is a bad request")
    func malformed() {
        let lines = [
            "HELLO",
            " /mcp HTTP/1.1",
            "POST mcp HTTP/1.1",
            "POST /mcp HTTP/2.0",
            "POST /mcp HTTP/1.1x"
        ]

        for line in lines {
            #expect(failureStatus(AgentHTTPRequestParser.parse(request(line, headers: []))) == 400, "\(line)")
        }
    }

    @Test("A header without a name or with a control character is a bad request")
    func malformedHeader() {
        let headers = [
            ": value",
            "X Name: value",
            "X-Name: one\ntwo",
            "NoColon"
        ]

        for header in headers {
            let data = request("POST /mcp HTTP/1.1", headers: [header])
            #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 400, "\(header)")
        }
    }

    @Test("A Content-Length that isn't a number is a bad request")
    func badLength() {
        let data = request("POST /mcp HTTP/1.1", headers: ["Content-Length: ten"])

        #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 400)
    }

    @Test("A signed or conflicting Content-Length is a bad request")
    func ambiguousLength() {
        let signed = request("POST /mcp HTTP/1.1", headers: ["Content-Length: +2"], body: "{}")
        let conflicting = request(
            "POST /mcp HTTP/1.1",
            headers: [
                "Content-Length: 2",
                "content-length: 3"
            ],
            body: "{}x"
        )
        let repeated = request(
            "POST /mcp HTTP/1.1",
            headers: [
                "Content-Length: 2",
                "Content-Length: 2"
            ],
            body: "{}"
        )

        #expect(failureStatus(AgentHTTPRequestParser.parse(signed)) == 400)
        #expect(failureStatus(AgentHTTPRequestParser.parse(conflicting)) == 400)
        guard case .request(let request) = AgentHTTPRequestParser.parse(repeated) else {
            Issue.record("Expected a request")
            return
        }
        #expect(request.body == Data("{}".utf8))
    }

    @Test("A chunked request isn't supported")
    func chunked() {
        let data = request("POST /mcp HTTP/1.1", headers: ["Transfer-Encoding: chunked"])

        #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 501)
    }

    @Test("A body over 4 MB is refused before it arrives")
    func tooLarge() {
        let data = request("POST /mcp HTTP/1.1", headers: ["Content-Length: 5000000"])

        #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 413)
    }

    @Test("A head over 32 KB is refused")
    func headTooLarge() {
        let data = Data(("POST /mcp HTTP/1.1\r\nX-Filler: " + String(repeating: "a", count: 40_000)).utf8)

        #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 431)
    }

    @Test("Only the bearer token itself is authorised")
    func authorization() {
        let token = "abc123"

        #expect(AgentHTTP.isAuthorized("Bearer abc123", token: token))
        #expect(AgentHTTP.isAuthorized("bearer abc123", token: token))
        #expect(!AgentHTTP.isAuthorized("Bearer abc124", token: token))
        #expect(!AgentHTTP.isAuthorized("Bearer abc1234", token: token))
        #expect(!AgentHTTP.isAuthorized("Basic abc123", token: token))
        #expect(!AgentHTTP.isAuthorized(nil, token: token))
    }

    @Test("A response head has the status, the headers, a length when known, and closes the connection")
    func head() {
        let response = HTTPResponse(
            statusCode: 200,
            headers: [
                "Content-Type": "application/json",
                "Content-Length": "999"
            ],
            body: HTTPResponse.Body.data(Data("{}".utf8))
        )

        let head = String(decoding: AgentHTTP.head(of: response, contentLength: 2), as: UTF8.self)
        let streamHead = String(decoding: AgentHTTP.head(of: response, contentLength: nil), as: UTF8.self)

        #expect(head == "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n")
        #expect(streamHead == "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n")
    }

    // MARK: - Helpers

    private func request(_ line: String, headers: [String], body: String = "") -> Data {
        Data(([line] + headers + ["", body]).joined(separator: "\r\n").utf8)
    }

    private func isIncomplete(_ result: AgentHTTPRequestParser.Result) -> Bool {
        if case .incomplete = result {
            return true
        }
        return false
    }

    private func failureStatus(_ result: AgentHTTPRequestParser.Result) -> Int? {
        if case .failure(let response) = result {
            return response.statusCode
        }
        return nil
    }
}
