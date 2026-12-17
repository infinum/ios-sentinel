//
//  SentinelCompanionApp.swift
//  SentinelCompanion
//
//  Created by Nikola Simunko on 13.10.2026..
//

import SwiftUI
import SentinelCompanionKit

@main
struct SentinelCompanionApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // A single window, as the app shows one device at a time.
        Window("Sentinel Companion", id: "main") {
            SentinelCompanionView(agentSettings: appDelegate.agentSettings)
                .frame(minWidth: 860, minHeight: 520)
        }

        Settings {
            TabView {
                AgentAccessSettingsView(settings: appDelegate.agentSettings)
                    .tabItem {
                        Label("Agent Access", systemImage: "sparkles")
                    }
            }
        }
    }
}

// MARK: - App delegate

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {

    /// What AI agents may see, shared by the window, the settings and the server.
    let agentSettings = AgentAccessSettings()
    private lazy var agentServer = AgentServer(
        settings: agentSettings,
        access: CompanionAgentAccess(settings: agentSettings)
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        // While the app hosts the unit tests, they run servers of their own.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        agentServer.followSettings()
    }

    /// Devices stay connected with the window closed; the Dock icon or the Window menu opens it again.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
