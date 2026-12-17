//
//  RemoteLogMessage.swift
//  Sentinel
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation

/// A message the app logged, as Sentinel Companion shows it.
///
/// It doesn't depend on where it was logged, so sources other than Pulse can produce it too.
package struct RemoteLogMessage: Codable, Equatable, Identifiable, Sendable {

    /// Pulse's levels, which are SwiftLog's, from the least severe.
    package enum Level: String, CaseIterable, Codable, Comparable, Sendable {
        case trace
        case debug
        case info
        case notice
        case warning
        case error
        case critical

        package static func < (lhs: Level, rhs: Level) -> Bool {
            lhs.severity < rhs.severity
        }

        private var severity: Int {
            Level.allCases.firstIndex(of: self) ?? 0
        }
    }

    /// Longer texts are cut off, so one huge message doesn't hold up everything else on the connection.
    package static let maximumTextLength = 64 * 1024

    package var id: UUID
    package var createdAt: Date
    package var level: Level
    package var label: String
    /// The text, cut off at ``maximumTextLength`` bytes of UTF-8.
    package var text: String
    package var isTruncated: Bool
    package var metadata: [String: String]
    /// The name of the file the message was logged in, without its folders.
    package var file: String
    package var function: String
    package var line: Int

    /// Cuts `text` off at ``maximumTextLength`` bytes and `file` down to its name.
    package init(
        id: UUID = UUID(),
        createdAt: Date,
        level: Level,
        label: String,
        text: String,
        metadata: [String: String] = [:],
        file: String,
        function: String,
        line: Int
    ) {
        self.id = id
        self.createdAt = createdAt
        self.level = level
        self.label = label
        if text.utf8.count > Self.maximumTextLength {
            self.text = Self.prefix(of: text, maximumUTF8Count: Self.maximumTextLength)
            isTruncated = true
        } else {
            self.text = text
            isTruncated = false
        }
        self.metadata = metadata
        self.file = (file as NSString).lastPathComponent
        self.function = function
        self.line = line
    }

    /// Roughly the bytes the message takes, to keep the buffered events within a budget.
    package var approximateSize: Int {
        let metadataSize = metadata.reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }
        return text.utf8.count + label.utf8.count + metadataSize + file.utf8.count + function.utf8.count
    }
}

// MARK: - Cutting off

private extension RemoteLogMessage {

    /// The longest run of whole characters from the start of `text` that fits in `maximumUTF8Count` bytes.
    static func prefix(of text: String, maximumUTF8Count: Int) -> String {
        var text = text
        // A bridged string may be stored as UTF-16; in native UTF-8 storage, UTF-8 and character indices
        // compare by byte offset.
        text.makeContiguousUTF8()
        let limit = text.utf8.index(text.utf8.startIndex, offsetBy: maximumUTF8Count)
        var end = text.startIndex
        while end < text.endIndex {
            let next = text.index(after: end)
            guard next <= limit else { break }
            end = next
        }
        return String(text[..<end])
    }
}
