//
//  RowSharing.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import SwiftUI

/// What a table needs to show and change its rows' sharing marks, in the Selected sharing mode.
struct RowSharing {

    let sharedIDs: Set<UUID>
    let setShared: (Bool, Set<UUID>) -> Void
    /// Marks the rows the filters show.
    let shareAllVisible: () -> Void
}

/// A row's mark in the share column.
struct ShareToggle: View {

    let isShared: Bool
    let setShared: (Bool) -> Void

    var body: some View {
        Toggle(
            "Share with Agent",
            isOn: Binding(
                get: { isShared },
                set: setShared
            )
        )
        .toggleStyle(.checkbox)
        .labelsHidden()
        .help(isShared ? "Shared with AI agents" : "Not shared with AI agents")
    }
}

/// The rows' context menu: the rows it was opened on, and every row the filters show.
struct SharingMenuItems: View {

    let ids: Set<UUID>
    let sharing: RowSharing

    var body: some View {
        if !ids.isEmpty {
            Button("Share with Agent") {
                sharing.setShared(true, ids)
            }
            Button("Stop Sharing") {
                sharing.setShared(false, ids)
            }
            Divider()
        }
        Button("Share All Visible", action: sharing.shareAllVisible)
    }
}

#endif
