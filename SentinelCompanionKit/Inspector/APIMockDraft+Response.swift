//
//  APIMockDraft+Response.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel

extension APIMockDraft {

    /// Headers that describe the body as the server sent it, which the mock doesn't repeat, and the marker of
    /// a mocked answer.
    private static let headersLeftOut: Set<String> = [
        "content-length",
        "content-encoding",
        "transfer-encoding",
        APIMockingURLProtocol.mockHeaderName.lowercased()
    ]

    /// A new local mock that answers like the request was answered: the same method and path, with the
    /// status, headers and body it got, or a network error when it got no response.
    init(response entry: RemoteNetworkEntry) {
        self.init()
        let path = URLComponents(string: entry.url).map(\.path).flatMap { $0.isEmpty ? nil : $0 } ?? "/"
        name = "\(entry.method.uppercased()) \(path)"
        method = APIMock.HTTPMethod(rawValue: entry.method.uppercased())
        matchKind = APIMock.URLPattern.Kind.wildcard
        // A path pattern lets any host and query through, so the mock also answers on other environments.
        pattern = path
        guard let code = entry.statusCode else {
            responseKind = ResponseKind.networkError
            return
        }
        statusCode = String(code)
        headers = entry.responseHeaders.filter { !Self.headersLeftOut.contains($0.key.lowercased()) }
        if let responseBody = entry.responseBody, !responseBody.isTruncated, let text = responseBody.readableText {
            body = JSONFormatter.prettyPrinted(text) ?? text
        }
    }
}
