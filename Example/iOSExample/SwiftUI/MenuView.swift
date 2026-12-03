//
//  MenuView.swift
//  Example-iOS
//
//  Created by Nikola Simunko on 22.09.2025..
//

import SwiftUI

/// Demonstrates `ClearAppDataTool`: save the current state, clear the app data from Sentinel, then
/// relaunch — both values should read as empty again. Also seeds sample crashes for `CrashDetectionTool`
/// and freezes the main thread for `HangDetectionTool`.
///
/// Also demonstrates `APIMockingTool`: switch on a repository mock in Sentinel, then fetch the repository.
struct MenuView: View {

    @State private var userDefaultsValue: String?
    @State private var keychainValue: String?
    @State private var repositoryValue: String?
    @State private var isFetchingRepository = false

    var body: some View {
        List {
            Section(header: Text("Stored state")) {
                row(title: "User defaults", description: userDefaultsValue)
                row(title: "Keychain", description: keychainValue)
            }

            Section {
                Button("Save current state") {
                    StoredDataProvider.save()
                    reload()
                }
            }

            Section(footer: Text("Fills the Crash Detection tool with sample crashes.")) {
                Button("Add sample crashes") {
                    SampleCrashes.seed()
                }
            }

            Section(
                header: Text("Hang detection"),
                footer: Text("Freezes the main thread. On a device, MetricKit reports the hang to the Hang Detection tool shortly after it ends or on a later launch.")
            ) {
                ForEach([3, 10], id: \.self) { seconds in
                    Button("Freeze main thread for \(seconds) s") {
                        Thread.sleep(forTimeInterval: TimeInterval(seconds))
                    }
                }
            }

            Section(
                header: Text("API mocking"),
                footer: Text("Switch on a Repository mock in Sentinel → Tools → API Mocking, then fetch again.")
            ) {
                row(title: "GitHub repository", description: repositoryValue ?? "Not fetched")
                Button(isFetchingRepository ? "Fetching…" : "Fetch repository") {
                    fetchRepository()
                }
                .disabled(isFetchingRepository)
            }
        }
        .listStyle(InsetGroupedListStyle())
        .navigationTitle("Menu")
        // On iOS 14 and 15 the root view's hidden bar carries over to pushed views.
        .navigationBarHidden(false)
        .onAppear(perform: reload)
    }
}

// MARK: - Helpers

private extension MenuView {

    func row(title: String, description: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(description ?? "No data stored")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }

    func reload() {
        userDefaultsValue = StoredDataProvider.userDefaultsValue
        keychainValue = StoredDataProvider.keychainValue
    }

    func fetchRepository() {
        isFetchingRepository = true
        Task {
            repositoryValue = await RepositoryProvider.fetch()
            isFetchingRepository = false
        }
    }
}
