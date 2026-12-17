//
//  BodyTextTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Body text")
struct BodyTextTests {

    @Test("JSON is pretty-printed for display, but the raw text stays as sent")
    func json() {
        let json = #"{"name":"Sentinel","tags":[1,2]}"#
        let body = RemoteNetworkEntry.Body(data: Data(json.utf8))

        #expect(body.readableText == json)
        #expect(body.displayText == """
        {
          "name": "Sentinel",
          "tags": [
            1,
            2
          ]
        }
        """)
        #expect(body.rawText == json)
    }

    @Test("Text that isn't JSON is shown as it is")
    func plainText() {
        let body = RemoteNetworkEntry.Body(data: Data("Hello".utf8))

        #expect(body.displayText == "Hello")
        #expect(body.rawText == "Hello")
    }

    @Test("A cut-off body ends with a note in both the display and the raw text")
    func truncated() {
        let text = #"{"name":"Sent"#
        let body = truncatedBody(Data(text.utf8), size: 100)
        let note = cutOffNote(shown: text.utf8.count, total: 100)

        #expect(body.readableText == text)
        #expect(body.displayText == text + note)
        #expect(body.rawText == text + note)
    }

    @Test("A body cut off in the middle of a multi-byte character drops the partial character")
    func truncatedInsideCharacter() {
        // "é" is 0xC3 0xA9; the cut leaves only its first byte.
        let data = Data("café".utf8).dropLast()
        let body = truncatedBody(Data(data), size: 5)

        #expect(body.readableText == "caf")
        #expect(body.displayText == "caf" + cutOffNote(shown: 4, total: 5))
    }

    @Test("A whole body that ends with a partial character isn't text")
    func wholeBodyWithPartialCharacter() {
        let body = RemoteNetworkEntry.Body(data: Data("café".utf8).dropLast())

        #expect(body.readableText == nil)
    }

    @Test("Data that isn't UTF-8 is described as binary data")
    func binary() {
        let data = Data([0xFF, 0xFE, 0x00, 0x80])
        let body = RemoteNetworkEntry.Body(data: data)
        let description = "\(ByteCountFormatter.string(fromByteCount: 4, countStyle: .file)) of binary data"

        #expect(body.readableText == nil)
        #expect(body.displayText == description)
        #expect(body.rawText == description)
    }

    // MARK: - Helpers

    private func truncatedBody(_ data: Data, size: Int) -> RemoteNetworkEntry.Body {
        var body = RemoteNetworkEntry.Body(data: data)
        body.size = size
        return body
    }

    private func cutOffNote(shown: Int, total: Int) -> String {
        let shown = ByteCountFormatter.string(fromByteCount: Int64(shown), countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
        return "\n\n— Showing the first \(shown) of \(total). —"
    }
}
