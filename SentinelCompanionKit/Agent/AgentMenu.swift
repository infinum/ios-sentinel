//
//  AgentMenu.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import AppKit
import SwiftUI

/// The toolbar's Agent menu: what AI agents may see through the MCP server, and the server's state.
struct AgentMenu: View {

    @ObservedObject var settings: AgentAccessSettings

    var body: some View {
        Menu {
            Picker("Share with Agents", selection: $settings.mode) {
                Text("Off").tag(AgentAccessSettings.SharingMode.off)
                Text("All Requests and Messages").tag(AgentAccessSettings.SharingMode.all)
                Text("Selected Requests and Messages").tag(AgentAccessSettings.SharingMode.selected)
            }
            .pickerStyle(.inline)
            Divider()
            Text(statusText)
            settingsButton
        } label: {
            Label(title, systemImage: "sparkles")
                .labelStyle(.titleAndIcon)
        }
        .help("What AI agents can see through Sentinel Companion's MCP server")
    }
}

// MARK: - Parts

private extension AgentMenu {

    var title: String {
        switch settings.mode {
        case .off:
            return "Agent"
        case .all:
            return "Agent: All"
        case .selected:
            return "Agent: Selected"
        }
    }

    var statusText: String {
        switch settings.serverStatus {
        case .failed(let message):
            return "The server couldn't start: \(message)"
        case .listening(let port):
            return "Listening on 127.0.0.1:\(port)"
        case .starting, .stopped:
            return settings.mode == .off ? "The server is off." : "Starting the server…"
        }
    }

    @ViewBuilder
    var settingsButton: some View {
        if #available(macOS 14, *) {
            SettingsLink {
                Text("Agent Access Settings…")
            }
        } else {
            Button("Agent Access Settings…") {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
        }
    }
}

#endif
