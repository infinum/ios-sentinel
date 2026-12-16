//
//  LogFilter.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import Sentinel

/// What the Logs view's search field and level menu let through. The two combine.
struct LogFilter: Equatable {

    /// The level menu's choices.
    enum Threshold: CaseIterable, Hashable {
        case all
        case debug
        case info
        case warning
        case error

        var title: String {
            switch self {
            case .all: return "All Levels"
            case .debug: return "Debug and Up"
            case .info: return "Info and Up"
            case .warning: return "Warning and Up"
            case .error: return "Error and Up"
            }
        }

        /// The least severe level let through, or `nil` for every level.
        var minimumLevel: RemoteLogMessage.Level? {
            switch self {
            case .all: return nil
            case .debug: return RemoteLogMessage.Level.debug
            case .info: return RemoteLogMessage.Level.info
            case .warning: return RemoteLogMessage.Level.warning
            case .error: return RemoteLogMessage.Level.error
            }
        }
    }

    var searchText = ""
    var threshold = Threshold.all

    var isActive: Bool {
        !query.isEmpty || threshold != Threshold.all
    }

    func matches(_ message: RemoteLogMessage) -> Bool {
        if let minimumLevel = threshold.minimumLevel, message.level < minimumLevel {
            return false
        }
        guard !query.isEmpty else { return true }
        // `range(of:options:)` rather than lowercasing, so a 64 KB text isn't copied on every redraw.
        return message.label.range(of: query, options: .caseInsensitive) != nil
            || message.text.range(of: query, options: .caseInsensitive) != nil
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespaces)
    }
}
