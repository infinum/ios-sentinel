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

        /// One of the scene's windows is the app's key window, so the user is in this scene.
        let containsKeyWindow: Bool
    }

    /// Picks a scene, kept free of UIKit so unit tests can check the ordering with plain values on any platform.
    ///
    /// Only app scenes are considered. Among those it picks, in order:
    /// 1. the foreground-active scene that contains the key window;
    /// 2. any foreground-active scene;
    /// 3. any scene, only when `fallBackToAnyScene` is `true`.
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

        if let keyScene = activeScenes.first(where: \.traits.containsKeyWindow) {
            return keyScene.scene
        }
        if let activeScene = activeScenes.first {
            return activeScene.scene
        }
        return fallBackToAnyScene ? appScenes.first?.scene : nil
    }
}

#if os(iOS)
extension HostingScene {

    /// The scene the user is in, or `nil` when the app has no foreground-active scene.
    ///
    /// "The scene the user is in" is the one whose windows include the app's key window, as shake events reach
    /// `UIApplication` through the key window's responder chain. It is not `scene.keyWindow != nil`: on iOS 15+ every
    /// scene with a window has a `keyWindow`. Call on the main thread.
    ///
    /// - Parameter fallBackToAnyScene: Whether to return a connected app scene when none is foreground-active.
    ///   Only the Device info should pass `true`: presenting Sentinel or showing a toast in a scene that isn't on
    ///   screen yet would go unseen.
    static func current(fallBackToAnyScene: Bool = false) -> UIWindowScene? {
        dispatchPrecondition(condition: .onQueue(.main))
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
            containsKeyWindow: scene.windows.contains(where: \.isKeyWindow)
        )
    }
}
#endif
