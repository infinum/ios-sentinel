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

/// One device's session: the Network or the Logs view, and the toolbar that switches and filters them.
///
/// Each view's search, filters, selection and divider live here, so switching views doesn't reset them.
struct SessionView: View {

    enum Tab: Hashable {
        case network
        case logs
    }

    @ObservedObject var device: RemoteDevice
    @ObservedObject var mockStore: RemoteAPIMockStore
    @ObservedObject var agentSettings: AgentAccessSettings
    let waitingDeviceCount: Int
    let switchDevice: () -> Void

    @State private var tab = Tab.network
    @State private var networkFilter = TimelineFilter()
    @State private var selectedRequestID: TimelineItem.ID?
    @State private var networkFraction: CGFloat = 0.5
    @State private var logFilter = LogFilter()
    @State private var selectedMessageID: RemoteLogMessage.ID?
    @State private var logsFraction: CGFloat = 0.5
    @State private var editor: APIMockEditorRoute?
    @State private var isShowingMocks = false

    var body: some View {
        VStack(spacing: 0) {
            banners
            switch tab {
            case .network:
                NetworkView(
                    device: device,
                    mockStore: mockStore,
                    filter: networkFilter,
                    selectedID: $selectedRequestID,
                    fraction: $networkFraction,
                    editor: $editor,
                    sharing: requestSharing
                )
            case .logs:
                LogsView(
                    device: device,
                    filter: logFilter,
                    selectedID: $selectedMessageID,
                    fraction: $logsFraction,
                    sharing: messageSharing
                )
            }
        }
        .background(tabShortcuts)
        .navigationTitle(device.info.appName)
        .searchable(
            text: searchText,
            placement: .toolbar,
            prompt: searchPrompt
        )
        .toolbar {
            ToolbarItem(placement: .navigation) {
                DeviceMenu(
                    device: device,
                    waitingDeviceCount: waitingDeviceCount,
                    switchDevice: switchDevice
                )
            }
            ToolbarItem(placement: .principal) {
                tabPicker
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Toggle(isOn: pausedBinding) {
                    if device.isPaused {
                        Label("Resume", systemImage: "play.fill")
                    } else {
                        Label("Pause", systemImage: "pause.fill")
                    }
                }
                .help("Stop both views from moving while you read them.")
                switch tab {
                case .network:
                    Toggle("Errors", isOn: $networkFilter.showsErrorsOnly)
                        .toggleStyle(.button)
                    Toggle("Mocked", isOn: $networkFilter.showsMockedOnly)
                        .toggleStyle(.button)
                    hostPicker
                case .logs:
                    levelPicker
                }
                Button {
                    clearShownView()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .disabled(isShownViewEmpty)
                Button {
                    isShowingMocks.toggle()
                } label: {
                    Label(mocksTitle, systemImage: "theatermasks")
                        .labelStyle(.titleAndIcon)
                }
                .popover(isPresented: $isShowingMocks, arrowEdge: .bottom) {
                    MocksPopover(store: mockStore) { route in
                        isShowingMocks = false
                        // The mock panel is part of the Network view.
                        tab = .network
                        editor = route
                    }
                }
                AgentMenu(settings: agentSettings)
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
        if device.droppedEventCount > 0 {
            banner("\(device.droppedEventCount) requests and messages were left out because the connection fell behind.")
        }
        if device.isPaused, pendingCount > 0 {
            HStack {
                Text("↓ \(pendingCount) new")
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

    var tabPicker: some View {
        Picker("View", selection: $tab) {
            Text("Network").tag(Tab.network)
            Text("Logs").tag(Tab.logs)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .help("Network (⌘1) or Logs (⌘2)")
    }

    /// ⌘1 and ⌘2. A segmented picker can't take keyboard shortcuts, so these buttons, which can't be seen or
    /// clicked, do.
    var tabShortcuts: some View {
        ZStack {
            Button("Network") {
                tab = .network
            }
            .keyboardShortcut("1", modifiers: .command)
            Button("Logs") {
                tab = .logs
            }
            .keyboardShortcut("2", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    var mocksTitle: String {
        let count = mockStore.activeMocks.count
        return count > 0 ? "Mocks (\(count))" : "Mocks"
    }

    var hostPicker: some View {
        Picker("Host", selection: $networkFilter.host) {
            Text("All Hosts").tag(String?.none)
            ForEach(device.hosts.sorted(), id: \.self) { host in
                Text(host).tag(String?.some(host))
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: 200)
    }

    var levelPicker: some View {
        Picker("Level", selection: $logFilter.threshold) {
            ForEach(LogFilter.Threshold.allCases, id: \.self) { threshold in
                Text(threshold.title).tag(threshold)
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: 160)
    }

    func banner(_ message: String) -> some View {
        Text(message)
            .font(.caption1Regular)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.orange.opacity(0.15))
    }
}

// MARK: - Shown view

private extension SessionView {

    var searchText: Binding<String> {
        switch tab {
        case .network:
            return $networkFilter.searchText
        case .logs:
            return $logFilter.searchText
        }
    }

    var searchPrompt: String {
        switch tab {
        case .network:
            return "URL, method or status"
        case .logs:
            return "Message or label"
        }
    }

    /// What the shown view has waiting while paused.
    var pendingCount: Int {
        switch tab {
        case .network:
            return device.timeline.pendingItems.count
        case .logs:
            return device.logs.pendingItems.count
        }
    }

    var isShownViewEmpty: Bool {
        switch tab {
        case .network:
            return device.timeline.items.isEmpty && device.timeline.pendingItems.isEmpty
        case .logs:
            return device.logs.items.isEmpty && device.logs.pendingItems.isEmpty
        }
    }

    func clearShownView() {
        switch tab {
        case .network:
            selectedRequestID = nil
            networkFilter.host = nil
            device.clearTimeline()
        case .logs:
            selectedMessageID = nil
            device.clearLogs()
        }
    }

    var pausedBinding: Binding<Bool> {
        Binding(
            get: { device.isPaused },
            set: { device.setPaused($0) }
        )
    }

    /// The Network view's share controls, in the Selected sharing mode.
    var requestSharing: RowSharing? {
        guard agentSettings.mode == .selected else { return nil }
        let device = device
        let filter = networkFilter
        return RowSharing(
            sharedIDs: device.sharedRequestIDs,
            setShared: { device.setShared($0, requests: $1) },
            shareAllVisible: { device.shareVisibleRequests(matching: filter) }
        )
    }

    /// The Logs view's share controls, in the Selected sharing mode.
    var messageSharing: RowSharing? {
        guard agentSettings.mode == .selected else { return nil }
        let device = device
        let filter = logFilter
        return RowSharing(
            sharedIDs: device.sharedMessageIDs,
            setShared: { device.setShared($0, messages: $1) },
            shareAllVisible: { device.shareVisibleMessages(matching: filter) }
        )
    }
}

#endif
