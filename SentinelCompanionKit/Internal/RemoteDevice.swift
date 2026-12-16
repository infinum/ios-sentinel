//
//  RemoteDevice.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 13.10.2026..
//

#if os(macOS)

import Foundation
import Sentinel
import SentinelRemote

/// An app on a device, as Sentinel Companion sees it. Used from the main thread.
final class RemoteDevice: ObservableObject, Identifiable {

    enum State: Equatable {
        /// A new pairing, waiting for the user to compare the code with the one on the device.
        case pairing(code: String)
        case connected
        /// `canReconnect` is `false` when the device won't try again, as after the pairing was turned down.
        case disconnected(String, canReconnect: Bool)
    }

    /// The Mac keeps this many requests per device, dropping the oldest.
    static let maximumTimelineCount = 2000
    /// Apps log messages faster than they make requests, so more of them are kept.
    static let maximumLogCount = 5000

    let id: String
    @Published private(set) var info: RemoteDeviceInfo
    @Published private(set) var state = State.disconnected("Not connected yet.", canReconnect: true)
    /// The requests the app made, oldest first.
    @Published private(set) var timeline = LiveBuffer<TimelineItem>(maximumCount: RemoteDevice.maximumTimelineCount)
    /// The messages the app logged, oldest first.
    @Published private(set) var logs = LiveBuffer<RemoteLogMessage>(maximumCount: RemoteDevice.maximumLogCount)
    /// Requests and messages the device left out because the connection fell behind.
    @Published private(set) var droppedEventCount = 0
    /// The hosts of the requests since the timeline was last cleared, lowercased, for the host filter.
    @Published private(set) var hosts: Set<String> = []
    private(set) lazy var mockStore = RemoteAPIMockStore { [weak self] command in
        self?.connection?.send(RemoteMessage.mockCommand(command))
    }

    private var connection: RemoteConnection?

    // MARK: - Lifecycle

    init(info: RemoteDeviceInfo) {
        id = info.id
        self.info = info
    }

    func update(_ info: RemoteDeviceInfo) {
        if self.info != info {
            self.info = info
        }
    }
}

// MARK: - Connection

extension RemoteDevice {

    func attach(_ connection: RemoteConnection, state: State) {
        // The device came back before the Mac noticed its old connection was gone.
        if let current = self.connection, current !== connection {
            current.cancel()
        }
        self.connection = connection
        self.state = state
        mockStore.isEditable = state == .connected
    }

    func isAttached(to connection: RemoteConnection) -> Bool {
        self.connection === connection
    }

    func detach(reason: RemoteConnection.CloseReason) {
        connection = nil
        state = .disconnected(reason.message, canReconnect: reason.allowsReconnect)
        mockStore.isEditable = false
    }

    func allowPairing() {
        connection?.confirmPairing()
    }

    func rejectPairing() {
        connection?.rejectPairing()
    }

    func handle(_ message: RemoteMessage) {
        switch message {
        case .mocks(let mocks):
            mockStore.apply(mocks)
        case .mockSwitches(let switches):
            mockStore.apply(switches)
        case .networkEntry(let entry):
            record(entry)
        case .logMessage(let message):
            // A reconnecting device sends its kept messages again, with the same IDs, so they replace rather
            // than repeat.
            logs.add(message)
        case .droppedEvents(let count):
            droppedEventCount += count
        default:
            break
        }
    }

    /// Empties the Network view. The left-out count goes with it, as the banner is shown in both views.
    func clearTimeline() {
        timeline.clear()
        droppedEventCount = 0
        hosts = []
    }

    /// Empties the Logs view, and the left-out count like ``clearTimeline()``.
    func clearLogs() {
        logs.clear()
        droppedEventCount = 0
    }

    var isPaused: Bool {
        timeline.isPaused
    }

    /// Pauses both views, as the device keeps sending to both.
    func setPaused(_ isPaused: Bool) {
        timeline.setPaused(isPaused)
        logs.setPaused(isPaused)
    }
}

// MARK: - Network entries

private extension RemoteDevice {

    /// A device that reconnects sends its kept requests again; the buffer replaces them rather than listing
    /// them twice.
    func record(_ entry: RemoteNetworkEntry) {
        timeline.add(TimelineItem.request(entry))
        if let host = URLComponents(string: entry.url)?.host?.lowercased(), !hosts.contains(host) {
            hosts.insert(host)
        }
    }
}

#endif
