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
            body: "{}",
            includesHost: false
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
            "POST /mcp HTTP/1.1x",
            "POST http://127.0.0.1:47654/mcp HTTP/1.1",
            "OPTIONS * HTTP/1.1"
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
            "X-Name: one\u{01}two",
            "X-Name: one\u{7F}",
            "NoColon",
            "Content-Length : 2",
            " folded",
            "\tX-Folded: value"
        ]

        for header in headers {
            let data = request("POST /mcp HTTP/1.1", headers: [header])
            #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 400, "\(header)")
        }
    }

    @Test("A tab inside a header value is kept")
    func tabInValue() {
        let data = request("POST /mcp HTTP/1.1", headers: ["X-Name: one\ttwo"])

        guard case .request(let request) = AgentHTTPRequestParser.parse(data) else {
            Issue.record("Expected a request")
            return
        }
        #expect(request.value(forHeader: "x-name") == "one\ttwo")
    }

    @Test("A Content-Length that isn't a number, or doesn't fit one, is a bad request")
    func badLength() {
        for length in ["ten", "99999999999999999999999"] {
            let data = request("POST /mcp HTTP/1.1", headers: ["Content-Length: \(length)"])

            #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 400, "\(length)")
        }
    }

    @Test("A repeated Host, Authorization or Mcp-Session-Id is a bad request")
    func repeatedSingleHeaders() {
        let repeated = [
            ["Host: 127.0.0.1:47654", "host: evil.example"],
            ["Host: 127.0.0.1:47654", "Authorization: Bearer a", "Authorization: Bearer b"],
            ["Host: 127.0.0.1:47654", "Mcp-Session-Id: a", "mcp-session-id: b"]
        ]

        for headers in repeated {
            let data = request("POST /mcp HTTP/1.1", headers: headers, includesHost: false)
            #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 400, "\(headers)")
        }
    }

    @Test("An HTTP/1.1 request without Host is a bad request; an HTTP/1.0 one is read")
    func missingHost() {
        let modern = request("POST /mcp HTTP/1.1", headers: [], includesHost: false)
        let legacy = request("POST /mcp HTTP/1.0", headers: [], includesHost: false)

        #expect(failureStatus(AgentHTTPRequestParser.parse(modern)) == 400)
        guard case .request = AgentHTTPRequestParser.parse(legacy) else {
            Issue.record("Expected a request")
            return
        }
    }

    @Test("A head ended by bare line feeds is a bad request")
    func bareLineFeeds() {
        let data = Data("POST /mcp HTTP/1.1\nHost: 127.0.0.1\n\n".utf8)

        #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 400)
    }

    @Test("Bytes after the declared body aren't part of it")
    func trailingBytes() {
        let data = request("POST /mcp HTTP/1.1", headers: ["Content-Length: 2"], body: "{}extra")

        guard case .request(let request) = AgentHTTPRequestParser.parse(data) else {
            Issue.record("Expected a request")
            return
        }
        #expect(request.body == Data("{}".utf8))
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

    @Test("A chunked request isn't supported, with or without a Content-Length")
    func chunked() {
        let chunked = request("POST /mcp HTTP/1.1", headers: ["Transfer-Encoding: chunked"])
        let both = request(
            "POST /mcp HTTP/1.1",
            headers: [
                "Content-Length: 2",
                "Transfer-Encoding: chunked"
            ],
            body: "{}"
        )

        #expect(failureStatus(AgentHTTPRequestParser.parse(chunked)) == 501)
        #expect(failureStatus(AgentHTTPRequestParser.parse(both)) == 501)
    }

    @Test("A body of 4 MB is read; one byte more is refused before it arrives")
    func bodyLimit() {
        let limit = AgentHTTPRequestParser.maximumBodyBytes
        var largest = request("POST /mcp HTTP/1.1", headers: ["Content-Length: \(limit)"])
        largest.append(Data(repeating: UInt8(ascii: "a"), count: limit))
        let tooLarge = request("POST /mcp HTTP/1.1", headers: ["Content-Length: \(limit + 1)"])

        guard case .request(let request) = AgentHTTPRequestParser.parse(largest) else {
            Issue.record("Expected a request")
            return
        }
        #expect(request.body.count == 4_194_304)
        #expect(failureStatus(AgentHTTPRequestParser.parse(tooLarge)) == 413)
    }

    @Test("A head of 32 KB is read; one byte more is refused, and not before it could be")
    func headLimit() {
        let largest = head(ofLength: AgentHTTPRequestParser.maximumHeadBytes)
        let tooLarge = head(ofLength: AgentHTTPRequestParser.maximumHeadBytes + 1)
        let terminator = Data("\r\n\r\n".utf8)

        guard case .request = AgentHTTPRequestParser.parse(largest + terminator) else {
            Issue.record("Expected a request")
            return
        }
        #expect(isIncomplete(AgentHTTPRequestParser.parse(largest + terminator.prefix(3))))
        #expect(failureStatus(AgentHTTPRequestParser.parse(tooLarge + terminator)) == 431)
        #expect(failureStatus(AgentHTTPRequestParser.parse(tooLarge + terminator.prefix(3))) == 431)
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
        #expect(!AgentHTTP.isAuthorized("Bearer ", token: token))
        #expect(!AgentHTTP.isAuthorized("Bearer", token: token))
        #expect(!AgentHTTP.isAuthorized("Bearer ", token: ""))
        #expect(!AgentHTTP.isAuthorized("Bearer", token: ""))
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

    @Test("A response head leaves out headers that would break it, and the length of a status without a body")
    func headSanitised() {
        let response = HTTPResponse(
            statusCode: 204,
            headers: [
                "X-Injected": "a\r\nSet-Cookie: b",
                "Bad Name": "c",
                "X-Kept": "d"
            ]
        )

        let head = String(decoding: AgentHTTP.head(of: response, contentLength: 0), as: UTF8.self)

        #expect(head == "HTTP/1.1 204 No Content\r\nX-Kept: d\r\nConnection: close\r\n\r\n")
        for status in [101, 304] {
            let head = String(
                decoding: AgentHTTP.head(of: HTTPResponse(statusCode: status), contentLength: 0),
                as: UTF8.self
            )
            #expect(!head.contains("Content-Length"), "\(status)")
        }
    }

    // MARK: - Helpers

    /// The request's bytes, with a `Host` header unless `includesHost` is `false`.
    private func request(
        _ line: String,
        headers: [String],
        body: String = "",
        includesHost: Bool = true
    ) -> Data {
        let host = includesHost ? ["Host: 127.0.0.1:47654"] : []
        return Data(([line] + host + headers + ["", body]).joined(separator: "\r\n").utf8)
    }

    /// A request's head of exactly `length` bytes, without the blank line that ends it.
    private func head(ofLength length: Int) -> Data {
        let start = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:47654\r\nX-Filler: "
        return Data((start + String(repeating: "a", count: length - start.utf8.count)).utf8)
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
