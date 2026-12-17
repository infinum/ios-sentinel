//
//  RemoteLogMessageTests.swift
//  SentinelTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import Testing
@testable import Sentinel

@Suite("Log message")
struct RemoteLogMessageTests {

    @Test("A short text is kept whole")
    func shortText() {
        let message = message(text: "Signed in")

        #expect(message.text == "Signed in")
        #expect(!message.isTruncated)
    }

    @Test("A long text is cut off at a character boundary within the limit")
    func longText() {
        let filler = String(repeating: "a", count: RemoteLogMessage.maximumTextLength - 1)

        // "é" takes two bytes, so it would end one byte past the limit.
        let message = message(text: filler + "\u{E9}" + "tail")

        #expect(message.text == filler)
        #expect(message.isTruncated)
    }

    @Test("A character made of several scalars isn't split")
    func characterOfSeveralScalars() {
        let filler = String(repeating: "a", count: RemoteLogMessage.maximumTextLength - 4)

        // 👍🏽 is two scalars of four bytes each; the first alone would fit exactly.
        let message = message(text: filler + "👍🏽")

        #expect(message.text == filler)
        #expect(message.isTruncated)
    }

    @Test("The file is kept as its name, without its folders")
    func fileName() {
        let message = RemoteLogMessage(
            createdAt: Date(timeIntervalSinceReferenceDate: 100),
            level: RemoteLogMessage.Level.info,
            label: "auth",
            text: "Signed in",
            file: "/Users/someone/App/Sources/LoginViewModel.swift",
            function: "signIn()",
            line: 42
        )

        #expect(message.file == "LoginViewModel.swift")
    }

    @Test("Levels go from trace to critical")
    func levelOrder() {
        #expect(RemoteLogMessage.Level.allCases.sorted() == RemoteLogMessage.Level.allCases)
        #expect(RemoteLogMessage.Level.trace < RemoteLogMessage.Level.debug)
        #expect(RemoteLogMessage.Level.error < RemoteLogMessage.Level.critical)
    }

    @Test("A message comes through encoding and decoding unchanged")
    func coding() throws {
        let original = message(
            text: "Token expires soon",
            metadata: ["user": "42"]
        )

        let data = try JSONEncoder().encode(original)

        #expect(try JSONDecoder().decode(RemoteLogMessage.self, from: data) == original)
    }

    private func message(text: String, metadata: [String: String] = [:]) -> RemoteLogMessage {
        RemoteLogMessage(
            createdAt: Date(timeIntervalSinceReferenceDate: 100),
            level: RemoteLogMessage.Level.info,
            label: "auth",
            text: text,
            metadata: metadata,
            file: "Session.swift",
            function: "signIn()",
            line: 42
        )
    }
}
