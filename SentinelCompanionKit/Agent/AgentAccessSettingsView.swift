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
    @State private var confirmsRegenerate = false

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
                        Button("Regenerate") {
                            confirmsRegenerate = true
                        }
                        .help("Ends every agent session at once; agents need the new command to connect again.")
                        .confirmationDialog("Regenerate the token?", isPresented: $confirmsRegenerate) {
                            Button("Regenerate", role: .destructive, action: settings.regenerateToken)
                        } message: {
                            Text("Agents using the current token are refused until you add the server again with the new command.")
                        }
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
                Text("Values under these names are masked in everything an agent receives. Names ignore case, spaces, `_` and `-`, so `access_token` also covers `Access-Token`; a name of 5 or more characters also matches names ending with it (`token` covers `sessionToken`), shorter ones only whole names. Headers named like a key are masked too. In log messages and other text, only values after a listed name are masked: `name=value`, `name: value`, `\"name\": \"value\"`, `name => value`, `<name>value</name>`, multipart fields (their first line only), and query items in URLs. A secret with no name next to it, such as a bare token in a sentence, isn't caught, and an unquoted value ends at the first space, `,` or `;`. Selected mode shares only what you've marked.")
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
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        let pasteboard = NSPasteboard.general
        pasteboard.declareTypes([.string, concealed], owner: nil)
        pasteboard.setString(text, forType: .string)
        pasteboard.setString("", forType: concealed)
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
                        Label("Remove \(name)", systemImage: "minus.circle")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help("Remove \(name)")
                }
            }
            HStack {
                TextField("Add a name", text: $newName)
                    .accessibilityLabel("Add to \(title)")
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(AgentRedactor.normalisedKey(trimmedName).isEmpty)
            }
        }
    }

    private var trimmedName: String {
        newName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func add() {
        let name = trimmedName
        newName = ""
        let normalised = AgentRedactor.normalisedKey(name)
        guard !normalised.isEmpty, !names.contains(where: { AgentRedactor.normalisedKey($0) == normalised }) else { return }
        names.append(name)
    }
}

#endif
