//
//  LiveBufferTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Live buffer")
struct LiveBufferTests {

    @Test("New items go at the end")
    func appends() {
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 10)
        let first = TimelineItem.request(RemoteNetworkEntry.sample())
        let second = TimelineItem.request(RemoteNetworkEntry.sample())

        buffer.add(first)
        buffer.add(second)

        #expect(buffer.items == [first, second])
    }

    @Test("A finished request replaces the one that started, in place")
    func replaces() {
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 10)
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
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 3)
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
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 10)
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
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 10)
        buffer.add(TimelineItem.request(RemoteNetworkEntry.sample()))
        buffer.setPaused(true)
        buffer.add(TimelineItem.request(RemoteNetworkEntry.sample()))

        buffer.clear()

        #expect(buffer.items.isEmpty)
        #expect(buffer.pendingItems.isEmpty)
        #expect(buffer.isPaused)
    }

    @Test("While paused, an item that is waiting is replaced in place")
    func pausedReplacesWaiting() {
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 10)
        buffer.setPaused(true)
        var waiting = RemoteNetworkEntry.sample(isCompleted: false)
        buffer.add(TimelineItem.request(waiting))

        waiting.statusCode = 201
        buffer.add(TimelineItem.request(waiting))

        #expect(buffer.pendingItems == [TimelineItem.request(waiting)])
        #expect(buffer.items.isEmpty)
    }

    @Test("An item added again after clearing is new")
    func addedAgainAfterClear() {
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 10)
        let item = TimelineItem.request(RemoteNetworkEntry.sample())
        buffer.add(item)

        buffer.clear()
        buffer.add(item)

        #expect(buffer.items == [item])
    }

    @Test("Log messages are kept in order, the latest within the cap")
    func messages() {
        var buffer = LiveBuffer<RemoteLogMessage>(maximumCount: 2)
        let first = RemoteLogMessage.sample(text: "First")
        let second = RemoteLogMessage.sample(text: "Second")
        let third = RemoteLogMessage.sample(text: "Third")

        buffer.add(first)
        buffer.add(second)
        buffer.add(third)

        #expect(buffer.items == [second, third])
    }

    @Test("An item that was trimmed off comes back as a new one")
    func trimmedComesBack() {
        var buffer = LiveBuffer<RemoteLogMessage>(maximumCount: 2)
        let first = RemoteLogMessage.sample(text: "First")
        let second = RemoteLogMessage.sample(text: "Second")
        let third = RemoteLogMessage.sample(text: "Third")
        buffer.add(first)
        buffer.add(second)
        buffer.add(third)

        buffer.add(first)

        #expect(buffer.items == [third, first])
    }

    @Test("Trimming says which items it dropped, also while paused and on resuming")
    func trimmedIDs() {
        var buffer = LiveBuffer<RemoteLogMessage>(maximumCount: 2)
        let first = RemoteLogMessage.sample(text: "First")
        let second = RemoteLogMessage.sample(text: "Second")
        let third = RemoteLogMessage.sample(text: "Third")
        buffer.add(first)
        buffer.add(second)

        buffer.setPaused(true)
        #expect(buffer.add(third).isEmpty)
        #expect(buffer.add(RemoteLogMessage.sample(text: "Fourth")).isEmpty)
        #expect(buffer.add(RemoteLogMessage.sample(text: "Fifth")) == [third.id])

        #expect(buffer.setPaused(false) == [first.id, second.id])
    }
}
