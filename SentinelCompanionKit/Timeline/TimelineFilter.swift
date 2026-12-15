//
//  TimelineFilter.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel

/// What the session view's search field and quick filters let through. The filters combine.
struct TimelineFilter: Equatable {

    var searchText = ""
    /// Statuses from 400 up and requests that failed.
    var showsErrorsOnly = false
    /// Requests an API mock answered.
    var showsMockedOnly = false
    /// Only requests to this host, or every host when `nil`.
    var host: String?

    var isActive: Bool {
        !query.isEmpty || showsErrorsOnly || showsMockedOnly || host != nil
    }

    func matches(_ item: TimelineItem) -> Bool {
        switch item {
        case .request(let entry):
            return matches(entry)
        }
    }

    /// The hosts in the items, each once, sorted.
    static func hosts(in items: [TimelineItem]) -> [String] {
        let hosts = items.compactMap { $0.request.flatMap(Self.host(of:)) }
        return Set(hosts).sorted()
    }
}

// MARK: - Requests

private extension TimelineFilter {

    var query: String {
        searchText.trimmingCharacters(in: .whitespaces).lowercased()
    }

    func matches(_ entry: RemoteNetworkEntry) -> Bool {
        if showsErrorsOnly && !Self.isError(entry) {
            return false
        }
        if showsMockedOnly && !entry.isMocked {
            return false
        }
        if let host, Self.host(of: entry) != host.lowercased() {
            return false
        }
        guard !query.isEmpty else { return true }
        let fields = [entry.url, entry.method, entry.statusCode.map(String.init) ?? ""]
        return fields.contains { $0.lowercased().contains(query) }
    }

    static func isError(_ entry: RemoteNetworkEntry) -> Bool {
        entry.errorDescription != nil || (entry.statusCode ?? 0) >= 400
    }

    static func host(of entry: RemoteNetworkEntry) -> String? {
        URLComponents(string: entry.url)?.host?.lowercased()
    }
}
