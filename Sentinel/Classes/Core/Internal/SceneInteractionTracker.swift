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
/// Triggers don't say which window they came from, and `isKeyWindow` can't tell: it is per scene (every scene of an
/// iPad simulator reported one, even those that weren't foreground-active), so it isn't known to single out one scene.
/// The scene the user last touched or typed in is the best answer to "which window is the user in".
///
/// Scene activation and key window notifications only fill in a scene while none is recorded: when the app comes back
/// to the foreground, or Split View or Slide Over changes, every active scene posts them in no particular order, so
/// letting them replace the recorded scene would move it to whichever scene posted last. Use from the main thread.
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
                self?.recordIfNoneRecorded(notification.object as? UIWindowScene)
            },
            center.addObserver(forName: UIWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] notification in
                self?.recordIfNoneRecorded((notification.object as? UIWindow)?.windowScene)
            }
        ]
    }

    /// Remembers the scene, unless it is an external display or AirPlay scene.
    func record(_ scene: UIWindowScene?) {
        guard let scene, scene !== self.scene, HostingScene.isApplicationScene(scene) else { return }
        self.scene = scene
    }

    /// Remembers the scene a scene activation or key window notification names, unless a scene is already recorded
    /// and still connected.
    func recordIfNoneRecorded(_ scene: UIWindowScene?) {
        guard Self.notificationMayRecord(over: self.scene?.activationState) else { return }
        record(scene)
    }

    /// Called for every event a window receives.
    func recordInteraction(_ event: UIEvent, in window: UIWindow) {
        guard Self.isInteraction(event.type) else { return }
        record(window.windowScene)
    }

    /// Whether a scene activation or key window notification may record its scene, given the activation state of the
    /// recorded scene (`nil` when none is recorded, or it was closed and released). A recorded scene that is only in the
    /// background or inactive keeps its place: `HostingScene` skips it until it is foreground-active again.
    static func notificationMayRecord(over recordedState: UIScene.ActivationState?) -> Bool {
        guard let recordedState else { return true }
        return recordedState == .unattached
    }

    /// Whether an event shows the user is working in the window that receives it: a touch (a finger, a pencil, or a
    /// pointer click) or a key or button press. Pointer hovering and scrolling, trackpad pinches and rotations, motion
    /// and remote control events don't, because the pointer can be over one window while the user types in another.
    static func isInteraction(_ type: UIEvent.EventType) -> Bool {
        type == .touches || type == .presses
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
        // Recorded before the event is delivered: a trigger can fire while it is handled (a `.touchDown` action or a
        // `pressesBegan` override), and it must already see this window's scene, not the previous one.
        SceneInteractionTracker.shared.recordInteraction(event, in: self)
        sentinel_sendEvent(event) // original implementation
        guard TouchVisualizer.shared.isDrawing, event.type == .touches else { return }
        TouchVisualizer.shared.handle(event.touches(for: self) ?? [], in: self)
    }
}

#endif
