//
//  AgentAccessSettingsView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import AppKit
import SwiftUI

/// The Agent Access pane of Sentinel Companion's settings: the MCP server's address and token, the command that
/// adds it to Claude Code, and the redaction rules.
public struct AgentAccessSettingsView: View {

    @ObservedObject private var settings: AgentAccessSettings

    public init(settings: AgentAccessSettings) {
        _settings = ObservedObject(wrappedValue: settings)
    }

    public var body: some View {
        Form {
            Section("Server") {
                LabeledContent("Status", value: statusText)
                LabeledContent("URL") {
                    Text(settings.serverURL ?? "Not listening")
                        .textSelection(.enabled)
                }
                LabeledContent("Token") {
                    HStack {
                        Text(settings.token)
                            .font(.system(.body, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Button("Copy") {
                            copy(settings.token)
                        }
                        Button("Regenerate", action: settings.regenerateToken)
                            .help("Clients using the current token are refused from their next request.")
                    }
                }
            }
            Section("Claude Code") {
                if let command = settings.setupCommand {
                    Text(command)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                    Button("Copy Command") {
                        copy(command)
                    }
                } else {
                    Text("Choose All or Selected in the toolbar's Agent menu to start the server.")
                        .foregroundColor(.secondary)
                }
            }
            Section("Redaction") {
                Text("Values under these names are masked in everything an agent receives. Keys match whole names, ignoring case, `_` and `-`, so `access_token` also covers `accessToken`. Log message text is only searched for key=value, key: value and \"key\": \"value\" pairs, so a secret under another name, or in free text, isn't caught; Selected mode shares only what you've marked.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                RuleList(title: "Header Names", names: $settings.rules.headerNames)
                RuleList(title: "Keys in Bodies, Queries and Metadata", names: $settings.rules.keys)
                Button("Reset to Defaults", action: settings.resetRules)
                    .disabled(settings.rules == AgentRedactionRules.defaults)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 640)
    }
}

// MARK: - Parts

private extension AgentAccessSettingsView {

    var statusText: String {
        switch settings.serverStatus {
        case .failed(let message):
            return "Couldn't start: \(message)"
        case .listening(let port):
            return "Listening on port \(port)"
        case .starting:
            return "Starting…"
        case .stopped:
            return "Off"
        }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - Rule list

/// An editable list of names: remove one with its button, add one by typing it.
private struct RuleList: View {

    let title: String
    @Binding var names: [String]
    @State private var newName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
            if names.isEmpty {
                Text("None")
                    .foregroundColor(.secondary)
            }
            ForEach(names, id: \.self) { name in
                HStack {
                    Text(name)
                        .font(.system(.body, design: .monospaced))
                    Spacer()
                    Button {
                        names.removeAll { $0 == name }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Remove \(name)")
                }
            }
            HStack {
                TextField("Add a name", text: $newName)
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(trimmedName.isEmpty)
            }
        }
    }

    private var trimmedName: String {
        newName.trimmingCharacters(in: .whitespaces)
    }

    private func add() {
        let name = trimmedName
        newName = ""
        guard !name.isEmpty, !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        names.append(name)
    }
}

#endif
