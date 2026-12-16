//
//  TimelineTable.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The timeline, oldest first. It follows the newest item while `followsNewest` is on.
struct TimelineTable: View {

    let items: [TimelineItem]
    @Binding var selection: TimelineItem.ID?
    let followsNewest: Bool
    /// The share column and the rows' context menu, in the Selected sharing mode.
    let sharing: RowSharing?

    var body: some View {
        table
            .contextMenu(forSelectionType: TimelineItem.ID.self) { ids in
                if let sharing {
                    SharingMenuItems(ids: ids, sharing: sharing)
                }
            }
            .background(
                NewestRowScroller(
                    newestID: items.last?.id,
                    isEnabled: followsNewest
                )
                // A new table variant starts at its first row, so a fresh scroller scrolls it on its first update.
                .id(sharing != nil)
            )
    }
}

// MARK: - Parts

private extension TimelineTable {

    /// Two tables rather than one with a column that comes and goes, which a table can't have on macOS 13.
    @ViewBuilder
    var table: some View {
        if let sharing {
            Table(items, selection: $selection) {
                TableColumn("Share") { item in
                    ShareToggle(isShared: sharing.sharedIDs.contains(item.id)) { isShared in
                        sharing.setShared(isShared, [item.id])
                    }
                }
                .width(44)
                columns
            }
        } else {
            Table(items, selection: $selection) {
                columns
            }
        }
    }

    @TableColumnBuilder<TimelineItem, Never>
    var columns: some TableColumnContent<TimelineItem, Never> {
        TableColumn("Time") { item in
            Text(item.date, format: Date.FormatStyle().hour().minute().second())
                .monospacedDigit()
                .foregroundColor(.secondary)
        }
        .width(min: 64, ideal: 76, max: 100)

        TableColumn("Status") { item in
            Text(item.statusText)
                .foregroundColor(item.statusColor)
        }
        .width(min: 44, ideal: 56, max: 80)

        TableColumn("Method") { item in
            Text(item.kind)
                .font(.system(.body, design: .monospaced))
        }
        .width(min: 50, ideal: 64, max: 90)

        TableColumn("URL") { item in
            HStack(spacing: 6) {
                if item.isMocked {
                    Text("MOCK")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange.opacity(0.3)))
                }
                Text(item.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }
}

#endif
