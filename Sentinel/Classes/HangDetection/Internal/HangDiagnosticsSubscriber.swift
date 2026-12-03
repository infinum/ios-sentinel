//
//  HangDiagnosticsSubscriber.swift
//  Sentinel
//
//  Created by Nikola Simunko on 03.12.2026..
//

import Foundation
import MetricKit
import os

private let logger = Logger(subsystem: "com.infinum.sentinel", category: "HangDetection")

/// Receives MetricKit's diagnostic payloads and saves the hangs and watchdog terminations in them
final class HangDiagnosticsSubscriber: NSObject, @unchecked Sendable {

    static let shared = HangDiagnosticsSubscriber(store: .shared)

    private let store: HangReportStore
    private let lock = NSLock()
    private var isSubscribed = false
    private var reportReceiveHandler: (@Sendable (HangDetectionTool.Report) -> Void)?

    init(store: HangReportStore) {
        self.store = store
        super.init()
    }

    /// Subscribes to MetricKit once and saves the payloads it delivered while nothing was subscribed;
    /// a later call only replaces the handler
    func startCollecting(reportReceiveHandler: (@Sendable (HangDetectionTool.Report) -> Void)?) {
        let shouldSubscribe = lock.withLock {
            self.reportReceiveHandler = reportReceiveHandler
            defer { isSubscribed = true }
            return !isSubscribed
        }
        guard shouldSubscribe else { return }

        MXMetricManager.shared.add(self)
        // Payloads from before this launch, or delivered before anything subscribed
        let pastPayloads = MXMetricManager.shared.pastDiagnosticPayloads
        logger.info("Subscribed to MetricKit, \(pastPayloads.count) past diagnostic payloads")
        save(pastPayloads.flatMap(HangDetectionTool.Report.reports(from:)))
    }

    func save(_ reports: [HangDetectionTool.Report]) {
        let newReports = store.save(reports)
        logger.info("Found \(reports.count) hang reports, \(newReports.count) of them new and saved")
        guard let handler = lock.withLock({ reportReceiveHandler }) else { return }
        newReports.forEach(handler)
    }
}

// MARK: - MXMetricManagerSubscriber

extension HangDiagnosticsSubscriber: MXMetricManagerSubscriber {

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let hangCount = payloads.reduce(0) { $0 + ($1.hangDiagnostics?.count ?? 0) }
        let crashCount = payloads.reduce(0) { $0 + ($1.crashDiagnostics?.count ?? 0) }
        logger.info("Received \(payloads.count) diagnostic payloads with \(hangCount) hangs and \(crashCount) crashes")
        save(payloads.flatMap(HangDetectionTool.Report.reports(from:)))
    }
}

// MARK: - Reports from MetricKit

private extension HangDetectionTool.Report {

    static func reports(from payload: MXDiagnosticPayload) -> [Self] {
        let hangs = (payload.hangDiagnostics ?? []).map { diagnostic in
            Self(
                kind: .hang,
                date: payload.timeStampEnd,
                duration: diagnostic.hangDuration.converted(to: .seconds).value,
                metaData: diagnostic.metaData,
                terminationReason: nil,
                callStackTree: diagnostic.callStackTree
            )
        }
        let watchdogTerminations = (payload.crashDiagnostics ?? [])
            .filter { $0.terminationReason?.localizedCaseInsensitiveContains("8badf00d") == true }
            .map { diagnostic in
                Self(
                    kind: .watchdogTermination,
                    date: payload.timeStampEnd,
                    duration: nil,
                    metaData: diagnostic.metaData,
                    terminationReason: diagnostic.terminationReason,
                    callStackTree: diagnostic.callStackTree
                )
            }
        return hangs + watchdogTerminations
    }

    init(
        kind: Kind,
        date: Date,
        duration: TimeInterval?,
        metaData: MXMetaData,
        terminationReason: String?,
        callStackTree: MXCallStackTree
    ) {
        self.init(
            kind: kind,
            date: date,
            duration: duration,
            buildVersion: metaData.applicationBuildVersion,
            osVersion: metaData.osVersion,
            deviceType: metaData.deviceType,
            terminationReason: terminationReason,
            callStackTreeJSON: callStackTree.jsonRepresentation()
        )
    }
}
