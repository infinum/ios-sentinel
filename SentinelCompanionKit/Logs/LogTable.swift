//
//  LogTable.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The log messages, oldest first. It follows the newest message while `followsNewest` is on.
struct LogTable: View {

    let messages: [RemoteLogMessage]
    @Binding var selection: RemoteLogMessage.ID?
    let followsNewest: Bool
    /// The share column and the rows' context menu, in the Selected sharing mode.
    let sharing: RowSharing?

    var body: some View {
        table
            .contextMenu(forSelectionType: RemoteLogMessage.ID.self) { ids in
                if let sharing {
                    SharingMenuItems(ids: ids, sharing: sharing)
                }
            }
            .background(
                NewestRowScroller(
                    newestID: messages.last?.id,
                    isEnabled: followsNewest
                )
                // A new table variant starts at its first row, so a fresh scroller scrolls it on its first update.
                .id(sharing != nil)
            )
    }
}

// MARK: - Parts

private extension LogTable {

    /// Two tables rather than one with a column that comes and goes, which a table can't have on macOS 13.
    @ViewBuilder
    var table: some View {
        if let sharing {
            Table(messages, selection: $selection) {
                TableColumn("Share") { message in
                    ShareToggle(isShared: sharing.sharedIDs.contains(message.id)) { isShared in
                        sharing.setShared(isShared, [message.id])
                    }
                }
                .width(44)
                columns
            }
        } else {
            Table(messages, selection: $selection) {
                columns
            }
        }
    }

    @TableColumnBuilder<RemoteLogMessage, Never>
    var columns: some TableColumnContent<RemoteLogMessage, Never> {
        TableColumn("Time") { message in
            Text(message.createdAt, format: Date.FormatStyle.logTime)
                .monospacedDigit()
                .foregroundColor(.secondary)
        }
        .width(
            min: 84,
            ideal: 100,
            max: 120
        )

        TableColumn("Level") { message in
            LogLevelTag(level: message.level)
        }
        .width(
            min: 64,
            ideal: 72,
            max: 90
        )

        TableColumn("Label") { message in
            Text(message.label)
                .lineLimit(1)
                .foregroundColor(.secondary)
        }
        .width(
            min: 60,
            ideal: 90,
            max: 160
        )

        TableColumn("Message") { message in
            Text(message.summary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

// MARK: - Level tag

/// A message's level as a small coloured capsule.
struct LogLevelTag: View {

    let level: RemoteLogMessage.Level

    var body: some View {
        Text(level.title)
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(level.color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(level.color.opacity(0.18)))
    }
}

#endif
