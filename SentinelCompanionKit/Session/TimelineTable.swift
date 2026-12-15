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

    var body: some View {
        ScrollViewReader { proxy in
            Table(items, selection: $selection) {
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
            .onChange(of: items.last?.id) { _ in
                scrollToNewest(with: proxy)
            }
            .onChange(of: followsNewest) { _ in
                scrollToNewest(with: proxy)
            }
        }
    }
}

// MARK: - Helpers

private extension TimelineTable {

    func scrollToNewest(with proxy: ScrollViewProxy) {
        guard followsNewest, let id = items.last?.id else { return }
        // In the same update that adds the row, the table would stop at the row before it.
        DispatchQueue.main.async {
            proxy.scrollTo(id, anchor: .bottom)
        }
    }
}

#endif
