//
//  ConnectDeviceRow.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SentinelRemote
import SwiftUI

/// A device in the connect view: its pairing code while it pairs, otherwise a way to open it.
struct ConnectDeviceRow: View {

    @ObservedObject var device: RemoteDevice
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(device.state.color)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.info.appName)
                    .font(.body1Bold)
                Text(device.info.deviceName)
                    .font(.caption1Regular)
                    .foregroundColor(.secondary)
            }
            Spacer()
            actions
        }
        .padding(.vertical, 6)
        .opacity(isDisconnected ? 0.5 : 1)
    }
}

// MARK: - Helpers

private extension ConnectDeviceRow {

    @ViewBuilder
    var actions: some View {
        switch device.state {
        case .pairing(let code):
            Text(code.formattedPairingCode)
                .font(
                    .system(
                        size: 20,
                        weight: .semibold,
                        design: .monospaced
                    )
                )
                .textSelection(.enabled)
                .help("Allow it only if the device shows the same code.")
            Button("Deny", role: .cancel, action: device.rejectPairing)
            Button("Allow") {
                device.allowPairing()
                open()
            }
        case .connected, .disconnected:
            Button("Open", action: open)
        }
    }

    var isDisconnected: Bool {
        if case .disconnected = device.state {
            return true
        }
        return false
    }
}

#endif
