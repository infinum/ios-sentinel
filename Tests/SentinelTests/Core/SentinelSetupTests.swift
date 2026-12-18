//
//  SentinelSetupTests.swift
//  SentinelTests
//
//  Created by Nikola Simunko on 12.10.2026..
//

import Foundation
import Testing
@testable import Sentinel

// Reads UIKit scene state on iOS, which must happen on the main thread.
@Suite("Sentinel setup")
@MainActor
struct SentinelSetupTests {

    // A fresh instance instead of `Sentinel.shared`, so tests don't share configuration.
    private let sentinel = Sentinel()
    private let trigger = MockTrigger()
    private let screenProvider = MockSourceScreenProvider()

    @Test("setup stores the configuration and subscribes to the trigger")
    func setupStoresConfiguration() {
        sentinel.setup(with: makeConfiguration())

        #expect(sentinel.configuration?.tools.map(\.name) == ["Tool"])
        #expect(trigger.events != nil)
    }

    @Test("Firing the trigger while hidden shows the tools")
    func triggerShowsToolsWhenHidden() {
        sentinel.setup(with: makeConfiguration())
        screenProvider.isShownResult = false

        trigger.fire()

        #expect(screenProvider.showToolsCount == 1)
        #expect(screenProvider.dismissCount == 0)
    }

    @Test("Firing the trigger while shown dismisses the tools")
    func triggerDismissesWhenShown() {
        sentinel.setup(with: makeConfiguration())
        screenProvider.isShownResult = true

        trigger.fire()

        #expect(screenProvider.showToolsCount == 0)
        #expect(screenProvider.dismissCount == 1)
    }

    @Test("A trigger fired off the main thread checks, shows and dismisses on the main thread", arguments: [false, true])
    func triggerOffMainThreadRunsOnMainThread(isShown: Bool) async {
        sentinel.setup(with: makeConfiguration())
        screenProvider.isShownResult = isShown
        // Only fired from the background queue, while the test waits for it.
        nonisolated(unsafe) let trigger = trigger

        let firedOnMainThread = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                trigger.fire()
                continuation.resume(returning: Thread.isMainThread)
            }
        }
        // The trigger queued the toggle on the main queue, so a block queued after it runs once it's done.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }

        #expect(!firedOnMainThread)
        #expect(screenProvider.callsOnMainThread == [true, true])
        #expect(screenProvider.showToolsCount == (isShown ? 0 : 1))
        #expect(screenProvider.dismissCount == (isShown ? 1 : 0))
    }

    @Test("Configuration defaults to no trigger, no preferences and the Show touches toggle")
    func configurationDefaults() {
        let configuration = Sentinel.Configuration(tools: [])

        #expect(configuration.trigger == nil)
        #expect(configuration.preferences.isEmpty)
        #expect(configuration.tools.isEmpty)
        #expect(configuration.showsTouchesToggle)
    }
}

private extension SentinelSetupTests {

    func makeConfiguration() -> Sentinel.Configuration {
        Sentinel.Configuration(
            trigger: trigger,
            sourceScreenProvider: screenProvider,
            tools: [MockTool(name: "Tool")]
        )
    }
}
