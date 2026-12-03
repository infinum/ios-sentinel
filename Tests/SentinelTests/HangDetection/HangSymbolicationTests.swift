//
//  HangSymbolicationTests.swift
//  SentinelTests
//
//  Created by Nikola Simunko on 03.12.2026..
//

import Foundation
import MachO
import Testing
@testable import Sentinel

/// A C symbol with a known name, so a frame pointing into it can be checked
@_cdecl("sentinel_hang_symbolication_target")
@inline(never)
func sentinelHangSymbolicationTarget() {}

@Suite("Hang symbolication")
struct HangSymbolicationTests {

    @Test("A frame in a loaded image is named from its UUID and offset")
    func symbolicatesLoadedImage() throws {
        let frame = try Self.frameOfTarget(advancedBy: 4)

        let symbol = LoadedImageSymbolicator().symbol(binaryUUID: frame.uuid, offset: frame.offset)

        #expect(symbol == "sentinel_hang_symbolication_target + 4")
    }

    @Test("A frame in a binary that isn't loaded isn't named")
    func unknownBinary() {
        let symbol = LoadedImageSymbolicator().symbol(binaryUUID: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", offset: 16)

        #expect(symbol == nil)
    }

    @Test("A frame without a UUID or offset isn't named")
    func missingFields() throws {
        let frame = try Self.frameOfTarget(advancedBy: 0)
        let symbolicator = LoadedImageSymbolicator()

        #expect(symbolicator.symbol(binaryUUID: nil, offset: frame.offset) == nil)
        #expect(symbolicator.symbol(binaryUUID: frame.uuid, offset: nil) == nil)
        #expect(symbolicator.symbol(binaryUUID: "not a uuid", offset: frame.offset) == nil)
    }

    @Test("Swift symbols are demangled, others are kept as they are")
    func demangles() {
        #expect(LoadedImageSymbolicator.demangle("$sSi") == "Swift.Int")
        #expect(LoadedImageSymbolicator.demangle("objc_msgSend") == "objc_msgSend")
    }

    @Test("The text report names frames it can and falls back to the binary and offset")
    func textReport() throws {
        let target = try Self.frameOfTarget(advancedBy: 8)
        let json = """
        {
          "callStacks": [
            {
              "threadAttributed": false,
              "callStackRootFrames": [
                { "binaryName": "Other", "binaryUUID": "11111111-2222-3333-4444-555555555555", "offsetIntoBinaryTextSegment": 1, "sampleCount": 1 }
              ]
            },
            {
              "threadAttributed": true,
              "callStackRootFrames": [
                {
                  "binaryName": "SentinelTests",
                  "binaryUUID": "\(target.uuid)",
                  "offsetIntoBinaryTextSegment": \(target.offset),
                  "sampleCount": 5,
                  "subFrames": [
                    { "binaryName": "Example", "binaryUUID": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", "offsetIntoBinaryTextSegment": 255, "sampleCount": 5 }
                  ]
                }
              ]
            }
          ]
        }
        """
        let report = HangFixtures.report(json: json)

        let threads = try #require(HangReportFormatter.threads(for: report))
        let text = report.textReport

        #expect(threads.map(\.title) == ["Thread 1 (attributed)", "Thread 0"])
        #expect(threads[0].frames.map(\.symbol) == ["sentinel_hang_symbolication_target + 8", "Example + 0xff"])
        #expect(threads[0].frames.map(\.sampleCount) == [5, 5])
        #expect(text.contains("Kind: Hang"))
        #expect(text.contains("Duration: \(try #require(report.formattedDuration))"))
        #expect(text.contains("Build: 42"))
        #expect(text.contains("sentinel_hang_symbolication_target + 8 [5]"))
        #expect(try #require(text.range(of: "Thread 1 (attributed)")).lowerBound < #require(text.range(of: "Thread 0")).lowerBound)
    }

    @Test("A report with unreadable JSON still has a text report")
    func unreadableJSON() {
        let report = HangFixtures.report(json: "nope")

        #expect(HangReportFormatter.threads(for: report) == nil)
        #expect(report.textReport.contains("couldn't be read"))
    }
}

private extension HangSymbolicationTests {

    /// The UUID of the image holding `sentinel_hang_symbolication_target`, and the offset of an address `distance`
    /// bytes into it, as MetricKit would report them
    static func frameOfTarget(advancedBy distance: Int) throws -> (uuid: String, offset: UInt64) {
        let function: @convention(c) () -> Void = sentinelHangSymbolicationTarget
        let address = unsafeBitCast(function, to: UnsafeRawPointer.self).advanced(by: distance)

        var info = Dl_info()
        try #require(dladdr(address, &info) != 0)
        let header = try #require(info.dli_fbase).assumingMemoryBound(to: mach_header.self)
        let uuid = try #require(LoadedImageSymbolicator.uuid(of: header))

        let offset = UInt(bitPattern: address) - UInt(bitPattern: header)
        return (uuid.uuidString, UInt64(offset))
    }
}
