//
//  CurlCommand.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel

/// A request as a `curl` command, for repeating it from a terminal.
enum CurlCommand {

    static func make(for entry: RemoteNetworkEntry) -> String {
        let method = entry.method.uppercased()
        let body = entry.requestBody.flatMap(text(of:))
        var command = ["curl"]
        if method != "GET" || body != nil {
            command.append("-X \(method)")
        }
        command.append(quoted(entry.url))
        var parts = [command.joined(separator: " ")]
        let headers = entry.requestHeaders.sorted { $0.key.lowercased() < $1.key.lowercased() }
        for (name, value) in headers {
            parts.append("-H \(quoted("\(name): \(value)"))")
        }
        if let body {
            parts.append("--data-raw \(quoted(body))")
        }
        return parts.joined(separator: " \\\n  ")
    }
}

// MARK: - Helpers

private extension CurlCommand {

    /// The body as text, or `nil` when it isn't UTF-8 or was cut off, as sending part of it would mislead.
    static func text(of body: RemoteNetworkEntry.Body) -> String? {
        guard !body.isTruncated, !body.data.isEmpty else { return nil }
        return String(data: body.data, encoding: .utf8)
    }

    /// Single-quoted for a POSIX shell, where nothing inside single quotes is special except the quote itself.
    static func quoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
