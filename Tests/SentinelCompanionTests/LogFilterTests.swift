//
//  LogFilterTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Log filter")
struct LogFilterTests {

    private let signedIn = RemoteLogMessage.sample(
        level: RemoteLogMessage.Level.info,
        label: "auth",
        text: "Signed in as Ana"
    )
    private let evicted = RemoteLogMessage.sample(
        level: RemoteLogMessage.Level.debug,
        label: "cache",
        text: "Evicted 3 images"
    )
    private let failed = RemoteLogMessage.sample(
        level: RemoteLogMessage.Level.error,
        label: "auth",
        text: "Sign in failed"
    )

    @Test("An empty filter lets everything through and isn't active")
    func empty() {
        let filter = LogFilter()

        #expect(RemoteLogMessage.Level.allCases.map(message(at:)).allSatisfy(filter.matches))
        #expect(!filter.isActive)
    }

    @Test("Each threshold lets through its level and the more severe ones")
    func thresholds() {
        var filter = LogFilter()

        filter.threshold = LogFilter.Threshold.debug
        #expect(levels(through: filter) == [.debug, .info, .notice, .warning, .error, .critical])

        filter.threshold = LogFilter.Threshold.info
        #expect(levels(through: filter) == [.info, .notice, .warning, .error, .critical])

        filter.threshold = LogFilter.Threshold.warning
        #expect(levels(through: filter) == [.warning, .error, .critical])

        filter.threshold = LogFilter.Threshold.error
        #expect(levels(through: filter) == [.error, .critical])
        #expect(filter.isActive)
    }

    @Test("Search looks at the text and the label, ignoring case and surrounding spaces")
    func search() {
        var filter = LogFilter()

        filter.searchText = "SIGNED"
        #expect(filter.matches(signedIn))
        #expect(!filter.matches(evicted))

        filter.searchText = " cache "
        #expect(filter.matches(evicted))
        #expect(!filter.matches(signedIn))
        #expect(filter.isActive)
    }

    @Test("Search and the level threshold combine")
    func combined() {
        var filter = LogFilter()
        filter.searchText = "auth"
        filter.threshold = LogFilter.Threshold.error

        #expect(filter.matches(failed))
        #expect(!filter.matches(signedIn))
        #expect(!filter.matches(evicted))
    }

    private func message(at level: RemoteLogMessage.Level) -> RemoteLogMessage {
        RemoteLogMessage.sample(level: level)
    }

    private func levels(through filter: LogFilter) -> [RemoteLogMessage.Level] {
        RemoteLogMessage.Level.allCases.filter { filter.matches(message(at: $0)) }
    }
}
