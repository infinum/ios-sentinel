//
//  RemoteNetworkTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 13.10.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit
@testable import SentinelMacConnection
@testable import SentinelRemote

@Suite("Remote network log")
struct RemoteNetworkTests {

    // MARK: - Entries

    @Test("A body over the limit is cut off and remembers its full size")
    func truncatedBody() {
        let body = RemoteNetworkEntry.Body(data: Data(count: RemoteNetworkEntry.maximumBodySize + 10))

        #expect(body.data.count == RemoteNetworkEntry.maximumBodySize)
        #expect(body.size == RemoteNetworkEntry.maximumBodySize + 10)
        #expect(body.isTruncated)
    }

    @Test("A body within the limit is kept whole")
    func wholeBody() {
        let body = RemoteNetworkEntry.Body(data: Data("{}".utf8))

        #expect(body.data == Data("{}".utf8))
        #expect(!body.isTruncated)
    }

    @Test("A request is marked mocked by Pulse's request header or the mock's response header, in any case")
    func mocked() {
        #expect(RemoteNetworkEntry.isMocked(requestHeaders: ["x-pulserequestmocked": "true"], responseHeaders: [:]))
        #expect(RemoteNetworkEntry.isMocked(requestHeaders: [:], responseHeaders: ["X-Sentinel-Mock": "products"]))
        #expect(!RemoteNetworkEntry.isMocked(requestHeaders: ["Accept": "*/*"], responseHeaders: ["Content-Type": "application/json"]))
    }

    // MARK: - Backlog

    @Test("Messages go out while the backlog is under its limit")
    func underLimit() {
        var backlog = RemoteBacklog(limit: 100)
        backlog.add(99)

        #expect(backlog.messages(for: .networkEntry(entry()), isDroppable: true).count == 1)
    }

    @Test("Droppable messages are left out over the limit, and counted when the backlog clears")
    func overLimit() {
        var backlog = RemoteBacklog(limit: 100)
        let first = entry()
        let second = entry()
        backlog.add(100)

        #expect(backlog.messages(for: .networkEntry(first), isDroppable: true).isEmpty)
        #expect(backlog.messages(for: .ping, isDroppable: false) == [.ping])

        backlog.remove(100)

        #expect(backlog.messages(for: .networkEntry(second), isDroppable: true) == [.droppedEvents(1), .networkEntry(second)])
        #expect(backlog.messages(for: .networkEntry(first), isDroppable: true) == [.networkEntry(first)])
    }

    @Test("Left-out requests and messages are counted together")
    func droppedBothKinds() {
        var backlog = RemoteBacklog(limit: 100)
        let next = RemoteLogMessage.sample()
        backlog.add(100)

        #expect(backlog.messages(for: .networkEntry(entry()), isDroppable: true).isEmpty)
        #expect(backlog.messages(for: .logMessage(RemoteLogMessage.sample()), isDroppable: true).isEmpty)

        backlog.remove(100)

        #expect(backlog.messages(for: .logMessage(next), isDroppable: true) == [.droppedEvents(2), .logMessage(next)])
    }

    // MARK: - Messages

    @Test("Each event the app records goes to the Mac as its own message")
    func eventMessages() {
        let request = entry()
        let message = RemoteLogMessage.sample()

        #expect(RemoteMessage(SentinelEvent.networkEntry(request)) == .networkEntry(request))
        #expect(RemoteMessage(SentinelEvent.logMessage(message)) == .logMessage(message))
    }

    // MARK: - Recorder

    @Test("While recording, the recorder keeps what the event feed sends, and stops listening when switched off")
    func recordsFromFeed() {
        let feed = SentinelEventFeed()
        let recorder = RemoteEventRecorder(feed: feed)
        let first = SentinelEvent.networkEntry(entry())
        let message = SentinelEvent.logMessage(RemoteLogMessage.sample())

        recorder.setRecording(true)
        feed.send(first)
        feed.send(message)

        #expect(recorder.recordedEvents == [first, message])

        recorder.setRecording(false)

        #expect(!feed.isListening)
    }

    @Test("Nothing is recorded while the Mac connection is off")
    func offRecordsNothing() {
        let recorder = RemoteEventRecorder()

        recorder.record(SentinelEvent.networkEntry(entry()))
        recorder.record(SentinelEvent.logMessage(RemoteLogMessage.sample()))

        #expect(recorder.recordedEvents.isEmpty)
    }

    @Test("A finished request replaces its started entry and moves to the end")
    func replacesEntry() {
        let recorder = RemoteEventRecorder()
        recorder.setRecording(true)
        var started = entry()
        let other = entry()
        recorder.record(SentinelEvent.networkEntry(started))
        recorder.record(SentinelEvent.networkEntry(other))

        started.duration = 0.2
        recorder.record(SentinelEvent.networkEntry(started))

        #expect(recorder.recordedEvents == [SentinelEvent.networkEntry(other), SentinelEvent.networkEntry(started)])
    }

    @Test("Requests and messages are kept in one list, in the order they were recorded")
    func oneList() {
        let recorder = RemoteEventRecorder()
        recorder.setRecording(true)
        let first = SentinelEvent.logMessage(RemoteLogMessage.sample(text: "First"))
        let request = SentinelEvent.networkEntry(entry())
        let second = SentinelEvent.logMessage(RemoteLogMessage.sample(text: "Second"))

        recorder.record(first)
        recorder.record(request)
        recorder.record(second)

        #expect(recorder.recordedEvents == [first, request, second])
    }

    @Test("The oldest requests go once the kept ones exceed the budget")
    func budget() {
        let first = entry(bodySize: 60)
        let second = entry(bodySize: 60)
        let recorder = RemoteEventRecorder(maximumSize: first.approximateSize + 10)
        recorder.setRecording(true)

        recorder.record(SentinelEvent.networkEntry(first))
        recorder.record(SentinelEvent.networkEntry(second))

        #expect(recorder.recordedEvents == [SentinelEvent.networkEntry(second)])
    }

    @Test("Messages count toward the same budget as requests")
    func messageBudget() {
        let old = RemoteLogMessage.sample(text: String(repeating: "a", count: 100))
        let new = RemoteLogMessage.sample(text: String(repeating: "b", count: 100))
        let recorder = RemoteEventRecorder(maximumSize: old.approximateSize + 10)
        recorder.setRecording(true)

        recorder.record(SentinelEvent.logMessage(old))
        recorder.record(SentinelEvent.logMessage(new))

        #expect(recorder.recordedEvents == [SentinelEvent.logMessage(new)])
    }

    @Test("At most 5,000 messages are kept, the oldest going first, while the requests between them stay")
    func messageCountCap() {
        let recorder = RemoteEventRecorder()
        recorder.setRecording(true)
        let first = SentinelEvent.logMessage(RemoteLogMessage.sample(text: "First"))
        var requests: [SentinelEvent] = []
        recorder.record(first)

        for index in 0..<RemoteEventRecorder.maximumLogMessageCount {
            if index % 1_000 == 0 {
                let request = SentinelEvent.networkEntry(entry())
                requests.append(request)
                recorder.record(request)
            }
            recorder.record(SentinelEvent.logMessage(RemoteLogMessage.sample()))
        }

        let events = recorder.recordedEvents
        let messageCount = events.filter { event in
            if case .logMessage = event { return true }
            return false
        }.count
        #expect(messageCount == RemoteEventRecorder.maximumLogMessageCount)
        #expect(!events.contains(first))
        #expect(requests.allSatisfy(events.contains))
    }

    @Test("Messages the byte budget removes no longer count toward the message cap")
    func budgetKeepsMessageCount() {
        let padding = String(repeating: "a", count: 95)
        let messages = (0..<(RemoteEventRecorder.maximumLogMessageCount + 10)).map { index in
            SentinelEvent.logMessage(RemoteLogMessage.sample(text: String(format: "%05d", index) + padding))
        }
        // Small enough to fit next to the last three, so only a wrong count would make the cap remove one.
        let small = SentinelEvent.logMessage(RemoteLogMessage.sample(text: ""))
        let messageSize = RemoteLogMessage.sample(text: "00000" + padding).approximateSize
        let recorder = RemoteEventRecorder(maximumSize: 3 * messageSize + messageSize / 2)
        recorder.setRecording(true)

        messages.forEach(recorder.record)
        recorder.record(small)

        #expect(recorder.recordedEvents == messages.suffix(3) + [small])
    }

    @Test("A connected Mac gets the kept events first, then each new one")
    func forwarding() {
        let recorder = RemoteEventRecorder()
        recorder.setRecording(true)
        let kept = SentinelEvent.networkEntry(entry())
        let new = SentinelEvent.logMessage(RemoteLogMessage.sample())
        recorder.record(kept)
        var forwarded: [SentinelEvent] = []

        recorder.startForwarding { forwarded.append($0) }
        recorder.record(new)
        recorder.stopForwarding()
        recorder.record(SentinelEvent.networkEntry(entry()))

        #expect(forwarded == [kept, new])
    }

    @Test("Switching the connection off forgets the kept events")
    func switchingOff() {
        let recorder = RemoteEventRecorder()
        recorder.setRecording(true)
        recorder.record(SentinelEvent.networkEntry(entry()))
        recorder.record(SentinelEvent.logMessage(RemoteLogMessage.sample()))

        recorder.setRecording(false)

        #expect(recorder.recordedEvents.isEmpty)
    }

    // MARK: - Over the connection

    @Test("Requests reach the Mac over the connection")
    func overConnection() async throws {
        let loopback = try RemoteLoopback()
        try await loopback.start()
        try await loopback.pair()
        let request = entry(bodySize: 2_000)

        loopback.deviceConnection?.send(.networkEntry(request), isDroppable: true)

        #expect(try await loopback.macEvents.next() == .message(.networkEntry(request)))
    }

    @Test("Log messages reach the Mac over the connection")
    func logMessageOverConnection() async throws {
        let loopback = try RemoteLoopback()
        try await loopback.start()
        try await loopback.pair()
        let message = RemoteLogMessage.sample(createdAt: Date(timeIntervalSinceReferenceDate: 0))

        loopback.deviceConnection?.send(.logMessage(message), isDroppable: true)

        #expect(try await loopback.macEvents.next() == .message(.logMessage(message)))
    }

    @Test("A message the app logs goes from the feed through the recorder to the Mac")
    func messageFullTrip() async throws {
        let loopback = try RemoteLoopback()
        try await loopback.start()
        try await loopback.pair()
        let feed = SentinelEventFeed()
        let recorder = RemoteEventRecorder(feed: feed)
        let message = RemoteLogMessage.sample(createdAt: Date(timeIntervalSinceReferenceDate: 0))
        recorder.setRecording(true)
        recorder.startForwarding { [loopback] event in
            loopback.deviceConnection?.send(RemoteMessage(event), isDroppable: true)
        }

        feed.send(SentinelEvent.logMessage(message))

        #expect(try await loopback.macEvents.next() == .message(.logMessage(message)))
        recorder.setRecording(false)
    }

    // MARK: - Helpers

    private func entry(bodySize: Int = 0) -> RemoteNetworkEntry {
        RemoteNetworkEntry(
            id: UUID(),
            createdAt: Date(timeIntervalSinceReferenceDate: 0),
            method: "GET",
            url: "https://example.com/products",
            requestHeaders: [:],
            responseBody: bodySize > 0 ? RemoteNetworkEntry.Body(data: Data(count: bodySize)) : nil,
            isMocked: false
        )
    }
}
