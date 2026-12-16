//
//  AgentRedactorTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import Testing
@testable import SentinelCompanionKit

@Suite("Agent redaction")
struct AgentRedactorTests {

    private let redactor = AgentRedactor(rules: AgentRedactionRules.defaults)

    @Test("Listed headers are masked whatever their case, and others are left alone")
    func headers() {
        let headers = redactor.headers([
            "cookie": "a=1",
            "X-Api-Key": "k",
            "Accept": "application/json"
        ])

        #expect(headers == [
            "cookie": "•••• (redacted, 3 characters)",
            "X-Api-Key": "•••• (redacted, 1 character)",
            "Accept": "application/json"
        ])
    }

    @Test("Authorization keeps its scheme")
    func scheme() {
        #expect(redactor.headers(["Authorization": "Bearer abc.def"]) == ["Authorization": "Bearer •••• (redacted, 7 characters)"])
        #expect(redactor.headers(["Proxy-Authorization": "opaque"]) == ["Proxy-Authorization": "•••• (redacted, 6 characters)"])
    }

    @Test("The mask counts characters, not bytes")
    func maskLength() {
        #expect(AgentRedactor.mask("é👍🏽") == "•••• (redacted, 2 characters)")
        #expect(AgentRedactor.mask("x") == "•••• (redacted, 1 character)")
    }

    @Test("JSON keys are masked at any depth and in any case, and the body stays valid JSON")
    func nestedJSON() throws {
        let body = #"{"user":{"Password":"hunter2","name":"Ana"},"sessions":[{"refresh_token":"r1"}]}"#

        let redacted = redactor.body(body)

        let object = try #require(JSONSerialization.jsonObject(with: Data(redacted.utf8)) as? [String: Any])
        let user = try #require(object["user"] as? [String: Any])
        let sessions = try #require(object["sessions"] as? [[String: Any]])
        #expect(user["Password"] as? String == "•••• (redacted, 7 characters)")
        #expect(user["name"] as? String == "Ana")
        #expect(sessions.first?["refresh_token"] as? String == "•••• (redacted, 2 characters)")
        #expect(redacted.contains("\n"))
    }

    @Test("A secret that isn't a string is masked as one")
    func nonStringSecret() throws {
        let redacted = redactor.body(#"{"token":{"value":42},"apikey":12345}"#)

        let object = try #require(JSONSerialization.jsonObject(with: Data(redacted.utf8)) as? [String: Any])
        #expect(object["token"] as? String == "•••• (redacted, 12 characters)")
        #expect(object["apikey"] as? String == "•••• (redacted, 5 characters)")
    }

    @Test("A body that isn't valid JSON is masked as text")
    func invalidJSON() {
        let body = #"{"password": "hunter2", "name": "Ana""#

        #expect(redactor.body(body) == #"{"password": "•••• (redacted, 7 characters)", "name": "Ana""#)
    }

    @Test("Query items are masked in URLs, and a key has to start a word")
    func query() {
        #expect(
            redactor.url("https://example.com/a?token=abc&page=2&mytoken=x")
                == "https://example.com/a?token=•••• (redacted, 3 characters)&page=2&mytoken=x"
        )
        #expect(redactor.url("https://example.com/token=abc") == "https://example.com/token=abc")
    }

    @Test("Form bodies are masked by key")
    func form() {
        #expect(redactor.body("username=ana&password=hunter2") == "username=ana&password=•••• (redacted, 7 characters)")
    }

    @Test("Metadata is masked by key, and its values as text")
    func metadata() {
        let metadata = redactor.metadata([
            "Token": "abc",
            "request": "GET /a?api_key=k1",
            "screen": "Home"
        ])

        #expect(metadata == [
            "Token": "•••• (redacted, 3 characters)",
            "request": "GET /a?api_key=•••• (redacted, 2 characters)",
            "screen": "Home"
        ])
    }

    @Test("Log text is masked only in key=value and \"key\": \"value\" pairs")
    func logText() {
        let text = #"Signed in with password=hunter2, got {"access_token": "abc"}; the token was fresh"#

        #expect(
            redactor.text(text)
                == #"Signed in with password=•••• (redacted, 7 characters), got {"access_token": "•••• (redacted, 3 characters)"}; the token was fresh"#
        )
    }

    @Test("Empty rules mask nothing")
    func emptyRules() {
        let redactor = AgentRedactor(rules: AgentRedactionRules(headerNames: [], keys: []))

        #expect(redactor.headers(["Authorization": "Bearer a"]) == ["Authorization": "Bearer a"])
        #expect(redactor.text("token=abc") == "token=abc")
        #expect(redactor.body(#"{"token":"abc"}"#).contains("abc"))
    }

    @Test("A masked value is recognised")
    func containsMask() {
        #expect(AgentRedactor.containsMask("Bearer •••• (redacted, 12 characters)"))
        #expect(!AgentRedactor.containsMask("Bearer abc"))
    }
}
