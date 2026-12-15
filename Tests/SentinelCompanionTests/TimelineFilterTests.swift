//
//  TimelineFilterTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Timeline filter")
struct TimelineFilterTests {

    private let users = TimelineItem.request(RemoteNetworkEntry.sample(url: "https://api.example.com/v1/users"))
    private let login = TimelineItem.request(
        RemoteNetworkEntry.sample(
            method: "POST",
            url: "https://auth.example.com/login",
            statusCode: 401,
            isMocked: true
        )
    )
    private let offline = TimelineItem.request(
        RemoteNetworkEntry.sample(
            url: "https://cdn.example.com/a.png",
            statusCode: nil,
            errorDescription: "The Internet connection appears to be offline."
        )
    )
    private let inFlight = TimelineItem.request(RemoteNetworkEntry.sample(isCompleted: false))

    @Test("An empty filter lets everything through and isn't active")
    func empty() {
        let filter = TimelineFilter()

        #expect([users, login, offline, inFlight].allSatisfy(filter.matches))
        #expect(!filter.isActive)
    }

    @Test("Search looks at the URL, the method and the status code, ignoring case")
    func search() {
        var filter = TimelineFilter()

        filter.searchText = "USERS"
        #expect(filter.matches(users))
        #expect(!filter.matches(login))

        filter.searchText = "post"
        #expect(filter.matches(login))

        filter.searchText = " 401 "
        #expect(filter.matches(login))
        #expect(!filter.matches(users))
        #expect(filter.isActive)
    }

    @Test("Errors are statuses from 400 up and failed requests, not requests still in flight")
    func errors() {
        var filter = TimelineFilter()
        filter.showsErrorsOnly = true

        #expect(filter.matches(login))
        #expect(filter.matches(offline))
        #expect(!filter.matches(users))
        #expect(!filter.matches(inFlight))
    }

    @Test("Mocked keeps what an API mock answered")
    func mocked() {
        var filter = TimelineFilter()
        filter.showsMockedOnly = true

        #expect(filter.matches(login))
        #expect(!filter.matches(users))
    }

    @Test("A host keeps that host's requests, ignoring case")
    func host() {
        var filter = TimelineFilter()
        filter.host = "AUTH.example.com"

        #expect(filter.matches(login))
        #expect(!filter.matches(users))
    }

    @Test("The hosts are listed once each, sorted")
    func hosts() {
        let hosts = TimelineFilter.hosts(in: [users, login, offline, inFlight])

        #expect(hosts == ["api.example.com", "auth.example.com", "cdn.example.com"])
    }
}
