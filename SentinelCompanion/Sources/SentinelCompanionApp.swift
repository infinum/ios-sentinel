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
            SentinelCompanionView()
                .frame(minWidth: 860, minHeight: 520)
        }
    }
}

// MARK: - App delegate

private final class AppDelegate: NSObject, NSApplicationDelegate {

    /// Devices stay connected with the window closed; the Dock icon or the Window menu opens it again.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
