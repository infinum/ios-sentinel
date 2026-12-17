//
//  CurlCommandTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Copy as cURL")
struct CurlCommandTests {

    @Test("A GET without a body has no method flag, and its headers are sorted")
    func get() {
        let entry = RemoteNetworkEntry.sample(
            url: "https://api.example.com/v1/users?page=2",
            requestHeaders: ["X-Trace": "1", "Accept": "application/json"]
        )

        #expect(
            CurlCommand.make(for: entry) == """
            curl 'https://api.example.com/v1/users?page=2' \\
              -H 'Accept: application/json' \\
              -H 'X-Trace: 1'
            """
        )
    }

    @Test("A body is sent as it is, and single quotes are escaped for the shell")
    func post() {
        let entry = RemoteNetworkEntry.sample(
            method: "post",
            url: "https://api.example.com/notes",
            requestBody: Data("{\"text\":\"it's\"}".utf8)
        )

        #expect(
            CurlCommand.make(for: entry) == """
            curl -X POST 'https://api.example.com/notes' \\
              --data-raw '{"text":"it'\\''s"}'
            """
        )
    }

    @Test("A body that isn't text, or was cut off, is left out")
    func unusableBody() {
        let binary = RemoteNetworkEntry.sample(method: "PUT", requestBody: Data([0xFF, 0xFE]))
        let cutOff = RemoteNetworkEntry.sample(
            method: "PUT",
            requestBody: Data(repeating: 65, count: RemoteNetworkEntry.maximumBodySize + 1)
        )

        #expect(!CurlCommand.make(for: binary).contains("--data-raw"))
        #expect(!CurlCommand.make(for: cutOff).contains("--data-raw"))
    }
}
