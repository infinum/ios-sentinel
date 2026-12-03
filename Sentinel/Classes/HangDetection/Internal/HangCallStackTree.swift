//
//  HangCallStackTree.swift
//  Sentinel
//
//  Created by Nikola Simunko on 03.12.2026..
//

import Foundation

/// The JSON `MXCallStackTree.jsonRepresentation()` produces
///
/// A hang's tree is built from samples taken while the main thread was blocked. Each root frame is an innermost frame
/// and its `subFrames` are its callers, and `sampleCount` says how many samples went through a frame, so the path with
/// the most samples is where the time went.
struct HangCallStackTree: Decodable, Equatable {

    let callStacks: [CallStack]

    init(callStacks: [CallStack]) {
        self.callStacks = callStacks
    }

    init(json: Data) throws {
        self = try JSONDecoder().decode(HangCallStackTree.self, from: json)
    }

    /// The call stacks with the attributed thread (the one that hung or crashed) first, the rest in their original order;
    /// each keeps its index in `callStacks` so it can still be named "Thread n"
    var threadsAttributedFirst: [(index: Int, callStack: CallStack)] {
        let indexed = callStacks.enumerated().map { (index: $0.offset, callStack: $0.element) }
        return indexed.filter { $0.callStack.isAttributed } + indexed.filter { !$0.callStack.isAttributed }
    }
}

// MARK: - Call stack

extension HangCallStackTree {

    struct CallStack: Decodable, Equatable {

        let threadAttributed: Bool?
        let callStackRootFrames: [Frame]

        var isAttributed: Bool {
            threadAttributed == true
        }

        /// Follows the frame with the most samples at every level, starting at the root frames;
        /// the first of equally heavy frames wins
        var heaviestPath: [Frame] {
            var path = [Frame]()
            var level = callStackRootFrames
            while let frame = level.heaviest {
                path.append(frame)
                level = frame.subFrames ?? []
            }
            return path
        }
    }
}

// MARK: - Frame

extension HangCallStackTree {

    struct Frame: Decodable, Equatable {

        let binaryUUID: String?
        let binaryName: String?
        let offsetIntoBinaryTextSegment: UInt64?
        let sampleCount: Int?
        let subFrames: [Frame]?
    }
}

private extension [HangCallStackTree.Frame] {

    var heaviest: HangCallStackTree.Frame? {
        reduce(nil) { heaviest, frame in
            guard let heaviest else { return frame }
            return (frame.sampleCount ?? 0) > (heaviest.sampleCount ?? 0) ? frame : heaviest
        }
    }
}
