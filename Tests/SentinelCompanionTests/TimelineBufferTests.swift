//
//  TimelineBufferTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Timeline buffer")
struct TimelineBufferTests {

    @Test("New items go at the end")
    func appends() {
        var buffer = TimelineBuffer()
        let first = TimelineItem.request(RemoteNetworkEntry.sample())
        let second = TimelineItem.request(RemoteNetworkEntry.sample())

        buffer.add(first)
        buffer.add(second)

        #expect(buffer.items == [first, second])
    }

    @Test("A finished request replaces the one that started, in place")
    func replaces() {
        var buffer = TimelineBuffer()
        var started = RemoteNetworkEntry.sample(isCompleted: false)
        let other = TimelineItem.request(RemoteNetworkEntry.sample())
        buffer.add(TimelineItem.request(started))
        buffer.add(other)

        started.statusCode = 201
        started.duration = 0.3
        buffer.add(TimelineItem.request(started))

        #expect(buffer.items == [TimelineItem.request(started), other])
    }

    @Test("Only the latest items are kept")
    func cap() {
        var buffer = TimelineBuffer(maximumCount: 3)
        let first = TimelineItem.request(RemoteNetworkEntry.sample())
        buffer.add(first)

        for _ in 0..<3 {
            buffer.add(TimelineItem.request(RemoteNetworkEntry.sample()))
        }

        #expect(buffer.items.count == 3)
        #expect(!buffer.items.contains(first))
    }

    @Test("While paused, new items wait and existing ones still finish; resuming adds the waiting ones")
    func paused() {
        var buffer = TimelineBuffer()
        var started = RemoteNetworkEntry.sample(isCompleted: false)
        buffer.add(TimelineItem.request(started))
        buffer.setPaused(true)
        let waiting = TimelineItem.request(RemoteNetworkEntry.sample())

        buffer.add(waiting)
        started.duration = 0.3
        buffer.add(TimelineItem.request(started))

        #expect(buffer.items == [TimelineItem.request(started)])
        #expect(buffer.pendingItems == [waiting])

        buffer.setPaused(false)

        #expect(buffer.items == [TimelineItem.request(started), waiting])
        #expect(buffer.pendingItems.isEmpty)
    }

    @Test("Clearing forgets the shown and the waiting items")
    func clear() {
        var buffer = TimelineBuffer()
        buffer.add(TimelineItem.request(RemoteNetworkEntry.sample()))
        buffer.setPaused(true)
        buffer.add(TimelineItem.request(RemoteNetworkEntry.sample()))

        buffer.clear()

        #expect(buffer.items.isEmpty)
        #expect(buffer.pendingItems.isEmpty)
        #expect(buffer.isPaused)
    }
}
