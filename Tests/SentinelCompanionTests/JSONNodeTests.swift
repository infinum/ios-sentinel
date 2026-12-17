//
//  JSONNodeTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("JSON tree")
struct JSONNodeTests {

    @Test("Objects list their keys sorted, and every value keeps its type")
    func object() throws {
        let body = RemoteNetworkEntry.Body(data: Data(#"{"b":[1,true,null],"a":"x"}"#.utf8))

        let root = try #require(JSONNode.parse(body))
        let children = try #require(root.children)

        #expect(children.map(\.key) == ["a", "b"])
        #expect(children[0].value == JSONNode.Value.string("x"))
        let array = try #require(children[1].children)
        #expect(array.map(\.value) == [JSONNode.Value.number("1"), JSONNode.Value.bool(true), JSONNode.Value.null])
        #expect(array.map(\.key) == ["0", "1", "2"])
    }

    @Test("Each node has an id unique in the tree, made of its path")
    func ids() throws {
        let body = RemoteNetworkEntry.Body(data: Data(#"{"a":{"a":1}}"#.utf8))

        let root = try #require(JSONNode.parse(body))
        let child = try #require(root.children?.first)
        let grandchild = try #require(child.children?.first)

        #expect(Set([root.id, child.id, grandchild.id]).count == 3)
    }

    @Test("Summaries say what a value is")
    func summaries() throws {
        let body = RemoteNetworkEntry.Body(data: Data(#"{"list":[1,2],"name":"Ana","empty":{}}"#.utf8))

        let children = try #require(JSONNode.parse(body)?.children)

        #expect(children.map(\.summary) == ["{0}", "[2]", "\"Ana\""])
    }

    @Test("Text that isn't JSON, and a body that was cut off, have no tree")
    func notJSON() {
        let text = RemoteNetworkEntry.Body(data: Data("Hello".utf8))
        let cutOff = RemoteNetworkEntry.Body(data: Data(repeating: 32, count: RemoteNetworkEntry.maximumBodySize + 1))

        #expect(JSONNode.parse(text) == nil)
        #expect(JSONNode.parse(cutOff) == nil)
    }

    @Test("Keys that contain dots don't make two nodes share an id")
    func dottedKeys() throws {
        let body = RemoteNetworkEntry.Body(data: Data(#"{"a.b":1,"a":{"b":2}}"#.utf8))

        let root = try #require(JSONNode.parse(body))

        var ids: [String] = []
        var pending = [root]
        while let node = pending.popLast() {
            ids.append(node.id)
            pending.append(contentsOf: node.children ?? [])
        }
        #expect(ids.count == 4)
        #expect(Set(ids).count == ids.count)
    }
}
