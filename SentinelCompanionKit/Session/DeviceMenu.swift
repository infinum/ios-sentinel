//
//  DeviceMenu.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The toolbar's device: what it is, and a way back to the connect view.
struct DeviceMenu: View {

    @ObservedObject var device: RemoteDevice
    /// Other devices asking to pair.
    let waitingDeviceCount: Int
    let switchDevice: () -> Void

    var body: some View {
        Menu {
            Section(device.info.deviceName) {
                Text("\(device.info.appName) \(device.info.appVersion)")
                Text(device.info.bundleID)
                Text(device.info.systemVersion)
            }
            Divider()
            Button(switchTitle, action: switchDevice)
        } label: {
            Label {
                Text("\(device.info.appName) · \(device.info.deviceName)")
            } icon: {
                Image(systemName: "circle.fill")
                    .foregroundColor(device.state.color)
            }
            .labelStyle(.titleAndIcon)
        }
        .help(waitingDeviceCount > 0 ? "\(waitingDeviceCount) more devices want to connect." : device.info.bundleID)
    }
}

// MARK: - Helpers

private extension DeviceMenu {

    var switchTitle: String {
        waitingDeviceCount > 0 ? "Switch Device… (\(waitingDeviceCount) waiting)" : "Switch Device…"
    }
}

#endif
