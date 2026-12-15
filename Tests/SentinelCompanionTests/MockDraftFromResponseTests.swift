//
//  MockDraftFromResponseTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Mock this response")
struct MockDraftFromResponseTests {

    @Test("The draft answers the same method and path with the same status, headers and body")
    func http() {
        let entry = RemoteNetworkEntry.sample(
            method: "post",
            url: "https://api.example.com/v1/login?retry=1",
            statusCode: 401,
            responseHeaders: [
                "Content-Type": "application/json",
                "Content-Length": "27",
                "Content-Encoding": "gzip",
                "X-Sentinel-Mock": "Login fails"
            ],
            responseBody: Data("{\"error\":\"invalid_grant\"}".utf8)
        )

        let draft = APIMockDraft(response: entry)

        #expect(draft.name == "POST /v1/login")
        #expect(draft.method == APIMock.HTTPMethod.post)
        #expect(draft.matchKind == APIMock.URLPattern.Kind.wildcard)
        #expect(draft.pattern == "/v1/login")
        #expect(draft.urlPattern.matches(entry.url))
        #expect(draft.responseKind == APIMockDraft.ResponseKind.http)
        #expect(draft.statusCode == "401")
        #expect(draft.headers == ["Content-Type": "application/json"])
        #expect(draft.body.contains("\"error\""))
        #expect(draft.canSave)
    }

    @Test("A request that failed without a response becomes a network error mock")
    func failed() {
        let entry = RemoteNetworkEntry.sample(statusCode: nil, errorDescription: "Offline")

        let draft = APIMockDraft(response: entry)

        #expect(draft.responseKind == APIMockDraft.ResponseKind.networkError)
        #expect(draft.canSave)
    }

    @Test("A cut-off body isn't copied, as the mock would answer with half of it")
    func cutOffBody() {
        let entry = RemoteNetworkEntry.sample(
            responseBody: Data(repeating: 65, count: RemoteNetworkEntry.maximumBodySize + 1)
        )

        let draft = APIMockDraft(response: entry)

        #expect(draft.body.isEmpty)
    }

    @Test("A path with escapes is kept as it is, so the mock answers its own request")
    func escapedPath() {
        let entry = RemoteNetworkEntry.sample(url: "https://api.example.com/users/john%20doe")

        let draft = APIMockDraft(response: entry)

        #expect(draft.pattern == "/users/john%20doe")
        #expect(draft.urlPattern.matches(entry.url))
    }

    @Test("A URL without a path is matched by the URL itself, without its query")
    func rootURL() {
        let entry = RemoteNetworkEntry.sample(url: "https://api.example.com?x=1")

        let draft = APIMockDraft(response: entry)

        #expect(draft.name == "GET api.example.com")
        #expect(draft.pattern == "https://api.example.com")
        #expect(draft.urlPattern.matches(entry.url))
    }
}
