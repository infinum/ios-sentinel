//
//  SentinelEventFeed.swift
//  Sentinel
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation

/// Something the app did that Sentinel Companion shows.
package enum SentinelEvent: Equatable, Sendable {
    case networkEntry(RemoteNetworkEntry)
    case logMessage(RemoteLogMessage)
}

/// Where the parts of Sentinel that see what the app does send it, for the Mac connection to pick up.
///
/// It keeps nothing and starts with no listener, so an app without the Mac connection pays one check per
/// event: producers check ``isListening`` before they build an event. Events come from any thread.
package final class SentinelEventFeed: @unchecked Sendable {

    package static let shared = SentinelEventFeed()

    private let lock = NSLock()
    private var listener: ((SentinelEvent) -> Void)?

    package init() {}

    package var isListening: Bool {
        lock.locked { listener != nil }
    }

    /// Replaces the listener; `nil` stops listening.
    package func setListener(_ listener: ((SentinelEvent) -> Void)?) {
        lock.locked { self.listener = listener }
    }

    /// Hands the event to the listener on the calling thread, outside the lock, so the listener can take
    /// locks of its own.
    package func send(_ event: SentinelEvent) {
        let listener = lock.locked { self.listener }
        listener?(event)
    }
}
