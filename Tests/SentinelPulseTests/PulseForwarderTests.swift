//
//  PulseForwarderTests.swift
//  SentinelPulseTests
//
//  Created by Nikola Simunko on 13.10.2026..
//

#if os(iOS)
import Foundation
import Pulse
import Sentinel
import Testing
@testable import SentinelPulse

@Suite("Pulse events for Sentinel Companion")
struct PulseForwarderTests {

    private let taskID = UUID()
    private let createdAt = Date(timeIntervalSinceReferenceDate: 100)

    // MARK: - Requests

    @Test("A started request becomes an entry still in flight")
    func created() throws {
        let event = LoggerStore.Event.networkTaskCreated(
            LoggerStore.Event.NetworkTaskCreated(
                taskId: taskID,
                taskType: .dataTask,
                createdAt: createdAt,
                originalRequest: request(headers: ["Accept": "application/json"]),
                currentRequest: nil,
                label: nil,
                taskDescription: nil
            )
        )

        let entry = try #require(RemoteNetworkEntry(event: event))

        #expect(entry.id == taskID)
        #expect(entry.method == "POST")
        #expect(entry.url == "https://example.com/products")
        #expect(entry.requestHeaders == ["Accept": "application/json"])
        #expect(!entry.isCompleted)
        #expect(!entry.isMocked)
    }

    @Test("A finished request carries its response, bodies and duration")
    func completed() throws {
        let entry = try #require(RemoteNetworkEntry(event: completedEvent(requestHeaders: [:], responseBody: Data("[]".utf8))))

        #expect(entry.statusCode == 200)
        #expect(entry.responseHeaders == ["Content-Type": "application/json"])
        #expect(entry.requestBody?.data == Data("{}".utf8))
        #expect(entry.responseBody?.data == Data("[]".utf8))
        #expect(entry.isCompleted)
    }

    @Test("A request an API mock answered is marked mocked")
    func mocked() throws {
        let event = completedEvent(requestHeaders: ["X-PulseRequestMocked": "true"], responseBody: nil)

        #expect(try #require(RemoteNetworkEntry(event: event)).isMocked)
    }

    @Test("A large response body is cut off")
    func truncated() throws {
        let event = completedEvent(requestHeaders: [:], responseBody: Data(count: RemoteNetworkEntry.maximumBodySize * 2))

        let body = try #require(RemoteNetworkEntry(event: event)?.responseBody)

        #expect(body.isTruncated)
        #expect(body.size == RemoteNetworkEntry.maximumBodySize * 2)
    }

    @Test("Progress updates aren't forwarded")
    func progress() {
        let progress = LoggerStore.Event.networkTaskProgressUpdated(
            LoggerStore.Event.NetworkTaskProgressUpdated(
                taskId: taskID,
                url: nil,
                completedUnitCount: 1,
                totalUnitCount: 2
            )
        )

        #expect(RemoteNetworkEntry(event: progress) == nil)
        #expect(SentinelEvent(event: progress) == nil)
    }

    @Test("A finished request becomes a request event, not a message")
    func requestEvent() throws {
        let event = try #require(SentinelEvent(event: completedEvent(requestHeaders: [:], responseBody: nil)))

        #expect(event.request?.id == taskID)
        #expect(event.message == nil)
    }

    // MARK: - Messages

    @Test("A stored message keeps its time, level, label, text, metadata and where it was logged")
    func message() throws {
        let message = try #require(SentinelEvent(event: messageEvent())?.message)

        #expect(message.createdAt == createdAt)
        #expect(message.level == RemoteLogMessage.Level.warning)
        #expect(message.label == "auth")
        #expect(message.text == "Token expires soon")
        #expect(message.metadata == ["user": "42"])
        #expect(message.file == "Session.swift")
        #expect(message.function == "refresh()")
        #expect(message.line == 42)
        #expect(!message.isTruncated)
    }

    @Test("A message without metadata has none")
    func noMetadata() throws {
        let message = try #require(SentinelEvent(event: messageEvent(metadata: nil))?.message)

        #expect(message.metadata.isEmpty)
    }

    @Test("A long message is cut off at a character boundary")
    func longMessage() throws {
        let filler = String(repeating: "a", count: RemoteLogMessage.maximumTextLength - 1)

        let message = try #require(SentinelEvent(event: messageEvent(text: filler + "\u{E9}"))?.message)

        #expect(message.text == filler)
        #expect(message.isTruncated)
    }

    @Test("Each of Pulse's levels keeps its name")
    func levels() {
        let levels = LoggerStore.Level.allCases.map { RemoteLogMessage.Level($0) }

        #expect(levels.map(\.rawValue) == LoggerStore.Level.allCases.map(\.name))
    }

    // MARK: - Forwarding

    @Test("A store is forwarded once, however many tools show it")
    func forwardedOnce() throws {
        try withStore { store in
            let feed = SentinelEventFeed()
            var forwardedCount = 0
            feed.setListener { _ in forwardedCount += 1 }

            PulseForwarder.start(for: store, to: feed)
            PulseForwarder.start(for: store, to: feed)
            store.events.send(completedEvent(requestHeaders: [:], responseBody: nil))

            #expect(forwardedCount == 1)
        }
    }

    @Test("Nothing is forwarded while nobody listens")
    func notListening() throws {
        try withStore { store in
            let feed = SentinelEventFeed()
            var forwarded: [SentinelEvent] = []
            PulseForwarder.start(for: store, to: feed)

            store.storeMessage(
                label: "app",
                level: .info,
                message: "Nobody listens"
            )
            feed.setListener { forwarded.append($0) }

            #expect(forwarded.isEmpty)
        }
    }

    @Test("While someone listens, the store's messages and requests are forwarded in order")
    func forwards() throws {
        try withStore { store in
            let feed = SentinelEventFeed()
            var forwarded: [SentinelEvent] = []
            feed.setListener { forwarded.append($0) }
            PulseForwarder.start(for: store, to: feed)

            store.storeMessage(
                label: "auth",
                level: .notice,
                message: "Signed in"
            )
            store.events.send(completedEvent(requestHeaders: [:], responseBody: nil))

            #expect(forwarded.count == 2)
            #expect(forwarded.first?.message?.text == "Signed in")
            #expect(forwarded.first?.message?.level == RemoteLogMessage.Level.notice)
            #expect(forwarded.last?.request?.id == taskID)
        }
    }

    // MARK: - Helpers

    private func request(headers: [String: String]) -> NetworkLogger.Request {
        var urlRequest = URLRequest(url: URL(string: "https://example.com/products")!)
        urlRequest.httpMethod = "POST"
        headers.forEach { urlRequest.setValue($0.value, forHTTPHeaderField: $0.key) }
        return NetworkLogger.Request(urlRequest)
    }

    private func completedEvent(requestHeaders: [String: String], responseBody: Data?) -> LoggerStore.Event {
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com/products")!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return LoggerStore.Event.networkTaskCompleted(
            LoggerStore.Event.NetworkTaskCompleted(
                taskId: taskID,
                taskType: .dataTask,
                createdAt: createdAt,
                originalRequest: request(headers: requestHeaders),
                currentRequest: nil,
                response: NetworkLogger.Response(response),
                error: nil,
                requestBody: Data("{}".utf8),
                responseBody: responseBody,
                metrics: nil,
                label: nil,
                taskDescription: nil
            )
        )
    }

    private func messageEvent(
        text: String = "Token expires soon",
        metadata: [String: String]? = ["user": "42"]
    ) -> LoggerStore.Event {
        LoggerStore.Event.messageStored(
            LoggerStore.Event.MessageCreated(
                createdAt: createdAt,
                label: "auth",
                level: LoggerStore.Level.warning,
                message: text,
                metadata: metadata,
                file: "/Users/someone/App/Sources/Session.swift",
                function: "refresh()",
                line: 42
            )
        )
    }

    /// Runs `body` with a store of its own in a folder that's removed afterwards.
    private func withStore(_ body: (LoggerStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SentinelPulseTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = try LoggerStore(storeURL: directory.appendingPathComponent("logs.pulse"), options: [.create])
        defer {
            try? store.close()
            try? FileManager.default.removeItem(at: directory)
        }
        try body(store)
    }
}

private extension SentinelEvent {

    var message: RemoteLogMessage? {
        if case .logMessage(let message) = self { return message }
        return nil
    }

    var request: RemoteNetworkEntry? {
        if case .networkEntry(let entry) = self { return entry }
        return nil
    }
}
#endif
