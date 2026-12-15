//
//  APIMockingView.swift
//  Sentinel
//
//  Created by Nikola Simunko on 13.10.2026..
//

import SwiftUI

package struct APIMockingView<Store: APIMockStoring>: View {

    let title: String
    // Observed rather than owned: the app's store is a singleton, and Sentinel Companion's belongs to its device,
    // so either survives `SentinelListView` rebuilding this view.
    @ObservedObject var store: Store
    /// The request toast switch, which only the device's own mocks have.
    var requestToasts: Binding<Bool>? = nil
    @State private var searchText = ""
    @State private var editor: APIMockEditorRoute?
    @State private var expandedGroups: Set<String> = []
    @State private var mockPendingDeletion: APIMock?

    package init(title: String, store: Store, requestToasts: Binding<Bool>? = nil) {
        self.title = title
        self.store = store
        self.requestToasts = requestToasts
    }

    package var body: some View {
        List {
            Section(footer: Text(activeSummary)) {
                Toggle("Enabled", isOn: masterSwitch)
                    #if os(macOS)
                    .toggleStyle(.switch)
                    #endif
                    .disabled(!store.isEditable)
                    .accessibilityIdentifier(AccessibilityIdentifier.apiMockingMasterSwitch)
                #if os(iOS)
                if let requestToasts {
                    Toggle("Show a toast for mocked requests", isOn: requestToasts)
                        .accessibilityIdentifier(AccessibilityIdentifier.apiMockingRequestToastSwitch)
                }
                #endif
            }

            #if os(macOS)
            // Searchable's toolbar and sidebar placements belong to Sentinel's own window, so search lives inline.
            Section {
                HStack {
                    TextField("Search mocks", text: $searchText)
                    Button("New mock", action: createMock)
                        .disabled(!store.isEditable)
                        .accessibilityIdentifier(AccessibilityIdentifier.apiMockingNewButton)
                }
            }
            #endif

            Section(header: Text("Local mocks")) {
                if filteredLocalMocks.isEmpty {
                    Text(localMocksPlaceholder)
                        .font(.caption1Regular)
                        .foregroundColor(.secondary)
                }
                rows(for: filteredLocalMocks, isLocal: true)
            }

            if !store.appMocks.isEmpty {
                Section(header: Text("App mocks")) {
                    rows(for: filteredAppMocks, isLocal: false)
                }
            }
        }
        .pushedListTopMargin(isPushed: true)
        #if os(iOS)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search mocks"
        )
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: createMock) {
                    Image(systemName: "plus")
                }
                .disabled(!store.isEditable)
                .accessibilityLabel("New mock")
                .accessibilityIdentifier(AccessibilityIdentifier.apiMockingNewButton)
            }
        }
        #endif
        .navigationTitle(title)
        // Asks first, like Delete in the editor, as a local mock can hold a long pasted body.
        .alert(item: $mockPendingDeletion) { mock in
            Alert(
                title: Text("Delete “\(mock.name)”?"),
                message: Text("This can't be undone."),
                primaryButton: .destructive(Text("Delete")) { store.delete(mock) },
                secondaryButton: .cancel()
            )
        }
        .sheet(item: $editor) { route in
            APIMockEditorView(
                route: route,
                isEditable: store.isEditable,
                save: store.save,
                delete: store.delete,
                dismiss: { editor = nil }
            )
        }
    }
}

// MARK: - Rows

private extension APIMockingView {

    func rows(for mocks: [APIMock], isLocal: Bool) -> some View {
        ForEach(APIMockListEntry.entries(for: mocks)) { entry in
            switch entry {
            case .mock(let mock):
                row(for: mock, isLocal: isLocal)
            case .group(let name, let mocks):
                DisclosureGroup(isExpanded: isExpanded(group: name, isLocal: isLocal)) {
                    ForEach(mocks) { mock in
                        row(for: mock, isLocal: isLocal)
                    }
                } label: {
                    groupLabel(name: name, mocks: mocks)
                }
            }
        }
    }

    func groupLabel(name: String, mocks: [APIMock]) -> some View {
        let enabledCount = mocks.filter(store.isEnabled).count
        return VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.body1Bold)
            Text("\(mocks.count) \(mocks.count == 1 ? "mock" : "mocks") · \(enabledCount) on")
                .font(.caption1Regular)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier(AccessibilityIdentifier.apiMockingGroup(name))
    }

    /// Groups start collapsed, and open while a search matches mocks in them.
    func isExpanded(group: String, isLocal: Bool) -> Binding<Bool> {
        // The same name can be used in both sections, which expand on their own.
        let key = "\(isLocal ? "local" : "app").\(group)"
        return Binding(
            get: { !searchText.isEmpty || expandedGroups.contains(key) },
            set: { isExpanded in
                if isExpanded {
                    expandedGroups.insert(key)
                } else {
                    expandedGroups.remove(key)
                }
            }
        )
    }

    func row(for mock: APIMock, isLocal: Bool) -> some View {
        APIMockRow(
            mock: mock,
            warning: store.warning(for: mock),
            isOn: Binding(
                get: { store.isEnabled(mock) },
                set: { store.setEnabled($0, for: mock) }
            ),
            isEditable: store.isEditable,
            didSelect: { open(mock, isLocal: isLocal) }
        )
        .swipeActions {
            if isLocal && store.isEditable {
                Button(role: .destructive) {
                    mockPendingDeletion = mock
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            Button {
                duplicate(mock)
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
        }
        .contextMenu {
            Button {
                duplicate(mock)
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            if isLocal && store.isEditable {
                Button(role: .destructive) {
                    mockPendingDeletion = mock
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }
}

// MARK: - Actions

private extension APIMockingView {

    func createMock() {
        editor = APIMockEditorRoute(mode: .create, draft: APIMockDraft())
    }

    func open(_ mock: APIMock, isLocal: Bool) {
        editor = APIMockEditorRoute(
            mode: isLocal ? .editLocal : .viewApp,
            draft: APIMockDraft(mock: mock)
        )
    }

    func duplicate(_ mock: APIMock) {
        editor = APIMockEditorRoute(mode: .create, draft: APIMockDraft(copying: mock))
    }
}

// MARK: - Helpers

private extension APIMockingView {

    var masterSwitch: Binding<Bool> {
        Binding(
            get: { store.isMockingEnabled },
            set: { store.setMockingEnabled($0) }
        )
    }

    var activeSummary: String {
        guard store.isMockingEnabled else { return "Mocking is off. Every request goes to the network." }
        switch store.activeMocks.count {
        case 0: return "No mock is switched on."
        case 1: return "1 mock answers requests."
        case let count: return "\(count) mocks answer requests."
        }
    }

    var localMocksPlaceholder: String {
        guard searchText.isEmpty else { return "No local mock matches the search." }
        #if os(macOS)
        return "Create a mock with New mock, or duplicate an app mock."
        #else
        return "Create a mock with +, or duplicate an app mock."
        #endif
    }

    var filteredLocalMocks: [APIMock] {
        store.localMocks.filter(matchesSearch)
    }

    var filteredAppMocks: [APIMock] {
        store.appMocks.filter(matchesSearch)
    }

    func matchesSearch(_ mock: APIMock) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return true }
        return [mock.name, mock.description, mock.group ?? "", mock.url.pattern]
            .contains { $0.lowercased().contains(query) }
    }
}
