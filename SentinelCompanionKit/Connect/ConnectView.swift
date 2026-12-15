//
//  ConnectView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SentinelRemote
import SwiftUI

/// What the window shows before a device is opened, or when switching: the devices that connected since launch.
struct ConnectView: View {

    @ObservedObject var server: RemoteDeviceServer
    /// The device the window had open, if any, which the toolbar offers to go back to.
    let openDevice: RemoteDevice?
    let open: (RemoteDevice) -> Void
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Connect a device")
                .font(.title2.bold())
            Text("Add MacConnectionTool to the app's Sentinel tools, open it on the device and switch on the connection. The device shows up here.")
                .foregroundColor(.secondary)
            if server.devices.isEmpty {
                Text("No devices yet.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(server.devices) { device in
                    ConnectDeviceRow(device: device) {
                        open(device)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: false))
            }
            Text(statusText)
                .font(.caption1Regular)
                .foregroundColor(.secondary)
        }
        .padding(24)
        .frame(maxWidth: 560, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                if let openDevice {
                    Button(action: back) {
                        Label("Back to \(openDevice.info.appName)", systemImage: "chevron.left")
                    }
                    .labelStyle(.titleAndIcon)
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
    }
}

// MARK: - Helpers

private extension ConnectView {

    var statusText: String {
        switch server.status {
        case .starting:
            return "Starting…"
        case .listening(let port) where port == RemoteService.preferredPort.rawValue:
            return "Waiting for devices."
        case .listening:
            return "Waiting for devices. Another app uses port \(RemoteService.preferredPort.rawValue), so the iOS Simulator can't connect."
        case .failed(let message):
            return "Can't wait for devices: \(message)"
        }
    }
}

#endif
