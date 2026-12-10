//
//  HostingSceneTests.swift
//  SentinelTests
//
//  Created by Karlo Čeh on 10.12.2026..
//

import Testing
@testable import Sentinel

@Suite("Hosting scene")
struct HostingSceneTests {

    // MARK: - Active scenes

    @Test("The scene containing the key window wins over an earlier foreground-active scene")
    func keyWindowSceneWins() {
        let scenes = [
            TestScene("first", isForegroundActive: true),
            TestScene("second", isForegroundActive: true, containsKeyWindow: true),
            TestScene("third", isForegroundActive: true)
        ]

        #expect(pick(from: scenes) == "second")
    }

    @Test("Without a key window, the first foreground-active scene is picked")
    func firstActiveSceneWithoutKeyWindow() {
        let scenes = [
            TestScene("inactive"),
            TestScene("first active", isForegroundActive: true),
            TestScene("second active", isForegroundActive: true)
        ]

        #expect(pick(from: scenes) == "first active")
    }

    @Test("An inactive scene containing the key window doesn't beat an active one")
    func inactiveKeyWindowSceneLoses() {
        let scenes = [
            TestScene("inactive with key window", containsKeyWindow: true),
            TestScene("active", isForegroundActive: true)
        ]

        #expect(pick(from: scenes) == "active")
    }

    // MARK: - No active scene

    @Test("With no active scene, nothing is picked by default")
    func noActiveSceneByDefault() {
        let scenes = [TestScene("first"), TestScene("second", containsKeyWindow: true)]

        #expect(pick(from: scenes) == nil)
    }

    @Test("With no active scene, the first app scene is picked when falling back to any scene")
    func anySceneFallback() {
        let scenes = [TestScene("first"), TestScene("second", containsKeyWindow: true)]

        #expect(pick(from: scenes, fallBackToAnyScene: true) == "first")
    }

    @Test("An active scene is still preferred when falling back to any scene")
    func activeSceneBeatsFallback() {
        let scenes = [TestScene("inactive"), TestScene("active", isForegroundActive: true)]

        #expect(pick(from: scenes, fallBackToAnyScene: true) == "active")
    }

    @Test("Without scenes, nothing is picked")
    func noScenes() {
        #expect(pick(from: []) == nil)
        #expect(pick(from: [], fallBackToAnyScene: true) == nil)
    }

    // MARK: - Non-app scenes

    @Test("A scene that isn't an app scene is never picked, even if active and holding the key window")
    func nonAppSceneIsIgnored() {
        let scenes = [
            TestScene("external display", isApplicationScene: false, isForegroundActive: true, containsKeyWindow: true),
            TestScene("app", isForegroundActive: true)
        ]

        #expect(pick(from: scenes) == "app")
    }

    @Test("The any-scene fallback doesn't pick a scene that isn't an app scene either")
    func nonAppSceneIsNotAFallback() {
        let externalDisplay = TestScene("external display", isApplicationScene: false)

        #expect(pick(from: [externalDisplay], fallBackToAnyScene: true) == nil)
        #expect(pick(from: [externalDisplay, TestScene("app")], fallBackToAnyScene: true) == "app")
    }
}

// MARK: - Helpers

private extension HostingSceneTests {

    struct TestScene {

        let name: String
        let traits: HostingScene.Traits

        init(
            _ name: String,
            isApplicationScene: Bool = true,
            isForegroundActive: Bool = false,
            containsKeyWindow: Bool = false
        ) {
            self.name = name
            traits = HostingScene.Traits(
                isApplicationScene: isApplicationScene,
                isForegroundActive: isForegroundActive,
                containsKeyWindow: containsKeyWindow
            )
        }
    }

    func pick(from scenes: [TestScene], fallBackToAnyScene: Bool = false) -> String? {
        HostingScene.pick(from: scenes, fallBackToAnyScene: fallBackToAnyScene, traits: \.traits)?.name
    }
}
