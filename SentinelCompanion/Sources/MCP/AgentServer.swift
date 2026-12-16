//
//  AgentServer.swift
//  SentinelCompanion
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Combine
import CryptoKit
import Foundation
import MCP
import Network
import SentinelCompanionKit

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
    private static let bareHeadEnd = Data("\n\n".utf8)
    /// Headers that name the request's target or its credentials; a second copy could be read differently
    /// by the parser and by the SDK, so it's refused.
    private static let singleHeaders = ["Host", "Authorization", "Mcp-Session-Id"]

    static func parse(_ data: Data) -> Result {
        let headRange = data.range(of: headEnd)
        // A head ended by bare LFs would otherwise wait for a CRLF terminator that never comes.
        let headSearch = data.startIndex..<(headRange?.lowerBound ?? data.endIndex)
        if data.range(of: bareHeadEnd, in: headSearch) != nil {
            return failure(400, "Lines must end with CRLF.")
        }
        guard let headRange else {
            return data.count >= maximumHeadBytes + headEnd.count
                ? failure(431, "The request's headers are too large.")
                : Result.incomplete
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
            AgentHTTP.isToken(requestLine[0]),
            requestLine[1].hasPrefix("/"),
            requestLine[2] == "HTTP/1.1" || requestLine[2] == "HTTP/1.0"
        else {
            return failure(400, "Malformed request line.")
        }
        var headers: [AgentHTTPHeader] = []
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else {
                return failure(400, "Malformed header.")
            }
            let name = line[..<colon]
            let value = line[line.index(after: colon)...].trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
            guard AgentHTTP.isToken(name), AgentHTTP.isValidValue(value) else {
                return failure(400, "Malformed header.")
            }
            headers.append(AgentHTTPHeader(name: String(name), value: value))
        }
        let request = AgentHTTPRequest(
            method: String(requestLine[0]),
            path: String(requestLine[1].prefix { $0 != "?" && $0 != "#" }),
            headers: headers,
            body: Data()
        )
        if singleHeaders.contains(where: { request.values(forHeader: $0).count > 1 }) {
            return failure(400, "A header that may appear once appears more than once.")
        }
        if requestLine[2] == "HTTP/1.1" && request.value(forHeader: "Host") == nil {
            return failure(400, "Missing Host header.")
        }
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

    private static func failure(_ status: Int, _ message: String) -> Result {
        Result.failure(AgentHTTP.plain(status, message))
    }
}

// MARK: - Responses

enum AgentHTTP {

    private static let tokenSymbols = Set("!#$%&'*+-.^_`|~".utf8)

    /// A short plain-text response, for answers the SDK doesn't give.
    static func plain(_ status: Int, _ message: String, headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(
            statusCode: status,
            headers: headers.merging(["Content-Type": "text/plain; charset=utf-8"]) { current, _ in current },
            body: HTTPResponse.Body.data(Data((message + "\n").utf8))
        )
    }

    /// The status line and headers. Framing is the server's: the SDK's own `Content-Length`, `Connection` and
    /// `Transfer-Encoding` are replaced, the length given when the body is known and the status allows a body,
    /// and the connection closed after. A header that would break the head is left out.
    static func head(of response: HTTPResponse, contentLength: Int?) -> Data {
        let framing: Set<String> = ["content-length", "connection", "transfer-encoding"]
        var lines = ["HTTP/1.1 \(response.statusCode) \(reason(for: response.statusCode))"]
        for (name, value) in response.headers.sorted(by: { $0.key < $1.key }) {
            let lowercased = name.lowercased()
            // CORS headers would let a web page read the answers; the server never sends them.
            guard
                !framing.contains(lowercased),
                !lowercased.hasPrefix("access-control-"),
                isToken(Substring(name)),
                isValidValue(value)
            else { continue }
            lines.append("\(name): \(value)")
        }
        let status = response.statusCode
        let hasNoBody = (100..<200).contains(status) || status == 204 || status == 304
        if let contentLength, !hasNoBody {
            lines.append("Content-Length: \(contentLength)")
        }
        lines.append("Connection: close")
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    /// Whether the `Authorization` header holds the token. The SHA-256 digests are compared in constant time,
    /// so neither the token's content nor its length shows in how long the answer takes.
    static func isAuthorized(_ header: String?, token: String) -> Bool {
        guard !token.isEmpty, let header, header.prefix(7).lowercased() == "bearer " else { return false }
        let given = SHA256.hash(data: Data(header.dropFirst(7).utf8))
        let expected = SHA256.hash(data: Data(token.utf8))
        var difference: UInt8 = 0
        for (lhs, rhs) in zip(given, expected) {
            difference |= lhs ^ rhs
        }
        return difference == 0
    }

    /// Whether the text is an HTTP token (RFC 9110 §5.6.2), as a method and a header name must be.
    static func isToken(_ text: Substring) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { byte in
            (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
                || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
                || (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
                || tokenSymbols.contains(byte)
        }
    }

    /// Whether a header value has no control character but a tab (RFC 9110 §5.5); a CR or LF left in one could
    /// split it into a header of its own further on.
    static func isValidValue(_ value: String) -> Bool {
        !value.unicodeScalars.contains { $0.value == 0x7F || ($0.value < 0x20 && $0 != "\t") }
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

// MARK: - Server

/// Sentinel Companion's MCP server. It listens on 127.0.0.1 while sharing is on, checks each request's token
/// and hands it to the SDK transport of its session.
@MainActor
final class AgentServer {

    /// Tried in order, so another copy of the app, or another program, on the first port doesn't stop the server.
    static let defaultPorts: [UInt16] = Array(47654...47663)
    private static let sessionHeader = "Mcp-Session-Id"
    /// One answer whether the header is missing, malformed or wrong, so it tells a caller nothing about the token.
    private static let unauthorized = AgentHTTP.plain(
        401,
        "Missing or wrong token. Copy it from Sentinel Companion's Agent Access settings.",
        headers: ["WWW-Authenticate": "Bearer"]
    )

    private let settings: AgentAccessSettings
    private let access: CompanionAgentAccess
    private let ports: [UInt16]
    private let readTimeout: Duration
    private let maximumConnections: Int
    private var listener: NWListener?
    private var boundPort: UInt16?
    private var portIndex = 0
    private var sessions: [String: AgentSession] = [:]
    private var connections: [ObjectIdentifier: AgentHTTPConnection] = [:]
    /// Changes whenever every session ends, so a session started across the change isn't kept.
    private var generation = 0
    private var subscriptions: Set<AnyCancellable> = []

    /// - Parameters:
    ///   - readTimeout: How long a connection has to send its whole request before it's closed.
    ///   - maximumConnections: Connections past this many are answered 503 and closed.
    init(
        settings: AgentAccessSettings,
        access: CompanionAgentAccess,
        ports: [UInt16] = AgentServer.defaultPorts,
        readTimeout: Duration = .seconds(10),
        maximumConnections: Int = 32
    ) {
        self.settings = settings
        self.access = access
        self.ports = ports
        self.readTimeout = readTimeout
        self.maximumConnections = maximumConnections
    }

    var connectionCount: Int {
        connections.count
    }

    /// Starts and stops the server as the sharing mode changes, starting it now if sharing is on, and ends
    /// every session when the token changes.
    func followSettings() {
        subscriptions = []
        // The settings live on the main actor, so they publish there.
        settings.$mode
            .removeDuplicates()
            .sink { [weak self] mode in
                MainActor.assumeIsolated {
                    self?.apply(mode)
                }
            }
            .store(in: &subscriptions)
        settings.$token
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.endSessions()
                }
            }
            .store(in: &subscriptions)
    }

    func stop() {
        listener?.cancel()
        listener = nil
        boundPort = nil
        endSessions()
        settings.serverStatus = .stopped
    }
}

// MARK: - Listening

private extension AgentServer {

    func apply(_ mode: AgentAccessSettings.SharingMode) {
        if mode == .off {
            stop()
        } else if listener == nil {
            portIndex = 0
            settings.serverStatus = .starting
            listen()
        }
    }

    func listen() {
        let parameters = NWParameters.tcp
        parameters.acceptLocalOnly = true
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host.ipv4(IPv4Address.loopback),
            port: NWEndpoint.Port(rawValue: ports[portIndex]) ?? NWEndpoint.Port.any
        )
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            fail(error.localizedDescription)
            return
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            MainActor.assumeIsolated {
                guard let self, let listener else { return }
                self.listener(listener, changedTo: state)
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                guard let self else {
                    connection.cancel()
                    return
                }
                self.accept(connection)
            }
        }
        self.listener = listener
        listener.start(queue: DispatchQueue.main)
    }

    func listener(_ changed: NWListener, changedTo state: NWListener.State) {
        // Updates from a listener that was stopped or replaced don't matter any more.
        guard changed === listener else { return }
        switch state {
        case .ready:
            let port = changed.port?.rawValue ?? ports[portIndex]
            boundPort = port
            settings.serverStatus = .listening(port: port)
        case .failed(let error), .waiting(let error):
            changed.cancel()
            listener = nil
            if case .posix(let code) = error, code == .EADDRINUSE {
                guard portIndex + 1 < ports.count else {
                    fail("Ports \(ports[0]) to \(ports[ports.count - 1]) are in use.")
                    return
                }
                portIndex += 1
                listen()
            } else {
                fail(error.localizedDescription)
            }
        default:
            break
        }
    }

    /// Switches sharing off, as nothing can reach the app, and says why.
    func fail(_ message: String) {
        stop()
        settings.mode = .off
        settings.serverStatus = .failed(message)
    }

    /// Closes every connection, streams included, and ends every session.
    func endSessions() {
        generation += 1
        for connection in Array(connections.values) {
            connection.close()
        }
        let ended = Array(sessions.values)
        sessions = [:]
        for session in ended {
            Task {
                await session.server.stop()
            }
        }
    }

    func accept(_ nwConnection: NWConnection) {
        guard connections.count < maximumConnections else {
            refuse(nwConnection)
            return
        }
        let connection = AgentHTTPConnection(
            connection: nwConnection,
            readTimeout: readTimeout,
            respond: { [weak self] request in
                guard let self else { return AgentHTTP.plain(503, "The server has stopped.") }
                return await self.respond(to: request)
            },
            onClose: { [weak self] connection in
                self?.connections[ObjectIdentifier(connection)] = nil
            }
        )
        connections[ObjectIdentifier(connection)] = connection
        connection.start()
    }

    /// Answers 503 without reading the request, and closes.
    func refuse(_ connection: NWConnection) {
        let body = Data("Too many connections. Try again shortly.\n".utf8)
        let response = HTTPResponse(
            statusCode: 503,
            headers: ["Content-Type": "text/plain; charset=utf-8"],
            body: HTTPResponse.Body.data(body)
        )
        connection.start(queue: DispatchQueue.main)
        connection.send(
            content: AgentHTTP.head(of: response, contentLength: body.count) + body,
            contentContext: NWConnection.ContentContext.finalMessage,
            isComplete: true,
            completion: NWConnection.SendCompletion.contentProcessed { _ in
                connection.cancel()
            }
        )
    }
}

// MARK: - Requests

extension AgentServer {

    /// Checks the path and the token before anything reaches the SDK, then hands the request to its session.
    func respond(to request: AgentHTTPRequest) async -> HTTPResponse {
        guard request.path == "/mcp" else {
            return AgentHTTP.plain(404, "Not found. The MCP endpoint is /mcp.")
        }
        guard AgentHTTP.isAuthorized(request.value(forHeader: "Authorization"), token: settings.token) else {
            return Self.unauthorized
        }
        guard let boundPort else {
            return AgentHTTP.plain(503, "The server has stopped.")
        }
        if let id = request.value(forHeader: Self.sessionHeader) {
            guard let session = sessions[id] else {
                return AgentHTTP.plain(404, "Unknown session. Start a new one.")
            }
            let response = await session.transport.handleRequest(request.mcpRequest)
            if request.method == "DELETE", (200..<300).contains(response.statusCode), sessions[id] != nil {
                sessions[id] = nil
                await session.server.stop()
            }
            return response
        }
        guard request.method == "POST" else {
            return AgentHTTP.plain(400, "A request without an Mcp-Session-Id header must initialise a session.")
        }
        let generation = generation
        let session: AgentSession
        do {
            session = try await makeSession(port: boundPort)
        } catch {
            return AgentHTTP.plain(500, "Couldn't start a session.")
        }
        let response = await session.transport.handleRequest(request.mcpRequest)
        // The transport names the session only when the request was a valid initialize. One started while the
        // server stopped or the token changed is ended at once.
        if let id = Self.sessionID(in: response), generation == self.generation {
            sessions[id] = session
        } else {
            await session.server.stop()
        }
        return response
    }
}

private extension AgentServer {

    func makeSession(port: UInt16) async throws -> AgentSession {
        let server = Server(
            name: "Sentinel Companion",
            version: Self.appVersion,
            instructions: AgentTools.instructions
        )
        await AgentTools.register(on: server, access: access)
        let transport = StatefulHTTPServerTransport(validators: Self.validators(port: port))
        try await server.start(transport: transport)
        return AgentSession(server: server, transport: transport)
    }

    /// The SDK's defaults, with `Host` and `Origin` held to this port: `localhost()` alone would let a page
    /// served by another local web server call in.
    static func validators(port: UInt16) -> [any HTTPRequestValidator] {
        [OriginValidator.localhost(port: Int(port))]
            + StatefulHTTPServerTransport.defaultValidators.filter { !($0 is OriginValidator) }
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    static func sessionID(in response: HTTPResponse) -> String? {
        response.headers.first { $0.key.caseInsensitiveCompare(sessionHeader) == .orderedSame }?.value
    }
}

/// One client's session: its own SDK server and transport, as a transport serves one session.
struct AgentSession: Sendable {
    let server: Server
    let transport: StatefulHTTPServerTransport
}

// MARK: - Connection

/// One connection: reads one request, writes the response, whole or streamed, and closes.
@MainActor
final class AgentHTTPConnection {

    private let connection: NWConnection
    private let readTimeout: Duration
    private let respond: @MainActor (AgentHTTPRequest) async -> HTTPResponse
    private let onClose: @MainActor (AgentHTTPConnection) -> Void
    private var buffer = Data()
    private var deadline: Task<Void, Never>?
    private var responding: Task<Void, Never>?
    private var isClosed = false

    init(
        connection: NWConnection,
        readTimeout: Duration,
        respond: @escaping @MainActor (AgentHTTPRequest) async -> HTTPResponse,
        onClose: @escaping @MainActor (AgentHTTPConnection) -> Void
    ) {
        self.connection = connection
        self.readTimeout = readTimeout
        self.respond = respond
        self.onClose = onClose
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed, .cancelled:
                    self?.close()
                default:
                    break
                }
            }
        }
        connection.start(queue: DispatchQueue.main)
        let readTimeout = readTimeout
        deadline = Task { [weak self] in
            try? await Task.sleep(for: readTimeout)
            guard !Task.isCancelled else { return }
            self?.close()
        }
        receive()
    }

    /// Stops reading and writing. A streamed response stops with it, which tells the SDK the client left.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        deadline?.cancel()
        responding?.cancel()
        connection.cancel()
        onClose(self)
    }
}

private extension AgentHTTPConnection {

    func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                self?.received(
                    data,
                    isComplete: isComplete,
                    failed: error != nil
                )
            }
        }
    }

    func received(_ data: Data?, isComplete: Bool, failed: Bool) {
        guard !isClosed else { return }
        guard !failed else {
            close()
            return
        }
        if let data {
            buffer.append(data)
        }
        switch AgentHTTPRequestParser.parse(buffer) {
        case .request(let request):
            deadline?.cancel()
            buffer = Data()
            // A client that sent its end of the connection with the request can't be watched for leaving.
            if !isComplete {
                watchForClose()
            }
            let respond = respond
            responding = Task { [weak self] in
                let response = await respond(request)
                await self?.write(response)
            }
        case .failure(let response):
            deadline?.cancel()
            buffer = Data()
            responding = Task { [weak self] in
                await self?.write(response)
            }
        case .incomplete:
            if isComplete {
                close()
            } else {
                receive()
            }
        }
    }

    /// Keeps a read pending while the response is written, only to notice the client leaving; a connection
    /// carries one request, so anything more it sends is dropped.
    func watchForClose() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4 * 1024) { [weak self] _, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, !self.isClosed else { return }
                if isComplete || error != nil {
                    self.close()
                } else {
                    self.watchForClose()
                }
            }
        }
    }

    func write(_ response: HTTPResponse) async {
        switch response.body {
        case .empty:
            await send(AgentHTTP.head(of: response, contentLength: 0))
        case .data(let data):
            await send(AgentHTTP.head(of: response, contentLength: data.count) + data)
        case .stream(let stream):
            // The body ends with the connection, so it has no length; each event is written as it comes.
            guard await send(AgentHTTP.head(of: response, contentLength: nil)) else { break }
            do {
                for try await chunk in stream {
                    guard await send(chunk) else { break }
                }
            } catch {
                // The SDK ended the stream with an error; the client sees the connection close.
            }
        }
        finish()
    }

    @discardableResult
    func send(_ data: Data) async -> Bool {
        guard !isClosed else { return false }
        let connection = connection
        return await withCheckedContinuation { continuation in
            connection.send(
                content: data,
                completion: NWConnection.SendCompletion.contentProcessed { error in
                    continuation.resume(returning: error == nil)
                }
            )
        }
    }

    /// Closes the sending side after what was written, then the connection.
    func finish() {
        guard !isClosed else { return }
        connection.send(
            content: nil,
            contentContext: NWConnection.ContentContext.finalMessage,
            isComplete: true,
            completion: NWConnection.SendCompletion.contentProcessed { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.close()
                }
            }
        )
    }
}
