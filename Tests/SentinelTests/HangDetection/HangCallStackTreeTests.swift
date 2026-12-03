//
//  HangCallStackTreeTests.swift
//  SentinelTests
//
//  Created by Nikola Simunko on 03.12.2026..
//

import Foundation
import Testing
@testable import Sentinel

@Suite("Hang call stack tree")
struct HangCallStackTreeTests {

    @Test("MetricKit's call stack JSON is parsed")
    func parsesJSON() throws {
        let tree = try HangCallStackTree(json: Data(HangFixtures.callStackTreeJSON.utf8))

        #expect(tree.callStacks.count == 2)
        #expect(tree.callStacks[0].isAttributed == false)
        #expect(tree.callStacks[1].isAttributed)

        let root = try #require(tree.callStacks[1].callStackRootFrames.first)
        #expect(root.binaryName == "libsystem_kernel.dylib")
        #expect(root.binaryUUID == "8E9B2B0A-1B4C-3C8B-9B1D-6C7A5E7F4A10")
        #expect(root.offsetIntoBinaryTextSegment == 4_096)
        #expect(root.sampleCount == 10)
        #expect(root.subFrames?.count == 2)
    }

    @Test("The heaviest path follows the frame with the most samples at every level")
    func heaviestPath() throws {
        let tree = try HangCallStackTree(json: Data(HangFixtures.callStackTreeJSON.utf8))

        let path = tree.callStacks[1].heaviestPath

        #expect(path.map(\.binaryName) == ["libsystem_kernel.dylib", "Example", "UIKitCore"])
        #expect(path.map(\.sampleCount) == [10, 7, 7])
    }

    @Test("Of equally heavy frames, the first one wins")
    func heaviestPathTie() {
        let callStack = HangCallStackTree.CallStack(
            threadAttributed: true,
            callStackRootFrames: [
                .fixture(name: "First", samples: 3),
                .fixture(name: "Second", samples: 3)
            ]
        )

        #expect(callStack.heaviestPath.map(\.binaryName) == ["First"])
    }

    @Test("A call stack without frames has an empty heaviest path")
    func emptyHeaviestPath() {
        let callStack = HangCallStackTree.CallStack(threadAttributed: nil, callStackRootFrames: [])

        #expect(callStack.heaviestPath.isEmpty)
        #expect(!callStack.isAttributed)
    }

    @Test("The attributed thread comes first and keeps its index")
    func attributedThreadFirst() throws {
        let tree = try HangCallStackTree(json: Data(HangFixtures.callStackTreeJSON.utf8))

        #expect(tree.threadsAttributedFirst.map(\.index) == [1, 0])
    }

    @Test("Invalid JSON throws")
    func invalidJSON() {
        #expect(throws: (any Error).self) {
            try HangCallStackTree(json: Data("not json".utf8))
        }
    }
}

extension HangCallStackTree.Frame {

    static func fixture(
        name: String,
        uuid: String? = nil,
        offset: UInt64? = 16,
        samples: Int? = 1,
        subFrames: [HangCallStackTree.Frame]? = nil
    ) -> Self {
        HangCallStackTree.Frame(
            binaryUUID: uuid,
            binaryName: name,
            offsetIntoBinaryTextSegment: offset,
            sampleCount: samples,
            subFrames: subFrames
        )
    }
}

enum HangFixtures {

    /// Shaped like `MXCallStackTree.jsonRepresentation()` for a hang: thread 1 is attributed, and its root frame
    /// branches into a heavier and a lighter caller
    static let callStackTreeJSON = """
    {
      "callStackPerThread": false,
      "callStacks": [
        {
          "threadAttributed": false,
          "callStackRootFrames": [
            {
              "binaryUUID": "8E9B2B0A-1B4C-3C8B-9B1D-6C7A5E7F4A10",
              "offsetIntoBinaryTextSegment": 2048,
              "sampleCount": 10,
              "binaryName": "libsystem_kernel.dylib",
              "address": 7000000000
            }
          ]
        },
        {
          "threadAttributed": true,
          "callStackRootFrames": [
            {
              "binaryUUID": "8E9B2B0A-1B4C-3C8B-9B1D-6C7A5E7F4A10",
              "offsetIntoBinaryTextSegment": 4096,
              "sampleCount": 10,
              "binaryName": "libsystem_kernel.dylib",
              "address": 7000002048,
              "subFrames": [
                {
                  "binaryUUID": "11111111-2222-3333-4444-555555555555",
                  "offsetIntoBinaryTextSegment": 100,
                  "sampleCount": 3,
                  "binaryName": "Foundation",
                  "address": 7100000100
                },
                {
                  "binaryUUID": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
                  "offsetIntoBinaryTextSegment": 512,
                  "sampleCount": 7,
                  "binaryName": "Example",
                  "address": 4300000512,
                  "subFrames": [
                    {
                      "binaryUUID": "99999999-8888-7777-6666-555555555555",
                      "offsetIntoBinaryTextSegment": 255,
                      "sampleCount": 7,
                      "binaryName": "UIKitCore",
                      "address": 7200000255
                    }
                  ]
                }
              ]
            }
          ]
        }
      ]
    }
    """

    static func report(
        kind: HangDetectionTool.Report.Kind = .hang,
        date: Date = Date(timeIntervalSince1970: 1_000),
        duration: TimeInterval? = 2.5,
        json: String = callStackTreeJSON
    ) -> HangDetectionTool.Report {
        HangDetectionTool.Report(
            kind: kind,
            date: date,
            duration: duration,
            buildVersion: "42",
            osVersion: "iPhone OS 27.0 (24A100)",
            deviceType: "iPhone17,1",
            terminationReason: kind == .watchdogTermination ? "Namespace FRONTBOARD, Code 0x8badf00d" : nil,
            callStackTreeJSON: Data(json.utf8)
        )
    }
}
