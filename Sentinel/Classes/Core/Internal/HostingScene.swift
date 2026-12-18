//
//  HostingScene.swift
//  Sentinel
//
//  Created by Karlo Čeh on 10.12.2026..
//

import Foundation
#if os(iOS)
import UIKit
#endif

/// Picks the window scene Sentinel works in: the one it presents in, shows toasts in and describes on the Device tab.
///
/// Every scene lookup in Sentinel goes through here. On iPad an app can have several foreground-active scenes at
/// once, and `UIApplication.connectedScenes` is an unordered set, so taking the first active scene picks one at random.
enum HostingScene {

    /// What the ordering needs to know about a scene.
    struct Traits {

        /// The scene shows the app's own UI, rather than an external display or AirPlay screen.
        let isApplicationScene: Bool

        /// The scene is in the foreground and receives events.
        let isForegroundActive: Bool

        /// The user last touched, typed in or switched to this scene.
        let isLastInteractionScene: Bool

        /// One of the scene's windows is the key window. That is per scene, so it can't single out one of several
        /// active scenes; it only breaks the tie when the user hasn't interacted with any of them yet.
        let containsKeyWindow: Bool
    }

    /// Picks a scene, kept free of UIKit so unit tests can check the ordering with plain values on any platform.
    ///
    /// Only app scenes are considered. Among those it picks, in order:
    /// 1. the foreground-active scene the user last interacted with;
    /// 2. the foreground-active scene that contains the key window;
    /// 3. any foreground-active scene;
    /// 4. the scene the user last interacted with, or else any scene, only when `fallBackToAnyScene` is `true`.
    ///
    /// - Parameters:
    ///   - scenes: The connected scenes.
    ///   - fallBackToAnyScene: Whether to return a scene that isn't foreground-active when no scene is.
    ///   - traits: Reads a scene's traits.
    static func pick<Scene>(
        from scenes: [Scene],
        fallBackToAnyScene: Bool,
        traits: (Scene) -> Traits
    ) -> Scene? {
        let appScenes = scenes
            .map { (scene: $0, traits: traits($0)) }
            .filter(\.traits.isApplicationScene)
        let activeScenes = appScenes.filter(\.traits.isForegroundActive)

        if let interactedScene = activeScenes.first(where: \.traits.isLastInteractionScene) {
            return interactedScene.scene
        }
        if let keyScene = activeScenes.first(where: \.traits.containsKeyWindow) {
            return keyScene.scene
        }
        if let activeScene = activeScenes.first {
            return activeScene.scene
        }
        guard fallBackToAnyScene else { return nil }
        return (appScenes.first(where: \.traits.isLastInteractionScene) ?? appScenes.first)?.scene
    }
}

#if os(iOS)
extension HostingScene {

    /// The scene the user is in, or `nil` when the app has no foreground-active scene.
    ///
    /// "The scene the user is in" is the one they last interacted with (`SceneInteractionTracker`). The key window can't
    /// be relied on: `isKeyWindow` is per scene (an iPad simulator reported a key window for every scene, even ones
    /// that weren't foreground-active), so it isn't known to single out one scene when several are active, and
    /// `scene.keyWindow != nil` is true for every scene with a window on iOS 15+. The key window only breaks the tie before any interaction was recorded,
    /// which is all there is to go on on an iPhone anyway. Call on the main thread.
    ///
    /// - Parameter fallBackToAnyScene: Whether to return a connected app scene when none is foreground-active.
    ///   Only the Device info should pass `true`: presenting Sentinel or showing a toast in a scene that isn't on
    ///   screen yet would go unseen.
    static func current(fallBackToAnyScene: Bool = false) -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return pick(from: scenes, fallBackToAnyScene: fallBackToAnyScene, traits: traits(of:))
    }

    /// Whether the scene shows the app's own UI, rather than an external display or AirPlay screen.
    static func isApplicationScene(_ scene: UIScene) -> Bool {
        scene.session.role == .windowApplication
    }

    private static func traits(of scene: UIWindowScene) -> Traits {
        Traits(
            isApplicationScene: isApplicationScene(scene),
            isForegroundActive: scene.activationState == .foregroundActive,
            isLastInteractionScene: scene === SceneInteractionTracker.shared.scene,
            containsKeyWindow: scene.windows.contains(where: \.isKeyWindow)
        )
    }
}
#endif
