//
//  Presentation.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel
import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: - Presentation

extension RemoteNetworkEntry {

    var statusText: String {
        if let statusCode {
            return "\(statusCode)"
        }
        if errorDescription != nil {
            return "Failed"
        }
        return isCompleted ? "–" : "…"
    }

    var statusColor: Color {
        if errorDescription != nil {
            return .red
        }
        return statusCode.map(Color.httpStatus) ?? .secondary
    }

    var durationText: String {
        guard let duration else { return "" }
        return duration < 1 ? "\(Int(duration * 1000)) ms" : String(format: "%.2f s", duration)
    }
}

extension RemoteNetworkEntry.Body {

    var displayText: String {
        guard let text = readableText else {
            return "\(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)) of binary data"
        }
        guard isTruncated else {
            return JSONFormatter.prettyPrinted(text) ?? text
        }
        let shown = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        return "\(text)\n\n— Showing the first \(shown) of \(total). —"
    }

    /// The body as sent, without formatting, with a note when it was cut off.
    var rawText: String {
        guard let text = readableText else { return displayText }
        guard isTruncated else { return text }
        let shown = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        return "\(text)\n\n— Showing the first \(shown) of \(total). —"
    }

    /// The body as UTF-8 text. A cut-off body may end partway through a character, which is dropped.
    var readableText: String? {
        for trailingBytes in 0...3 where data.count >= trailingBytes {
            if let text = String(data: data.dropLast(trailingBytes), encoding: .utf8) {
                return text
            }
            guard isTruncated else { return nil }
        }
        return nil
    }
}

#if os(macOS)

/// An `NSTextView`, as SwiftUI's `Text` slows to a crawl on a body of a megabyte. ⌘F opens its find bar.
struct ReadOnlyTextView: NSViewRepresentable {

    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.usesFindBar = true
            textView.isIncrementalSearchingEnabled = true
            textView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
            textView.textContainerInset = NSSize(width: 4, height: 6)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        textView.string = text
    }
}

#endif

#if os(macOS)

extension RemoteDevice.State {

    var color: Color {
        switch self {
        case .connected: return .green
        case .pairing: return .orange
        case .disconnected: return .gray
        }
    }
}

#endif

extension TimelineItem {

    var statusText: String {
        switch self {
        case .request(let entry):
            return entry.statusText
        }
    }

    var statusColor: Color {
        switch self {
        case .request(let entry):
            return entry.statusColor
        }
    }

    /// The method of a request.
    var kind: String {
        switch self {
        case .request(let entry):
            return entry.method.uppercased()
        }
    }

    /// The URL of a request.
    var title: String {
        switch self {
        case .request(let entry):
            return entry.url
        }
    }

    var isMocked: Bool {
        switch self {
        case .request(let entry):
            return entry.isMocked
        }
    }
}
