//
//  NewestRowScroller.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import AppKit
import SwiftUI

/// Scrolls the table it's the background of to its last row. `ScrollViewReader` can't: a `Table` is an
/// `NSTableView`, which `scrollTo` doesn't reach, so this finds that table view and scrolls it.
struct NewestRowScroller: NSViewRepresentable {

    /// The last row's ID. A new one is a new row to scroll to.
    let newestID: UUID?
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

// MARK: - Finding the table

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
