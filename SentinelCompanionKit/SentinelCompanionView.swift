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
/// One device at a time. Showing it starts listening for devices. The devices and the open session outlive
/// the view, so a window that is closed and opened again carries on where it was.
public struct SentinelCompanionView: View {

    private let agentSettings: AgentAccessSettings

    /// - Parameter agentSettings: What AI agents may see through the app's MCP server. The toolbar's Agent
    ///   menu and the tables' share column change it.
    public init(agentSettings: AgentAccessSettings) {
        self.agentSettings = agentSettings
    }

    public var body: some View {
        CompanionWindow(
            model: CompanionWindowModel.shared,
            server: CompanionWindowModel.shared.server,
            agentSettings: agentSettings
        )
    }
}

// MARK: - Window

private struct CompanionWindow: View {

    @ObservedObject var model: CompanionWindowModel
    @ObservedObject var server: RemoteDeviceServer
    let agentSettings: AgentAccessSettings

    var body: some View {
        Group {
            if let device = model.openDevice, !model.isChoosingDevice {
                SessionView(
                    device: device,
                    mockStore: device.mockStore,
                    agentSettings: agentSettings,
                    waitingDeviceCount: waitingDeviceCount,
                    switchDevice: model.chooseDevice
                )
                .id(device.id)
            } else {
                ConnectView(
                    server: server,
                    openDevice: model.openDevice,
                    open: model.open,
                    back: model.returnToOpenDevice
                )
            }
        }
        .onAppear {
            server.start()
        }
        .onReceive(server.objectWillChange) { _ in
            DispatchQueue.main.async {
                model.openFirstConnectedDeviceIfNeeded()
            }
        }
    }

    /// Devices other than the open one that are asking to pair.
    var waitingDeviceCount: Int {
        server.devices.filter { device in
            guard device.id != model.openDeviceID, case .pairing = device.state else { return false }
            return true
        }.count
    }
}

#endif
