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
        .background(
            NewestRowScroller(
                newestID: items.last?.id,
                isEnabled: followsNewest
            )
        )
    }
}

// MARK: - Following

/// Scrolls the table it's the background of to its last row. `ScrollViewReader` can't: a `Table` is an
/// `NSTableView`, which `scrollTo` doesn't reach, so this finds that table view and scrolls it.
private struct NewestRowScroller: NSViewRepresentable {

    let newestID: TimelineItem.ID?
    let isEnabled: Bool

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard isEnabled, newestID != nil else { return }
        // In the same update that adds the row, the table doesn't have it yet.
        DispatchQueue.main.async {
            guard let tableView = view.nearestTableView, tableView.numberOfRows > 0 else { return }
            tableView.scrollRowToVisible(tableView.numberOfRows - 1)
        }
    }
}

private extension NSView {

    /// The table view closest to this view: the first one under the nearest ancestor that has one.
    var nearestTableView: NSTableView? {
        var ancestor = superview
        while let view = ancestor {
            if let tableView = view.firstDescendant(of: NSTableView.self) {
                return tableView
            }
            ancestor = view.superview
        }
        return nil
    }

    func firstDescendant<View: NSView>(of type: View.Type) -> View? {
        for subview in subviews {
            if let match = subview as? View ?? subview.firstDescendant(of: type) {
                return match
            }
        }
        return nil
    }
}

#endif
