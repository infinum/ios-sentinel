//
//  LogTable.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The log messages, oldest first. It follows the newest message while `followsNewest` is on.
struct LogTable: View {

    let messages: [RemoteLogMessage]
    @Binding var selection: RemoteLogMessage.ID?
    let followsNewest: Bool

    var body: some View {
        Table(messages, selection: $selection) {
            TableColumn("Time") { message in
                Text(message.createdAt, format: Date.FormatStyle.logTime)
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            .width(
                min: 84,
                ideal: 100,
                max: 120
            )

            TableColumn("Level") { message in
                LogLevelTag(level: message.level)
            }
            .width(
                min: 64,
                ideal: 72,
                max: 90
            )

            TableColumn("Label") { message in
                Text(message.label)
                    .lineLimit(1)
                    .foregroundColor(.secondary)
            }
            .width(
                min: 60,
                ideal: 90,
                max: 160
            )

            TableColumn("Message") { message in
                Text(message.summary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .background(
            NewestRowScroller(
                newestID: messages.last?.id,
                isEnabled: followsNewest
            )
        )
    }
}

// MARK: - Level tag

/// A message's level as a small coloured capsule.
struct LogLevelTag: View {

    let level: RemoteLogMessage.Level

    var body: some View {
        Text(level.title)
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(level.color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(level.color.opacity(0.18)))
    }
}

#endif
