//
//  HangReportStoreTests.swift
//  SentinelTests
//
//  Created by Nikola Simunko on 03.12.2026..
//

import Foundation
import Testing
@testable import Sentinel

@Suite("Hang report store")
struct HangReportStoreTests {

    @Test("Saved reports are read back newest first")
    func savesNewestFirst() throws {
        let directory = try TemporaryDirectory()
        let store = HangReportStore(fileURL: directory.url.appendingPathComponent("nested/hangs.json"))
        let older = HangFixtures.report(date: Date(timeIntervalSince1970: 1_000))
        let newer = HangFixtures.report(date: Date(timeIntervalSince1970: 2_000))

        store.save([older])
        store.save([newer])

        #expect(store.reports.map(\.id) == [newer.id, older.id])
    }

    @Test("A report survives a JSON round trip")
    func roundTrip() throws {
        let directory = try TemporaryDirectory()
        let store = HangReportStore(fileURL: directory.url.appendingPathComponent("hangs.json"))
        let report = HangFixtures.report(kind: .watchdogTermination, duration: nil)

        store.save([report])

        let saved = try #require(store.reports.first)
        #expect(saved.id == report.id)
        #expect(saved.kind == .watchdogTermination)
        #expect(saved.date == report.date)
        #expect(saved.duration == nil)
        #expect(saved.buildVersion == "42")
        #expect(saved.osVersion == report.osVersion)
        #expect(saved.deviceType == "iPhone17,1")
        #expect(saved.terminationReason == report.terminationReason)
        #expect(saved.callStackTreeJSON == report.callStackTreeJSON)
    }

    @Test("A diagnostic delivered again is dropped, and only new reports are returned")
    func dropsDuplicates() throws {
        let directory = try TemporaryDirectory()
        let store = HangReportStore(fileURL: directory.url.appendingPathComponent("hangs.json"))
        let delivered = HangFixtures.report()
        // `pastDiagnosticPayloads` builds a new report, with a new id, for the same diagnostic
        let redelivered = HangFixtures.report()
        let new = HangFixtures.report(duration: 3)

        #expect(store.save([delivered]).map(\.id) == [delivered.id])
        #expect(store.save([redelivered, new]).map(\.id) == [new.id])
        #expect(store.reports.count == 2)
    }

    @Test("Duplicates within one batch are saved once")
    func dropsDuplicatesWithinBatch() throws {
        let directory = try TemporaryDirectory()
        let store = HangReportStore(fileURL: directory.url.appendingPathComponent("hangs.json"))

        let saved = store.save([HangFixtures.report(), HangFixtures.report()])

        #expect(saved.count == 1)
        #expect(store.reports.count == 1)
    }

    @Test("Reports that differ in kind, date, duration or call stacks are all kept")
    func keepsDifferentDiagnostics() throws {
        let directory = try TemporaryDirectory()
        let store = HangReportStore(fileURL: directory.url.appendingPathComponent("hangs.json"))

        store.save([
            HangFixtures.report(),
            HangFixtures.report(kind: .watchdogTermination),
            HangFixtures.report(date: Date(timeIntervalSince1970: 5_000)),
            HangFixtures.report(duration: 9),
            HangFixtures.report(json: #"{"callStacks":[]}"#)
        ])

        #expect(store.reports.count == 5)
    }

    @Test("Deleting all removes every report")
    func deleteAll() throws {
        let directory = try TemporaryDirectory()
        let store = HangReportStore(fileURL: directory.url.appendingPathComponent("hangs.json"))
        store.save([HangFixtures.report()])

        store.deleteAll()

        #expect(store.reports.isEmpty)
    }
}
