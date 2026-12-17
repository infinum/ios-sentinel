//
//  CompanionWindowModel.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Combine
import Foundation

/// What the window shows, kept outside it: closing the window leaves the devices connected,
/// and opening it again shows the same device.
final class CompanionWindowModel: ObservableObject {

    static let shared = CompanionWindowModel(server: RemoteDeviceServer.makeDefault())

    let server: RemoteDeviceServer
    @Published private(set) var openDeviceID: String?
    /// The connect view is showing over the open device, which stays open behind it.
    @Published private(set) var isChoosingDevice = false
    /// The first device that connects after launch opens on its own; after that the user picks.
    private var hasOpenedDevice = false

    init(server: RemoteDeviceServer) {
        self.server = server
    }
}

// MARK: - Showing devices

extension CompanionWindowModel {

    var openDevice: RemoteDevice? {
        server.devices.first { $0.id == openDeviceID }
    }

    func open(_ device: RemoteDevice) {
        // Marks are for the device being looked at; agents stop seeing what was marked on another one.
        if let current = openDevice, current !== device {
            current.clearSharing()
        }
        openDeviceID = device.id
        isChoosingDevice = false
        hasOpenedDevice = true
    }

    func chooseDevice() {
        isChoosingDevice = true
    }

    func returnToOpenDevice() {
        isChoosingDevice = false
    }

    func openFirstConnectedDeviceIfNeeded() {
        guard !hasOpenedDevice, let device = server.devices.first(where: { $0.state == .connected }) else { return }
        open(device)
    }
}

#endif
