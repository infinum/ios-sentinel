//
//  MocksPopover.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The toolbar's mocks: the main switch and a checklist. Editing opens the side panel.
struct MocksPopover: View {

    @ObservedObject var store: RemoteAPIMockStore
    let edit: (APIMockEditorRoute) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("API mocking", isOn: mockingBinding)
                .toggleStyle(.switch)
            Divider()
            if store.localMocks.isEmpty && store.appMocks.isEmpty {
                Text("The app has no mocks yet.")
                    .foregroundColor(.secondary)
            } else {
                List {
                    if !store.localMocks.isEmpty {
                        Section("Made in Sentinel") {
                            rows(store.localMocks, mode: APIMockEditorRoute.Mode.editLocal)
                        }
                    }
                    if !store.appMocks.isEmpty {
                        Section("From the app") {
                            rows(store.appMocks, mode: APIMockEditorRoute.Mode.viewApp)
                        }
                    }
                }
                .frame(minHeight: 160, maxHeight: 360)
            }
            Divider()
            Button("New Mock…") {
                edit(APIMockEditorRoute(mode: APIMockEditorRoute.Mode.create, draft: APIMockDraft()))
            }
        }
        .padding(12)
        .frame(width: 340)
        .disabled(!store.isEditable)
    }
}

// MARK: - Helpers

private extension MocksPopover {

    func rows(_ mocks: [APIMock], mode: APIMockEditorRoute.Mode) -> some View {
        ForEach(mocks) { mock in
            HStack {
                Toggle(isOn: enabledBinding(for: mock)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mock.name)
                        if let warning = store.warning(for: mock) {
                            Text(warning)
                                .font(.caption1Regular)
                                .foregroundColor(.orange)
                        }
                    }
                }
                .toggleStyle(.checkbox)
                Spacer()
                Button {
                    edit(APIMockEditorRoute(mode: mode, draft: APIMockDraft(mock: mock)))
                } label: {
                    Image(systemName: mode == APIMockEditorRoute.Mode.viewApp ? "eye" : "pencil")
                }
                .buttonStyle(.borderless)
                .help(mode == APIMockEditorRoute.Mode.viewApp ? "View" : "Edit")
            }
        }
    }

    var mockingBinding: Binding<Bool> {
        Binding(
            get: { store.isMockingEnabled },
            set: { store.setMockingEnabled($0) }
        )
    }

    func enabledBinding(for mock: APIMock) -> Binding<Bool> {
        Binding(
            get: { store.isEnabled(mock) },
            set: { store.setEnabled($0, for: mock) }
        )
    }
}

#endif
