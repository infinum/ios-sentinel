//
//  SceneInteractionTrackerTests.swift
//  SentinelTests
//
//  Created by Karlo Čeh on 18.12.2026..
//

#if os(iOS)

import Testing
import UIKit
@testable import Sentinel

@Suite("Scene interaction tracker")
struct SceneInteractionTrackerTests {

    // MARK: - Events

    @Test("Touches and presses count as interaction", arguments: [UIEvent.EventType.touches, .presses])
    func touchesAndPressesCount(type: UIEvent.EventType) {
        #expect(SceneInteractionTracker.isInteraction(type))
    }

    @Test(
        "Pointer, motion and remote control events don't count as interaction",
        arguments: [UIEvent.EventType.hover, .scroll, .transform, .motion, .remoteControl]
    )
    func otherEventsDontCount(type: UIEvent.EventType) {
        #expect(!SceneInteractionTracker.isInteraction(type))
    }

    // MARK: - Notifications

    @Test("A notification records its scene when none is recorded")
    func notificationFillsInMissingScene() {
        #expect(SceneInteractionTracker.notificationMayRecord(over: nil))
    }

    @Test("A notification replaces a recorded scene that was disconnected")
    func notificationReplacesDisconnectedScene() {
        #expect(SceneInteractionTracker.notificationMayRecord(over: .unattached))
    }

    @Test(
        "A notification doesn't replace a recorded scene that is still connected",
        arguments: [UIScene.ActivationState.foregroundActive, .foregroundInactive, .background]
    )
    func notificationKeepsConnectedScene(state: UIScene.ActivationState) {
        #expect(!SceneInteractionTracker.notificationMayRecord(over: state))
    }
}

#endif
