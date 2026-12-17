//
//  LogsView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The device's log messages beside the selected one's detail pane. The session view owns the filter, the
/// selection and the divider, so they're where they were after a trip to the Network view.
struct LogsView: View {

    @ObservedObject var device: RemoteDevice
    let filter: LogFilter
    @Binding var selectedID: RemoteLogMessage.ID?
    @Binding var fraction: CGFloat
    /// The share column and context menu, in the Selected sharing mode.
    let sharing: RowSharing?

    var body: some View {
        let visibleMessages = device.logs.items.filter(filter.matches)
        ResizableSplit(
            fraction: $fraction,
            minLeadingWidth: 320,
            minTrailingWidth: 280
        ) {
            LogTable(
                messages: visibleMessages,
                selection: $selectedID,
                // A selection the filters hide isn't being read, so it doesn't hold the table still.
                followsNewest: !device.logs.isPaused && !visibleMessages.contains { $0.id == selectedID },
                sharing: sharing
            )
            .overlay {
                if filter.isActive, visibleMessages.isEmpty, !device.logs.items.isEmpty {
                    Text("No messages match the filters.")
                        .foregroundColor(.secondary)
                }
            }
            .padding(.bottom, 12)
        } trailing: {
            detail
        }
        .onAppear(perform: dropStaleSelection)
        .onChange(of: selectedMessage == nil) { _ in
            dropStaleSelection()
        }
    }
}

// MARK: - Parts

private extension LogsView {

    /// Clears a selection whose message was trimmed off or cleared, also while the other view was shown.
    func dropStaleSelection() {
        if selectedID != nil, selectedMessage == nil {
            selectedID = nil
        }
    }

    @ViewBuilder
    var detail: some View {
        if let message = selectedMessage {
            LogDetail(message: message)
        } else {
            Text(device.logs.items.isEmpty ? "Messages the app logs show up here." : "Select a message.")
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    var selectedMessage: RemoteLogMessage? {
        guard let selectedID else { return nil }
        return device.logs.items.first { $0.id == selectedID }
    }
}

#endif
