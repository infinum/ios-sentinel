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
        APIMockHeader.mockName.lowercased()
    ]

    /// A new local mock that answers like the request was answered: the same method and path, with the
    /// status, headers and body it got, or a network error when it got no response.
    init(response entry: RemoteNetworkEntry) {
        self.init()
        let components = URLComponents(string: entry.url)
        // The escapes stay, as the matcher compares against the URL as it was sent.
        let path = components?.percentEncodedPath ?? ""
        if path.isEmpty {
            // Without a path there's nothing to match on but the URL itself.
            var bare = components
            bare?.query = nil
            bare?.fragment = nil
            name = "\(entry.method.uppercased()) \(components?.host ?? entry.url)"
            pattern = bare?.string ?? entry.url
        } else {
            name = "\(entry.method.uppercased()) \(path)"
            // A path pattern lets any host and query through, so the mock also answers on other environments.
            pattern = path
        }
        method = APIMock.HTTPMethod(rawValue: entry.method.uppercased())
        matchKind = APIMock.URLPattern.Kind.wildcard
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
