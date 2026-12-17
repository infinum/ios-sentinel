//
//  MockLoopback.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation
import Sentinel
import SentinelRemote

/// Plays the device's part for mock commands: keeps the mocks, applies each command and sends the new state
/// back the way a device does. For tests, and the demo device the app's tests use.
final class MockLoopback {

    let appMocks: [APIMock]
    private(set) var localMocks: [APIMock] = []
    private(set) var enabledIDs: Set<String> = []
    private(set) var isMockingEnabled = true
    private weak var device: RemoteDevice?

    private init(device: RemoteDevice, appMocks: [APIMock]) {
        self.device = device
        self.appMocks = appMocks
    }

    /// Makes `device` send its mock commands here and accept changes, and sends it the starting mocks.
    @discardableResult
    static func attach(to device: RemoteDevice, appMocks: [APIMock] = []) -> MockLoopback {
        let loopback = MockLoopback(device: device, appMocks: appMocks)
        device.mockCommandSink = loopback.apply
        device.mockStore.isEditable = true
        loopback.publish()
        return loopback
    }

    func apply(_ command: RemoteMockCommand) {
        switch command {
        case .setMockingEnabled(let isEnabled):
            isMockingEnabled = isEnabled
        case .setEnabled(let id, let isEnabled):
            if isEnabled {
                enabledIDs.insert(id)
            } else {
                enabledIDs.remove(id)
            }
        case .save(let remoteMock):
            guard let mock = try? remoteMock.makeAPIMock() else { return }
            if let index = localMocks.firstIndex(where: { $0.id == mock.id }) {
                localMocks[index] = mock
            } else {
                localMocks.append(mock)
            }
        case .delete(let id):
            localMocks.removeAll { $0.id == id }
            enabledIDs.remove(id)
        }
        publish()
    }

    private func publish() {
        device?.handle(RemoteMessage.mocks(RemoteMock.list(appMocks: appMocks, localMocks: localMocks)))
        device?.handle(
            RemoteMessage.mockSwitches(
                RemoteMockSwitches(isMockingEnabled: isMockingEnabled, enabledIDs: enabledIDs.sorted())
            )
        )
    }
}

#endif
