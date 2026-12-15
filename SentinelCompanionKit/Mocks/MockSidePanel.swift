//
//  MockSidePanel.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The mock editor beside the timeline, so the next request can be watched after saving.
struct MockSidePanel: View {

    static let width: CGFloat = 400

    let route: APIMockEditorRoute
    @ObservedObject var store: RemoteAPIMockStore
    let close: () -> Void

    var body: some View {
        APIMockEditorView(
            route: route,
            isEditable: store.isEditable,
            save: store.save,
            delete: store.delete,
            dismiss: close,
            usesDialogShortcuts: false
        )
        // A new route starts a new draft; without this the editor would keep the previous one's state.
        .id(route.id)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
    }
}

#endif
