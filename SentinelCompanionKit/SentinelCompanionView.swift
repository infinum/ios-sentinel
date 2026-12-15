//
//  SentinelCompanionView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 13.10.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The window of Sentinel Companion: the connect view until a device is opened, then that device's session.
/// One device at a time. Creating it starts listening for devices.
public struct SentinelCompanionView: View {

    @StateObject private var server = RemoteDeviceServer.makeDefault()
    @State private var openDeviceID: String?
    /// The first device that connects after launch opens on its own; after that the user picks.
    @State private var hasOpenedDevice = false

    public init() {}

    public var body: some View {
        Group {
            if let device = openDevice {
                SessionView(
                    device: device,
                    mockStore: device.mockStore,
                    waitingDeviceCount: waitingDeviceCount,
                    switchDevice: { openDeviceID = nil }
                )
                .id(device.id)
            } else {
                ConnectView(server: server, open: open)
            }
        }
        .onAppear {
            server.start()
        }
        .onReceive(server.objectWillChange) { _ in
            DispatchQueue.main.async {
                openFirstConnectedDeviceIfNeeded()
            }
        }
    }
}

// MARK: - Helpers

private extension SentinelCompanionView {

    var openDevice: RemoteDevice? {
        server.devices.first { $0.id == openDeviceID }
    }

    /// Devices other than the open one that are asking to pair.
    var waitingDeviceCount: Int {
        server.devices.filter { device in
            guard device.id != openDeviceID, case .pairing = device.state else { return false }
            return true
        }.count
    }

    func open(_ device: RemoteDevice) {
        openDeviceID = device.id
        hasOpenedDevice = true
    }

    func openFirstConnectedDeviceIfNeeded() {
        guard !hasOpenedDevice, let device = server.devices.first(where: { $0.state == .connected }) else { return }
        open(device)
    }
}

#endif
