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

    let id: String
    @Published private(set) var info: RemoteDeviceInfo
    @Published private(set) var state = State.disconnected("Not connected yet.", canReconnect: true)
    /// The requests the app made, oldest first.
    @Published private(set) var timeline = LiveBuffer<TimelineItem>(maximumCount: RemoteDevice.maximumTimelineCount)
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
        case .droppedEvents(let count):
            droppedEventCount += count
        default:
            break
        }
    }

    func clearTimeline() {
        timeline.clear()
        droppedEventCount = 0
        hosts = []
    }

    func setPaused(_ isPaused: Bool) {
        timeline.setPaused(isPaused)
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
