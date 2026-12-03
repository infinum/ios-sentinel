//
//  HangReportStore.swift
//  Sentinel
//
//  Created by Nikola Simunko on 03.12.2026..
//

import Foundation

/// Keeps hang reports in a JSON file, because MetricKit hands each diagnostic over only once
final class HangReportStore: @unchecked Sendable {

    static let shared = HangReportStore(
        fileURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sentinel", isDirectory: true)
            .appendingPathComponent("hang_reports.json")
    )

    private let lock = NSLock()
    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Newest first
    var reports: [HangDetectionTool.Report] {
        lock.withLock { readReports() }
            .sorted { $0.date > $1.date }
    }

    /// Saves the reports that aren't saved yet and returns them
    ///
    /// `pastDiagnosticPayloads` repeats payloads `didReceive` already delivered, so a report is new only when
    /// no saved report has the same kind, date, duration and call stacks.
    @discardableResult
    func save(_ newReports: [HangDetectionTool.Report]) -> [HangDetectionTool.Report] {
        guard !newReports.isEmpty else { return [] }

        return lock.withLock {
            var reports = readReports()
            var unseen = [HangDetectionTool.Report]()
            for report in newReports where !(reports + unseen).contains(where: { $0.isSameDiagnostic(as: report) }) {
                unseen.append(report)
            }
            guard !unseen.isEmpty else { return [] }

            reports.append(contentsOf: unseen)
            do {
                try FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try JSONEncoder().encode(reports).write(to: fileURL, options: .atomic)
            } catch {
                return []
            }
            return unseen
        }
    }

    func deleteAll() {
        lock.withLock {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}

private extension HangReportStore {

    func readReports() -> [HangDetectionTool.Report] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([HangDetectionTool.Report].self, from: data)) ?? []
    }
}

extension HangDetectionTool.Report {

    func isSameDiagnostic(as other: HangDetectionTool.Report) -> Bool {
        kind == other.kind
            && date == other.date
            && duration == other.duration
            && callStackTreeJSON == other.callStackTreeJSON
    }
}
