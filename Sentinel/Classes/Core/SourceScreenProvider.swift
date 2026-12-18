//
//  SourceScreenProvider.swift
//  Sentinel
//
//  Created by Vlaho Poluta on 30/07/2020.
//

//import UIKit
import SwiftUI

/// Defines source screen which will be used to present Sentinel when triggered.
public protocol SourceScreenProvider {

    /// The view controller used for presenting the Sentinel.
    func showTools(for view: some View)

    /// Checks if Sentinel is already shown
    func isShown() -> Bool

    /// Dismisses Sentinel, used if the user triggers the showing of Sentinel but it is already shown
    func dismiss()

    #if os(iOS)
    /// Presents Sentinel in the given window scene.
    ///
    /// Sentinel calls this when it knows which scene the user is in, so a custom provider can present in that scene.
    /// The default implementation calls `showTools(for:)`.
    func showTools(for view: some View, in scene: UIWindowScene)

    /// Checks if Sentinel is already shown in the given window scene.
    ///
    /// The default implementation calls `isShown()`.
    func isShown(in scene: UIWindowScene) -> Bool

    /// Dismisses Sentinel from the given window scene.
    ///
    /// The default implementation calls `dismiss()`.
    func dismiss(in scene: UIWindowScene)
    #endif
}

#if os(iOS)
public extension SourceScreenProvider {

    func showTools(for view: some View, in scene: UIWindowScene) {
        showTools(for: view)
    }

    func isShown(in scene: UIWindowScene) -> Bool {
        isShown()
    }

    func dismiss(in scene: UIWindowScene) {
        dismiss()
    }
}
#endif

/// Provides possible source screens used for presenting the Sentinel.
public enum SourceScreenProviders {

    // MARK: - Public providers
    
    /// Default source screen provider.
    public static var `default`: SourceScreenProvider { DefaultSourceScreenProvider() }
}

/// Defines default source screen provider used for presenting the Sentinel.
public struct DefaultSourceScreenProvider: SourceScreenProvider {

    // MARK: - Public properties

    #if os(macOS)
    public func showTools(for view: some View) {
        let keyWindow = NSApplication.shared.keyWindow
        let controller = NSHostingController(rootView: view)
        controller.view.frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        keyWindow?.contentViewController?.presentAsModalWindow(controller)
    }

    public func isShown() -> Bool {
        NSApplication.shared.windows.compactMap(\.contentViewController).contains(where: { $0 is NSHostingController<SentinelTabBarView> })
    }

    public func dismiss() {
        NSApplication.shared.windows.first(where: { $0.contentViewController is NSHostingController<SentinelTabBarView> })?.close()
    }
    #else

    public func showTools(for view: some View) {
        guard let scene = HostingScene.current() else { return }
        showTools(for: view, in: scene)
    }

    public func isShown() -> Bool {
        guard let scene = HostingScene.current() else { return false }
        return isShown(in: scene)
    }

    public func dismiss() {
        guard let scene = HostingScene.current() else { return }
        dismiss(in: scene)
    }

    public func showTools(for view: some View, in scene: UIWindowScene) {
        topMostController(in: scene)?.present(UIHostingController(rootView: view), animated: true)
    }

    public func isShown(in scene: UIWindowScene) -> Bool {
        topMostController(in: scene) is UIHostingController<SentinelTabBarView>
    }

    public func dismiss(in scene: UIWindowScene) {
        topMostController(in: scene)?.dismiss(animated: true)
    }

    // MARK: - Private methods

    /// The scene is already chosen, so its own key window is the one to use.
    private func topMostController(in scene: UIWindowScene) -> UIViewController? {
        guard var topController = scene.keyWindow?.rootViewController else {
            return nil
        }

        while let newTopController = topController.presentedViewController {
            topController = newTopController
        }

        return topController
    }
    #endif
}
