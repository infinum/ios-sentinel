//
//  RequestInspector.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import AppKit
import Sentinel
import SwiftUI

/// The selected request: Request, Response and Timing tabs, and the actions on it.
struct RequestInspector: View {

    private enum Tab: Hashable {
        case request
        case response
        case timing
    }

    fileprivate enum Part: Hashable {
        case headers
        case body
        case raw
    }

    let entry: RemoteNetworkEntry
    /// `false` while the device is away, as a new mock couldn't reach it.
    let canMock: Bool
    let mockResponse: () -> Void

    @State private var tab = Tab.response
    @State private var part = Part.body

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Picker("Tab", selection: $tab) {
                Text("Request").tag(Tab.request)
                Text("Response").tag(Tab.response)
                Text("Timing").tag(Tab.timing)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch tab {
            case .request:
                partPicker
                content(headers: entry.requestHeaders, body: entry.requestBody)
            case .response:
                partPicker
                if entry.isCompleted {
                    content(headers: entry.responseHeaders, body: entry.responseBody)
                } else {
                    placeholder("Waiting for the response…")
                }
            case .timing:
                timing
            }
            HStack {
                Button("Copy as cURL") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(CurlCommand.make(for: entry), forType: .string)
                }
                Button("Mock This Response", action: mockResponse)
                    .disabled(!canMock || !entry.isCompleted)
                Spacer()
            }
        }
        .padding(12)
    }
}

// MARK: - Parts

private extension RequestInspector {

    var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(entry.method.uppercased()) \(entry.url)")
                .font(.system(.body, design: .monospaced))
                .lineLimit(3)
                .textSelection(.enabled)
            HStack(spacing: 12) {
                Text(entry.statusText)
                    .foregroundColor(entry.statusColor)
                if !entry.durationText.isEmpty {
                    Text(entry.durationText)
                }
                if entry.isMocked {
                    Text("MOCK")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange.opacity(0.3)))
                }
            }
            .font(.caption1Regular)
            .foregroundColor(.secondary)
            if let error = entry.errorDescription {
                Text(error)
                    .font(.caption1Regular)
                    .foregroundColor(.red)
            }
        }
    }

    var partPicker: some View {
        Picker("Part", selection: $part) {
            Text("Headers").tag(Part.headers)
            Text("Body").tag(Part.body)
            Text("Raw").tag(Part.raw)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    func content(headers: [String: String], body: RemoteNetworkEntry.Body?) -> some View {
        MessageContent(
            headers: headers,
            messageBody: body,
            part: part
        )
        .equatable()
    }

    var timing: some View {
        Form {
            LabeledContent("Started") {
                Text(entry.createdAt, format: Date.FormatStyle().hour().minute().second())
            }
            LabeledContent("Duration", value: entry.durationText.isEmpty ? "In flight" : entry.durationText)
        }
        .formStyle(.grouped)
    }

    func placeholder(_ text: String) -> some View {
        Text(text)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Content

private extension RequestInspector {

    /// The headers or body of a request or response. Equatable, so the body is parsed again only when it
    /// changes, not on every message the device sends while the request is selected.
    struct MessageContent: View, Equatable {

        let headers: [String: String]
        let messageBody: RemoteNetworkEntry.Body?
        let part: Part

        var body: some View {
            switch part {
            case .headers:
                ReadOnlyTextView(text: Self.text(of: headers))
            case .body:
                if let messageBody, let root = JSONNode.parse(messageBody) {
                    JSONTreeView(root: root)
                } else {
                    ReadOnlyTextView(text: messageBody?.displayText ?? "No body")
                }
            case .raw:
                ReadOnlyTextView(text: messageBody?.rawText ?? "No body")
            }
        }

        static func text(of headers: [String: String]) -> String {
            guard !headers.isEmpty else { return "No headers" }
            return headers
                .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
                .map { "\($0.key): \($0.value)" }
                .joined(separator: "\n")
        }
    }
}

#endif
