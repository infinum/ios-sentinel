//
//  HangDetectionTool.swift
//  Sentinel
//
//  Created by Nikola Simunko on 03.12.2026..
//

import SwiftUI

/// Tool which keeps the hang reports MetricKit delivers, with the main thread's sampled call stack
///
/// MetricKit samples the main thread while it is blocked and reports the hang (`MXHangDiagnostic`) shortly after it ends,
/// or on a later launch. The tool also keeps watchdog terminations (`0x8badf00d` crash diagnostics), hangs that never ended
/// because the system killed the app. MetricKit doesn't deliver diagnostics in the simulator.
public struct HangDetectionTool: Tool {

    // MARK: - Public properties

    public let name: String

    // MARK: - Lifecycle

    /// Starts collecting hang reports, so create the tool early, e.g. on app start-up
    ///
    /// - Parameters:
    ///     - name: Name of the tool
    ///     - reportReceiveHandler: Called with each new report after it has been saved for the tool, so the app can forward it
    ///       elsewhere. MetricKit delivers reports on a background queue, and the handler is called on that queue.
    public init(
        name: String = "Hang Detection Tool",
        reportReceiveHandler: (@Sendable (Report) -> Void)? = nil
    ) {
        self.name = name
        HangDiagnosticsSubscriber.shared.startCollecting(reportReceiveHandler: reportReceiveHandler)
    }
}

// MARK: - UI

public extension HangDetectionTool {

    #if os(macOS)
    func createContent(selection: Binding<String?>) -> any View {
        HangDetectionToolView()
    }
    #else
    var content: any View {
        HangDetectionToolView()
    }
    #endif
}

// MARK: - Report

public extension HangDetectionTool {

    /// A hang or watchdog termination MetricKit reported
    struct Report: Codable, Identifiable, Sendable {

        public enum Kind: String, Codable, Sendable {
            case hang
            /// The system killed the app for not responding (`0x8badf00d`), the end of a hang that never finished
            case watchdogTermination
        }

        public let id: UUID
        public let kind: Kind
        /// End of the period MetricKit reported on (`MXDiagnosticPayload.timeStampEnd`); the hang happened at or before it
        public let date: Date
        /// How long the main thread was blocked, `nil` for a watchdog termination
        public let duration: TimeInterval?
        public let buildVersion: String
        public let osVersion: String
        public let deviceType: String
        public let terminationReason: String?
        /// `MXCallStackTree.jsonRepresentation()`, with unsymbolicated frames
        public let callStackTreeJSON: Data

        init(
            id: UUID = UUID(),
            kind: Kind,
            date: Date,
            duration: TimeInterval?,
            buildVersion: String,
            osVersion: String,
            deviceType: String,
            terminationReason: String?,
            callStackTreeJSON: Data
        ) {
            self.id = id
            self.kind = kind
            self.date = date
            self.duration = duration
            self.buildVersion = buildVersion
            self.osVersion = osVersion
            self.deviceType = deviceType
            self.terminationReason = terminationReason
            self.callStackTreeJSON = callStackTreeJSON
        }

        /// The report as plain text, with each thread's heaviest path symbolicated where this process can do it
        public var textReport: String {
            HangReportFormatter.text(for: self)
        }
    }
}
