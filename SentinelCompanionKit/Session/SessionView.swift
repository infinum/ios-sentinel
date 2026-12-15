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

    var body: some View {
        VStack(spacing: 0) {
            banners
            HStack(spacing: 0) {
                HSplitView {
                    TimelineTable(
                        items: filteredItems,
                        selection: $selectedID,
                        followsNewest: !device.timeline.isPaused && selectedID == nil
                    )
                    .frame(minWidth: 420)
                    inspector
                        .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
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
        .navigationTitle(device.info.appName)
        .searchable(text: $filter.searchText, placement: .toolbar, prompt: "URL, method or status")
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
                    Label("Pause", systemImage: "pause.fill")
                }
                .help("Stop the timeline from moving while you read it.")
                Toggle("Errors", isOn: $filter.showsErrorsOnly)
                    .toggleStyle(.button)
                Toggle("Mocked", isOn: $filter.showsMockedOnly)
                    .toggleStyle(.button)
                hostPicker
                Button {
                    selectedID = nil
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
        case .disconnected(let message):
            banner("Disconnected: \(message) Waiting for it to come back.")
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
        if let item = device.timeline.items.first(where: { $0.id == selectedID }) {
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
            ForEach(TimelineFilter.hosts(in: device.timeline.items), id: \.self) { host in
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
