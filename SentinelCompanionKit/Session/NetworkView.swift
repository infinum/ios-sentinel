//
//  NetworkView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The device's timeline beside the selected request's inspector, and the mock panel while a mock is being
/// edited. The session view owns the filter, the selection, the divider and the editor, so they're where they
/// were after a trip to the Logs view.
struct NetworkView: View {

    @ObservedObject var device: RemoteDevice
    @ObservedObject var mockStore: RemoteAPIMockStore
    let filter: TimelineFilter
    @Binding var selectedID: TimelineItem.ID?
    @Binding var fraction: CGFloat
    @Binding var editor: APIMockEditorRoute?
    /// The share column and context menu, in the Selected sharing mode.
    let sharing: RowSharing?

    var body: some View {
        let visibleItems = device.timeline.items.filter(filter.matches)
        HStack(spacing: 0) {
            ResizableSplit(
                fraction: $fraction,
                minLeadingWidth: 320,
                minTrailingWidth: 280
            ) {
                TimelineTable(
                    items: visibleItems,
                    selection: $selectedID,
                    // A selection the filters hide isn't being read, so it doesn't hold the timeline still.
                    followsNewest: !device.timeline.isPaused && !visibleItems.contains { $0.id == selectedID },
                    sharing: sharing
                )
                .overlay {
                    if filter.isActive, visibleItems.isEmpty, !device.timeline.items.isEmpty {
                        Text("No requests match the filters.")
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.bottom, 12)
            } trailing: {
                inspector
            }
            if let editor {
                Divider()
                MockSidePanel(route: editor, store: mockStore) {
                    self.editor = nil
                }
                .transition(.move(edge: .trailing))
            }
        }
        .animation(.default, value: editor?.id)
        .onAppear(perform: dropStaleSelection)
        .onChange(of: selectedItem == nil) { _ in
            dropStaleSelection()
        }
    }
}

// MARK: - Parts

private extension NetworkView {

    /// Clears a selection whose request was trimmed off or cleared, also while the other view was shown.
    func dropStaleSelection() {
        if selectedID != nil, selectedItem == nil {
            selectedID = nil
        }
    }

    @ViewBuilder
    var inspector: some View {
        if let item = selectedItem {
            switch item {
            case .request(let entry):
                RequestInspector(
                    entry: entry,
                    canMock: mockStore.isEditable,
                    mockResponse: {
                        editor = APIMockEditorRoute(
                            mode: APIMockEditorRoute.Mode.create,
                            draft: APIMockDraft(response: entry)
                        )
                    }
                )
            }
        } else {
            Text(device.timeline.items.isEmpty ? "Requests the app makes show up here." : "Select a request.")
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    var selectedItem: TimelineItem? {
        guard let selectedID else { return nil }
        return device.timeline.items.first { $0.id == selectedID }
    }
}

#endif
