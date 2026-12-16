//
//  PulseForwarder.swift
//  SentinelPulse
//
//  Created by Nikola Simunko on 13.10.2026..
//

#if os(iOS)

import Combine
import Foundation
import Pulse
import Sentinel

/// Hands the requests and messages Pulse stores to the event feed. It builds nothing while nobody listens,
/// which is whenever the app's Mac connection is switched off.
final class PulseForwarder {

    private static let lock = NSLock()
    private static var forwarders: [ObjectIdentifier: PulseForwarder] = [:]

    /// Held so the store's address, which keys `forwarders`, can't be reused by another store.
    private let store: LoggerStore
    private let subscription: AnyCancellable

    /// Starts forwarding the store's requests and messages. A store is forwarded once, however many tools
    /// show it.
    static func start(for store: LoggerStore, to feed: SentinelEventFeed = .shared) {
        lock.lock()
        defer { lock.unlock() }
        let id = ObjectIdentifier(store)
        guard forwarders[id] == nil else { return }
        forwarders[id] = PulseForwarder(store: store, feed: feed)
    }

    private init(store: LoggerStore, feed: SentinelEventFeed) {
        self.store = store
        // Pulse sends events on the thread that logged them; the feed takes them from any thread.
        subscription = store.events.sink { event in
            // Building an event copies bodies and texts, so skip it when nobody listens.
            guard feed.isListening, let event = SentinelEvent(event: event) else { return }
            feed.send(event)
        }
    }
}

// MARK: - Pulse events

extension SentinelEvent {

    /// The event for a stored message or for a request that started or finished, or `nil` for a progress
    /// update, which the Mac has nothing to show for. Only `storeMessage` sends `messageStored`; Pulse's
    /// network logging sends its own events, so requests don't come through as messages too.
    init?(event: LoggerStore.Event) {
        switch event {
        case .messageStored(let message):
            self = SentinelEvent.logMessage(RemoteLogMessage(message: message))
        case .networkTaskCreated, .networkTaskCompleted:
            guard let entry = RemoteNetworkEntry(event: event) else { return nil }
            self = SentinelEvent.networkEntry(entry)
        case .networkTaskProgressUpdated:
            return nil
        }
    }
}

extension RemoteLogMessage {

    init(message: LoggerStore.Event.MessageCreated) {
        self.init(
            createdAt: message.createdAt,
            level: RemoteLogMessage.Level(message.level),
            label: message.label,
            text: message.message,
            metadata: message.metadata ?? [:],
            file: message.file,
            function: message.function,
            line: Int(message.line)
        )
    }
}

extension RemoteLogMessage.Level {

    init(_ level: LoggerStore.Level) {
        switch level {
        case .trace: self = .trace
        case .debug: self = .debug
        case .info: self = .info
        case .notice: self = .notice
        case .warning: self = .warning
        case .error: self = .error
        case .critical: self = .critical
        }
    }
}

extension RemoteNetworkEntry {

    /// The entry for a request that started or finished, or `nil` for any other event. Progress updates are
    /// left out: the Mac has nothing to show for them.
    init?(event: LoggerStore.Event) {
        switch event {
        case .networkTaskCreated(let task):
            let request = task.currentRequest ?? task.originalRequest
            let requestHeaders = request.headers ?? [:]
            self.init(
                id: task.taskId,
                createdAt: task.createdAt,
                method: request.httpMethod ?? "GET",
                url: request.url?.absoluteString ?? "",
                requestHeaders: requestHeaders,
                isMocked: RemoteNetworkEntry.isMocked(requestHeaders: requestHeaders, responseHeaders: [:])
            )
        case .networkTaskCompleted(let task):
            let request = task.currentRequest ?? task.originalRequest
            let requestHeaders = request.headers ?? [:]
            let responseHeaders = task.response?.headers ?? [:]
            self.init(
                id: task.taskId,
                createdAt: task.createdAt,
                method: request.httpMethod ?? "GET",
                url: request.url?.absoluteString ?? "",
                requestHeaders: requestHeaders,
                requestBody: task.requestBody.map(Body.init(data:)),
                statusCode: task.response?.statusCode,
                responseHeaders: responseHeaders,
                responseBody: task.responseBody.map(Body.init(data:)),
                errorDescription: task.error.map { error in
                    error.error?.localizedDescription ?? error.debugDescription
                },
                duration: task.metrics?.taskInterval.duration ?? Date().timeIntervalSince(task.createdAt),
                isMocked: RemoteNetworkEntry.isMocked(requestHeaders: requestHeaders, responseHeaders: responseHeaders)
            )
        case .messageStored, .networkTaskProgressUpdated:
            return nil
        @unknown default:
            return nil
        }
    }
}

#endif
