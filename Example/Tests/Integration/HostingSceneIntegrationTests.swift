//
//  HostingSceneIntegrationTests.swift
//  Sentinel_Tests
//
//  Created by Karlo Čeh on 10.12.2026..
//

import Testing
import UIKit
@testable import Sentinel

extension IntegrationTests {

    @Suite("Hosting scene")
    @MainActor
    struct HostingSceneIntegrationTests {

        @Test("The current scene is the host app's foreground-active scene")
        func currentSceneIsHostAppScene() throws {
            let scene = try #require(HostingScene.current())

            #expect(UIApplication.shared.connectedScenes.contains(scene))
            #expect(scene.session.role == .windowApplication)
            #expect(scene.activationState == .foregroundActive)
            #expect(scene.windows.contains { $0.isKeyWindow })
        }

        @Test("Falling back to any scene returns the same scene while it is active")
        func fallbackKeepsActiveScene() throws {
            let scene = try #require(HostingScene.current())

            #expect(HostingScene.current(fallBackToAnyScene: true) === scene)
        }

        @Test("Scene activation and key window notifications leave the scene the user is in recorded")
        func trackerKeepsSceneOnNotifications() throws {
            let scene = try #require(HostingScene.current())
            SceneInteractionTracker.shared.start()
            SceneInteractionTracker.shared.record(scene)

            NotificationCenter.default.post(name: UIScene.didActivateNotification, object: scene)
            #expect(SceneInteractionTracker.shared.scene === scene)

            let window = try #require(scene.windows.first)
            NotificationCenter.default.post(name: UIWindow.didBecomeKeyNotification, object: window)
            #expect(SceneInteractionTracker.shared.scene === scene)
        }

        @Test("The scene the tracker remembers is the one picked")
        func recordedSceneIsPicked() throws {
            let scene = try #require(HostingScene.current())
            SceneInteractionTracker.shared.record(scene)

            #expect(HostingScene.current() === scene)
            #expect(HostingScene.current(fallBackToAnyScene: true) === scene)
        }

        @Test("The host app's scene counts as an application scene")
        func applicationSceneRole() throws {
            let scene = try #require(HostingScene.current())

            #expect(HostingScene.isApplicationScene(scene))
        }
    }
}
