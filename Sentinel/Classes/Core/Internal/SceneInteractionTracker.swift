//
//  SceneInteractionTracker.swift
//  Sentinel
//
//  Created by Karlo Čeh on 18.12.2026..
//

#if os(iOS)

import UIKit

/// Remembers the window scene the user last interacted with.
///
/// Triggers don't say which window they came from, and `isKeyWindow` can't tell: it is per scene (every scene of an iPad
/// simulator reported one, even those that weren't foreground-active), so it isn't known to single out one scene. The scene the user last touched, typed in or switched
/// to is the best answer to "which window is the user in". Use from the main thread.
final class SceneInteractionTracker {

    // MARK: - Internal properties

    static let shared = SceneInteractionTracker()

    /// The app scene the user last interacted with. Weak, so a closed window doesn't keep its scene alive.
    private(set) weak var scene: UIWindowScene?

    // MARK: - Private properties

    private var observers: [NSObjectProtocol] = []

    // MARK: - Internal methods

    /// Installs the `sendEvent(_:)` hook and the scene notifications. Does nothing after the first call.
    func start() {
        UIWindow.installSendEventHook
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { [weak self] notification in
                self?.record(notification.object as? UIWindowScene)
            },
            center.addObserver(forName: UIWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] notification in
                self?.record((notification.object as? UIWindow)?.windowScene)
            }
        ]
    }

    /// Remembers the scene, unless it is an external display or AirPlay scene.
    func record(_ scene: UIWindowScene?) {
        guard let scene, scene !== self.scene, HostingScene.isApplicationScene(scene) else { return }
        self.scene = scene
    }

    /// Called for every event a window receives. Hovering a pointer over a window isn't a sign the user is working in it.
    func recordInteraction(_ event: UIEvent, in window: UIWindow) {
        guard event.type != .hover else { return }
        record(window.windowScene)
    }
}

// MARK: - UIWindow swizzle

extension UIWindow {

    /// The one `sendEvent(_:)` hook, shared by the scene tracker and the touch visualizer.
    static let installSendEventHook: Void = {
        guard let originalMethod = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:))),
              let swizzledMethod = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sentinel_sendEvent(_:)))
        else { return }
        method_exchangeImplementations(originalMethod, swizzledMethod)
    }()

    // Not `swizzled_`, unlike `Trigger.swift`: ShowTime adds `swizzled_sendEvent(_:)` to `UIWindow`,
    // and two categories with the same selector would undo each other's exchange.
    @objc func sentinel_sendEvent(_ event: UIEvent) {
        sentinel_sendEvent(event) // original implementation, always first
        SceneInteractionTracker.shared.recordInteraction(event, in: self)
        guard TouchVisualizer.shared.isDrawing, event.type == .touches else { return }
        TouchVisualizer.shared.handle(event.touches(for: self) ?? [], in: self)
    }
}

#endif
