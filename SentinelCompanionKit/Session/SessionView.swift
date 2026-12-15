//
//  SessionView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SentinelRemote
import SwiftUI

/// One device's session: the timeline, the inspector and the toolbar that filters them.
struct SessionView: View {

    @ObservedObject var device: RemoteDevice
    @ObservedObject var mockStore: RemoteAPIMockStore
    let waitingDeviceCount: Int
    let switchDevice: () -> Void

    @State private var filter = TimelineFilter()
    @State private var selectedID: TimelineItem.ID?
    @State private var editor: APIMockEditorRoute?
    @State private var isShowingMocks = false
    @State private var timelineFraction: CGFloat = 0.5

    var body: some View {
        let visibleItems = filteredItems
        VStack(spacing: 0) {
            banners
            HStack(spacing: 0) {
                ResizableSplit(
                    fraction: $timelineFraction,
                    minLeadingWidth: 320,
                    minTrailingWidth: 280
                ) {
                    TimelineTable(
                        items: visibleItems,
                        selection: $selectedID,
                        // A selection the filters hide isn't being read, so it doesn't hold the timeline still.
                        followsNewest: !device.timeline.isPaused && !visibleItems.contains { $0.id == selectedID }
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
        }
        .onChange(of: selectedItem == nil) { isGone in
            // The selected request was trimmed off or cleared.
            if isGone, selectedID != nil {
                selectedID = nil
            }
        }
        .navigationTitle(device.info.appName)
        .searchable(
            text: $filter.searchText,
            placement: .toolbar,
            prompt: "URL, method or status"
        )
        .toolbar {
            ToolbarItem(placement: .navigation) {
                DeviceMenu(
                    device: device,
                    waitingDeviceCount: waitingDeviceCount,
                    switchDevice: switchDevice
                )
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Toggle(isOn: pausedBinding) {
                    if device.timeline.isPaused {
                        Label("Resume", systemImage: "play.fill")
                    } else {
                        Label("Pause", systemImage: "pause.fill")
                    }
                }
                .help("Stop the timeline from moving while you read it.")
                Toggle("Errors", isOn: $filter.showsErrorsOnly)
                    .toggleStyle(.button)
                Toggle("Mocked", isOn: $filter.showsMockedOnly)
                    .toggleStyle(.button)
                hostPicker
                Button {
                    selectedID = nil
                    filter.host = nil
                    device.clearTimeline()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .disabled(device.timeline.items.isEmpty && device.timeline.pendingItems.isEmpty)
                Button {
                    isShowingMocks.toggle()
                } label: {
                    Label(mocksTitle, systemImage: "theatermasks")
                        .labelStyle(.titleAndIcon)
                }
                .popover(isPresented: $isShowingMocks, arrowEdge: .bottom) {
                    MocksPopover(store: mockStore) { route in
                        isShowingMocks = false
                        editor = route
                    }
                }
            }
        }
    }
}

// MARK: - Parts

private extension SessionView {

    @ViewBuilder
    var banners: some View {
        switch device.state {
        case .disconnected(let message, let canReconnect):
            banner(canReconnect ? "\(message) Waiting for it to come back." : message)
        case .pairing(let code):
            banner("Waiting for \(device.info.deviceName) to confirm the code \(code.formattedPairingCode).")
        case .connected:
            EmptyView()
        }
        if device.droppedNetworkEntryCount > 0 {
            banner("\(device.droppedNetworkEntryCount) requests were left out because the connection fell behind.")
        }
        if device.timeline.isPaused, !device.timeline.pendingItems.isEmpty {
            HStack {
                Text("↓ \(device.timeline.pendingItems.count) new")
                Spacer()
                Button("Resume") {
                    device.setPaused(false)
                }
            }
            .font(.caption1Regular)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.12))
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

    var mocksTitle: String {
        let count = mockStore.activeMocks.count
        return count > 0 ? "Mocks (\(count))" : "Mocks"
    }

    var hostPicker: some View {
        Picker("Host", selection: $filter.host) {
            Text("All Hosts").tag(String?.none)
            ForEach(device.hosts.sorted(), id: \.self) { host in
                Text(host).tag(String?.some(host))
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: 200)
    }

    func banner(_ message: String) -> some View {
        Text(message)
            .font(.caption1Regular)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.orange.opacity(0.15))
    }

    var selectedItem: TimelineItem? {
        guard let selectedID else { return nil }
        return device.timeline.items.first { $0.id == selectedID }
    }

    var filteredItems: [TimelineItem] {
        device.timeline.items.filter(filter.matches)
    }

    var pausedBinding: Binding<Bool> {
        Binding(
            get: { device.timeline.isPaused },
            set: { device.setPaused($0) }
        )
    }
}

#endif
