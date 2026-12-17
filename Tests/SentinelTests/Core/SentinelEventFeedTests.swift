//
//  SentinelEventFeedTests.swift
//  SentinelTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel

@Suite("Event feed")
struct SentinelEventFeedTests {

    @Test("Nothing listens until a listener is set")
    func notListening() {
        let feed = SentinelEventFeed()

        #expect(!feed.isListening)
    }

    @Test("The listener gets what's sent while it's set, and nothing after it's removed")
    func listener() {
        let feed = SentinelEventFeed()
        var received: [SentinelEvent] = []
        feed.setListener { received.append($0) }
        let first = SentinelEvent.networkEntry(entry())

        feed.send(first)
        feed.setListener(nil)
        feed.send(SentinelEvent.networkEntry(entry()))

        #expect(received == [first])
        #expect(!feed.isListening)
    }

    private func entry() -> RemoteNetworkEntry {
        RemoteNetworkEntry(
            id: UUID(),
            createdAt: Date(),
            method: "GET",
            url: "https://example.com",
            requestHeaders: [:],
            isMocked: false
        )
    }
}
