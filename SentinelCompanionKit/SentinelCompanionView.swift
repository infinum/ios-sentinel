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
                RemoteDeviceView(device: device)
                    .toolbar {
                        Button("Switch Device…") {
                            openDeviceID = nil
                        }
                    }
            } else {
                ConnectView(server: server, open: open)
            }
        }
        .onAppear {
            server.start()
        }
        .onChange(of: server.devices.map(\.id)) { _ in
            openFirstConnectedDeviceIfNeeded()
        }
    }
}

// MARK: - Helpers

private extension SentinelCompanionView {

    var openDevice: RemoteDevice? {
        server.devices.first { $0.id == openDeviceID }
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
