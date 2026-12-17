//
//  MenuView.swift
//  Example-iOS
//
//  Created by Nikola Simunko on 22.09.2025..
//

import Pulse
import SwiftUI

/// Demonstrates `ClearAppDataTool`: save the current state, clear the app data from Sentinel, then
/// relaunch — both values should read as empty again. Also seeds sample crashes for `CrashDetectionTool`.
///
/// Also demonstrates `APIMockingTool`: switch on a repository mock in Sentinel, then fetch the repository.
/// And it stores Pulse messages, for `PulseTool` and Sentinel Companion's Logs view.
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
                header: Text("API mocking"),
                footer: Text("Switch on a Repository mock in Sentinel → Tools → API Mocking, then fetch again.")
            ) {
                row(title: "GitHub repository", description: repositoryValue ?? "Not fetched")
                Button(isFetchingRepository ? "Fetching…" : "Fetch repository") {
                    fetchRepository()
                }
                .disabled(isFetchingRepository)
            }

            Section(
                header: Text("Pulse logs"),
                footer: Text("Stores messages in Pulse. With Sentinel Companion connected, they show up in its Logs view.")
            ) {
                Button("Log a message at each level") {
                    logMessageAtEachLevel()
                }
                Button("Log a message over 64 KB") {
                    logLongMessage()
                }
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

    /// From warning up, the messages carry metadata, so the Companion's detail pane has some to show.
    func logMessageAtEachLevel() {
        for level in LoggerStore.Level.allCases {
            LoggerStore.shared.storeMessage(
                label: "example",
                level: level,
                message: "A \(level.name) message from the example app's menu",
                metadata: level >= .warning ? ["screen": .string("Menu"), "level": .string(level.name)] : nil
            )
        }
    }

    /// Sentinel Companion cuts messages off at 64 KB; this one is about 86 KB.
    func logLongMessage() {
        LoggerStore.shared.storeMessage(
            label: "example",
            level: .debug,
            message: String(repeating: "Sentinel Companion cuts off long messages. ", count: 2_000)
        )
    }
}
