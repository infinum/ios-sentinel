//
//  RemoteEventRecorder.swift
//  SentinelMacConnection
//
//  Created by Nikola Simunko on 13.10.2026..
//

import Foundation
import Sentinel
import SentinelRemote

/// Collects what the app does for Sentinel Companion from the event feed: requests and log messages, in one
/// list in the order they were recorded. It keeps the latest, so a Mac that connects sees what happened just
/// before, and forwards each new event while a Mac is connected.
///
/// Events are recorded from whichever thread logs them, so everything happens behind a lock.
final class RemoteEventRecorder: @unchecked Sendable {

    static let shared = RemoteEventRecorder()

    /// The most log messages kept, on top of the byte budget, the oldest going first. It matches the number
    /// the Mac keeps (`RemoteDevice.maximumLogCount`, which this target can't see), so a Mac that connects
    /// late isn't sent messages it would drop. Small messages would otherwise fill the byte budget by the
    /// tens of thousands.
    static let maximumLogMessageCount = 5000

    /// The budget for the kept events, in bytes. The oldest go first.
    private let maximumSize: Int
    private let feed: SentinelEventFeed
    private let lock = NSLock()
    private var isRecording = false
    private var events: [SentinelEvent] = []
    private var size = 0
    /// The log messages in `events`, counted as they come and go rather than by searching the list.
    private var messageCount = 0
    private var forward: ((SentinelEvent) -> Void)?

    init(maximumSize: Int = 8 * 1024 * 1024, feed: SentinelEventFeed = .shared) {
        self.maximumSize = maximumSize
        self.feed = feed
    }

    /// Keeps the event, a request replacing its earlier entry, and forwards it to a connected Mac.
    /// Does nothing while the Mac connection is switched off.
    func record(_ event: SentinelEvent) {
        lock.locked {
            guard isRecording else { return }
            if let id = event.requestID, let index = events.firstIndex(where: { $0.requestID == id }) {
                size -= events[index].approximateSize
                events.remove(at: index)
            }
            events.append(event)
            size += event.approximateSize
            if event.isLogMessage {
                messageCount += 1
            }
            // Requests sit only between the messages that came before them, so the search stops early.
            if messageCount > Self.maximumLogMessageCount, let index = events.firstIndex(where: \.isLogMessage) {
                size -= events.remove(at: index).approximateSize
                messageCount -= 1
            }
            while size > maximumSize, events.count > 1 {
                let removed = events.removeFirst()
                size -= removed.approximateSize
                if removed.isLogMessage {
                    messageCount -= 1
                }
            }
            // Forwarded under the lock, so events reach the Mac in the order they were recorded.
            forward?(event)
        }
    }

    var recordedEvents: [SentinelEvent] {
        lock.locked { events }
    }
}

// MARK: - Device session

extension RemoteEventRecorder {

    func setRecording(_ isRecording: Bool) {
        lock.locked {
            self.isRecording = isRecording
            if !isRecording {
                events = []
                size = 0
                messageCount = 0
                forward = nil
            }
        }
        // Outside the lock: the feed calls `record`, which takes it.
        if isRecording {
            feed.setListener { [weak self] event in
                self?.record(event)
            }
        } else {
            feed.setListener(nil)
        }
    }

    /// Hands every kept event to `forward`, then each new one until ``stopForwarding()``. `forward` is
    /// called under the lock, so it must not block.
    func startForwarding(to forward: @escaping (SentinelEvent) -> Void) {
        lock.locked {
            self.forward = forward
            events.forEach(forward)
        }
    }

    func stopForwarding() {
        lock.locked {
            forward = nil
        }
    }
}

// MARK: - Events

private extension SentinelEvent {

    /// The request the event is about. A request is recorded when it starts and again when it finishes, and
    /// the later entry replaces the earlier one.
    var requestID: UUID? {
        if case .networkEntry(let entry) = self {
            return entry.id
        }
        return nil
    }

    var isLogMessage: Bool {
        if case .logMessage = self {
            return true
        }
        return false
    }

    var approximateSize: Int {
        switch self {
        case .networkEntry(let entry):
            return entry.approximateSize
        case .logMessage(let message):
            return message.approximateSize
        }
    }
}
