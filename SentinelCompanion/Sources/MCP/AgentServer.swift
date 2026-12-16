//
//  AgentServer.swift
//  SentinelCompanion
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import MCP

// MARK: - Requests

/// A header as it came, in order, as a request may repeat one.
struct AgentHTTPHeader: Equatable, Sendable {
    let name: String
    let value: String
}

/// An HTTP/1.1 request read from a connection.
struct AgentHTTPRequest: Equatable, Sendable {

    let method: String
    /// The path without the query.
    let path: String
    let headers: [AgentHTTPHeader]
    let body: Data

    /// The first value of the header, whatever the case of its name.
    func value(forHeader name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    /// Every value of the header, in the order the lines came.
    func values(forHeader name: String) -> [String] {
        headers.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }.map(\.value)
    }

    /// The request as the SDK's transport takes it. The header lines go as they came, so the SDK's validators
    /// can refuse a single-valued header that was sent twice.
    var mcpRequest: HTTPRequest {
        HTTPRequest(
            method: method,
            headerFields: headers.map { (name: $0.name, value: $0.value) },
            body: body.isEmpty ? nil : body,
            path: path
        )
    }
}

/// Reads one request from the bytes a connection has received so far.
enum AgentHTTPRequestParser {

    static let maximumHeadBytes = 32 * 1024
    static let maximumBodyBytes = 4 * 1024 * 1024

    enum Result {
        /// More bytes are needed.
        case incomplete
        case request(AgentHTTPRequest)
        /// The request can't be served; the response says why.
        case failure(HTTPResponse)
    }

    private static let headEnd = Data("\r\n\r\n".utf8)

    static func parse(_ data: Data) -> Result {
        guard let headRange = data.range(of: headEnd) else {
            return data.count > maximumHeadBytes ? failure(431, "The request's headers are too large.") : Result.incomplete
        }
        let headLength = headRange.lowerBound - data.startIndex
        guard headLength <= maximumHeadBytes else {
            return failure(431, "The request's headers are too large.")
        }
        // A byte that isn't UTF-8 becomes U+FFFD rather than failing the request.
        let head = String(decoding: data[data.startIndex..<headRange.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard
            requestLine.count == 3,
            isToken(requestLine[0]),
            requestLine[2] == "HTTP/1.1" || requestLine[2] == "HTTP/1.0",
            let path = path(of: String(requestLine[1]))
        else {
            return failure(400, "Malformed request line.")
        }
        var headers: [AgentHTTPHeader] = []
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else {
                return failure(400, "Malformed header.")
            }
            let name = line[..<colon]
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            // A bare CR, LF or NUL left in a value could split it into a header of its own further on.
            guard isToken(name), !value.unicodeScalars.contains(where: isForbiddenInValue) else {
                return failure(400, "Malformed header.")
            }
            headers.append(AgentHTTPHeader(name: String(name), value: value))
        }
        let request = AgentHTTPRequest(
            method: String(requestLine[0]),
            path: path,
            headers: headers,
            body: Data()
        )
        if request.value(forHeader: "Transfer-Encoding") != nil {
            return failure(501, "Chunked requests aren't supported; send a Content-Length.")
        }
        // Lengths that disagree make the end of the body ambiguous (RFC 9112 §6.3), so they're refused.
        let lengths = request.values(forHeader: "Content-Length")
        var length = 0
        if let text = lengths.first {
            guard
                Set(lengths).count == 1,
                !text.isEmpty,
                text.utf8.allSatisfy({ $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9") }),
                let value = Int(text)
            else {
                return failure(400, "Malformed Content-Length.")
            }
            length = value
        }
        guard length <= maximumBodyBytes else {
            return failure(413, "The request's body is larger than 4 MB.")
        }
        let bodyStart = headRange.upperBound
        guard data.endIndex - bodyStart >= length else { return Result.incomplete }
        return Result.request(
            AgentHTTPRequest(
                method: request.method,
                path: request.path,
                headers: headers,
                body: Data(data[bodyStart..<(bodyStart + length)])
            )
        )
    }

    /// The path of an origin-form (`/mcp?x=1`) or absolute-form (`http://host/mcp`) target.
    private static func path(of target: String) -> String? {
        if target.hasPrefix("/") {
            return String(target.prefix { $0 != "?" && $0 != "#" })
        }
        guard let components = URLComponents(string: target), components.scheme != nil else { return nil }
        return components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
    }

    /// Whether the text is an HTTP token (RFC 9110 §5.6.2), as a method and a header name must be.
    private static func isToken(_ text: Substring) -> Bool {
        let symbols = Set("!#$%&'*+-.^_`|~".utf8)
        return !text.isEmpty && text.utf8.allSatisfy { byte in
            (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
                || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
                || (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
                || symbols.contains(byte)
        }
    }

    private static func isForbiddenInValue(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "\r" || scalar == "\n" || scalar == "\0"
    }

    private static func failure(_ status: Int, _ message: String) -> Result {
        Result.failure(AgentHTTP.plain(status, message))
    }
}

// MARK: - Responses

enum AgentHTTP {

    /// A short plain-text response, for answers the SDK doesn't give.
    static func plain(_ status: Int, _ message: String, headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(
            statusCode: status,
            headers: headers.merging(["Content-Type": "text/plain; charset=utf-8"]) { current, _ in current },
            body: HTTPResponse.Body.data(Data((message + "\n").utf8))
        )
    }

    /// The status line and headers. Framing is the server's: the SDK's own `Content-Length`, `Connection` and
    /// `Transfer-Encoding` are replaced, the length given when the body is known, and the connection closed after.
    static func head(of response: HTTPResponse, contentLength: Int?) -> Data {
        let framing: Set<String> = ["content-length", "connection", "transfer-encoding"]
        var lines = ["HTTP/1.1 \(response.statusCode) \(reason(for: response.statusCode))"]
        for (name, value) in response.headers.sorted(by: { $0.key < $1.key }) where !framing.contains(name.lowercased()) {
            lines.append("\(name): \(value)")
        }
        if let contentLength {
            lines.append("Content-Length: \(contentLength)")
        }
        lines.append("Connection: close")
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    /// Whether the `Authorization` header holds the token, compared in constant time for tokens of its length.
    static func isAuthorized(_ header: String?, token: String) -> Bool {
        guard let header, header.count > 7, header.prefix(7).lowercased() == "bearer " else { return false }
        let given = Array(header.dropFirst(7).utf8)
        let expected = Array(token.utf8)
        guard given.count == expected.count else { return false }
        var difference: UInt8 = 0
        for index in expected.indices {
            difference |= given[index] ^ expected[index]
        }
        return difference == 0
    }

    static func reason(for status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 202: return "Accepted"
        case 204: return "No Content"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 406: return "Not Acceptable"
        case 409: return "Conflict"
        case 413: return "Content Too Large"
        case 415: return "Unsupported Media Type"
        case 421: return "Misdirected Request"
        case 431: return "Request Header Fields Too Large"
        case 500: return "Internal Server Error"
        case 501: return "Not Implemented"
        case 503: return "Service Unavailable"
        default: return "Status \(status)"
        }
    }
}
