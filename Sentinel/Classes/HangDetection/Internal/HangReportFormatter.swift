//
//  HangReportFormatter.swift
//  Sentinel
//
//  Created by Nikola Simunko on 03.12.2026..
//

import Foundation

/// A thread's heaviest path, ready to show
struct HangThread: Equatable {

    struct Frame: Equatable {
        let binaryName: String
        /// The function and the offset into it, or the offset into the binary when the frame couldn't be symbolicated
        let symbol: String
        let sampleCount: Int?
    }

    /// "Thread 0", with "(attributed)" for the thread that hung
    let title: String
    let frames: [Frame]
}

enum HangReportFormatter {

    /// Every thread's heaviest path, the attributed thread first; `nil` when the call stack JSON can't be read
    static func threads(
        for report: HangDetectionTool.Report,
        symbolicator: LoadedImageSymbolicator = LoadedImageSymbolicator()
    ) -> [HangThread]? {
        guard let tree = try? HangCallStackTree(json: report.callStackTreeJSON) else { return nil }

        return tree.threadsAttributedFirst.map { index, callStack in
            HangThread(
                title: "Thread \(index)" + (callStack.isAttributed ? " (attributed)" : ""),
                frames: callStack.heaviestPath.map { frame in
                    HangThread.Frame(
                        binaryName: frame.binaryName ?? "???",
                        symbol: symbolicator.symbol(binaryUUID: frame.binaryUUID, offset: frame.offsetIntoBinaryTextSegment)
                            ?? unsymbolicatedSymbol(for: frame),
                        sampleCount: frame.sampleCount
                    )
                }
            )
        }
    }

    @StringBuilder
    static func text(
        for report: HangDetectionTool.Report,
        symbolicator: LoadedImageSymbolicator = LoadedImageSymbolicator()
    ) -> String {
        "Kind: \(report.kindTitle)"
        String.newLine
        "Date: \(report.formattedDateWithTimeZone)"
        String.newLine
        if let duration = report.formattedDuration {
            "Duration: \(duration)"
            String.newLine
        }
        "Build: \(report.buildVersion)"
        String.newLine
        "OS: \(report.osVersion)"
        String.newLine
        "Device: \(report.deviceType)"
        String.newLine
        if let terminationReason = report.terminationReason {
            "Termination reason: \(terminationReason)"
            String.newLine
        }
        String.newLine

        if let threads = threads(for: report, symbolicator: symbolicator) {
            "Heaviest path per thread (innermost frame first, sample count in brackets):"
            String.newLine
            String.newLine
            threads.map(text(for:)).joined(separator: .newLine)
        } else {
            "The call stack JSON couldn't be read."
            String.newLine
        }
    }
}

private extension HangReportFormatter {

    static func unsymbolicatedSymbol(for frame: HangCallStackTree.Frame) -> String {
        guard let offset = frame.offsetIntoBinaryTextSegment else { return "???" }
        return "\(frame.binaryName ?? "???") + 0x\(String(offset, radix: 16))"
    }

    @StringBuilder
    static func text(for thread: HangThread) -> String {
        thread.title
        String.newLine
        thread.frames.enumerated().map { index, frame in
            let samples = frame.sampleCount.map { " [\($0)]" } ?? ""
            return "\(index)".padding(toLength: 4, withPad: " ", startingAt: 0)
                + frame.binaryName.padding(toLength: max(frame.binaryName.count, 30), withPad: " ", startingAt: 0)
                + " \(frame.symbol)\(samples)"
        }.joined(separator: .newLine)
        String.newLine
    }
}

// MARK: - Display values

extension HangDetectionTool.Report {

    var kindTitle: String {
        switch kind {
        case .hang: "Hang"
        case .watchdogTermination: "Watchdog termination"
        }
    }

    /// e.g. "2.35 s"
    var formattedDuration: String? {
        duration.map { $0.formatted(.number.precision(.fractionLength(0...2))) + " s" }
    }

    var formattedDate: String {
        date.formatted(date: .abbreviated, time: .standard)
    }

    var formattedDateWithTimeZone: String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .standard).timeZone())
    }
}
