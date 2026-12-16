//
//  LogDetail.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import AppKit
import Sentinel
import SwiftUI

/// The selected log message: where it came from, its whole text and its metadata.
struct LogDetail: View {

    let message: RemoteLogMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            ReadOnlyTextView(text: message.text)
            if message.isTruncated {
                Text("Only the first \(RemoteLogMessage.maximumTextLength / 1024) KB of the message reached the Mac.")
                    .font(.caption1Regular)
                    .foregroundColor(.secondary)
            }
            if !message.metadata.isEmpty {
                metadata
            }
            HStack {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(message.text, forType: .string)
                }
                Spacer()
            }
        }
        .padding(12)
    }
}

// MARK: - Parts

private extension LogDetail {

    var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                LogLevelTag(level: message.level)
                Text(message.label)
                    .font(.headline)
                    .textSelection(.enabled)
                Spacer()
                Text(message.createdAt, format: Date.FormatStyle.logTime)
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            Text(message.sourceText)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)
        }
    }

    /// A grid rather than a grouped `Form`, which can be backed by a table view that `NewestRowScroller` would
    /// find instead of the log table.
    var metadata: some View {
        ScrollView {
            Grid(
                alignment: .leadingFirstTextBaseline,
                horizontalSpacing: 12,
                verticalSpacing: 4
            ) {
                ForEach(metadataKeys, id: \.self) { key in
                    GridRow {
                        Text(key)
                            .foregroundColor(.secondary)
                        Text(message.metadata[key] ?? "")
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .frame(maxHeight: 180)
    }

    var metadataKeys: [String] {
        message.metadata.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}

#endif
