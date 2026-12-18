//
//  Sentinel.swift
//  Sentinel
//
//  Created by Vlaho Poluta on 30/07/2020.
//

import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Defines singleton instance of the Sentinel.
///
/// The Sentinel can be configured with different configurations. Based on
/// the provided configuration, Sentinel will be triggered from different events and show different tools.
public final class Sentinel {

    // MARK: - Internal properties
    
    var configuration: Configuration?

    // MARK: - Public properties
    
    /// Singleton instance of the Sentinel.
    public static let shared = Sentinel()
    
    // MARK: - Public methods
    
    /// Setups the Sentinel with provided configuration.
    ///
    /// - Parameter configuration: The configuration used to setup current instance of the Sentinel.
    public func setup(with configuration: Configuration) {
        Self.restoreBuiltInPreferences(for: configuration)
        Self.startTrackingSceneInteractions()
        self.configuration = configuration
        configuration.trigger?.subscribe {
            // A trigger can fire on any queue (`NotificationTrigger` takes one), but scenes and presenting need the main thread.
            if Thread.isMainThread {
                Self.toggleTools(with: configuration)
            } else {
                DispatchQueue.main.async { Self.toggleTools(with: configuration) }
            }
        }
    }

    /// Creates the Sentinel View with tools.
    ///
    /// - Parameter configuration: The configuration used to setup current instance of the Sentinel.
    public static func createSentinelView(with configuration: Configuration) -> SentinelTabBarView {
        createSentinelView(with: configuration, report: SentinelReport())
    }

    // MARK: - Internal methods

    #if os(iOS)
    /// Creates the Sentinel View with tools, its Device tab describing the given scene.
    static func createSentinelView(with configuration: Configuration, scene: UIWindowScene) -> SentinelTabBarView {
        createSentinelView(with: configuration, report: SentinelReport(deviceSections: DeviceInfoProvider.sections(for: scene)))
    }
    #endif

    /// Dismisses Sentinel when it is shown, and presents it otherwise.
    private static func toggleTools(with configuration: Configuration) {
        let provider = configuration.sourceScreenProvider
        #if os(iOS)
        // Pick the scene once, so checking, dismissing and presenting all work in the same window.
        if let scene = HostingScene.current() {
            guard !provider.isShown(in: scene) else {
                provider.dismiss(in: scene)
                return
            }
            provider.showTools(for: createSentinelView(with: configuration, scene: scene), in: scene)
            return
        }
        #endif
        guard !provider.isShown() else {
            provider.dismiss()
            return
        }
        provider.showTools(for: createSentinelView(with: configuration))
    }

    private static func createSentinelView(with configuration: Configuration, report: SentinelReport) -> SentinelTabBarView {
        restoreBuiltInPreferences(for: configuration)
        startTrackingSceneInteractions()
        let tabItems = createTabItems(
            with: configuration.tools,
            preferences: configuration.preferences,
            showsTouchesToggle: configuration.showsTouchesToggle,
            report: report
        )

        return SentinelTabBarView(tabs: tabItems)
    }
}

// MARK: - Configuration

public extension Sentinel {

    /// Defines configuration used to define Sentinel.
    ///
    /// Based on the provided properties, Sentinel will be shown based on different event
    /// and it will show different tools.
    struct Configuration {

        // MARK: - Public properties

        /// The trigger event which starts the Sentinel.
        public let trigger: Trigger?

        /// The screen used for presenting the Sentinel.
        public let sourceScreenProvider: SourceScreenProvider

        /// Tools which are available from the Sentinel.
        public let tools: [Tool]

        /// Items which are shown on preferences screen
        public let preferences: [PreferencesTool.Section]

        /// Whether the Preferences tab starts with Sentinel's own section and its Show touches toggle. Only used on iOS.
        public let showsTouchesToggle: Bool

        // MARK: - Lifecycle

        /// Creates a new configuration.
        ///
        /// - Parameters:
        ///     - trigger: The trigger event which opens the Sentinel.
        ///     - sourceScreenProvider: The screen from which Sentinel can be presented.
        ///     - tools: Tools available from the Sentinel.
        ///     - preferences: Section items which can allow or deny an activity inside the app
        ///     - showsTouchesToggle: Whether the Preferences tab starts with Sentinel's own section and its Show touches toggle.
        ///       Pass `false` to leave the section out and never draw touches, even if the toggle was left on. Only used on iOS.
        public init(
            trigger: Trigger? = nil,
            sourceScreenProvider: SourceScreenProvider = SourceScreenProviders.default,
            tools: [Tool],
            preferences: [PreferencesTool.Section] = [],
            showsTouchesToggle: Bool = true
        ) {
            self.trigger = trigger
            self.sourceScreenProvider = sourceScreenProvider
            self.tools = tools
            self.preferences = preferences
            self.showsTouchesToggle = showsTouchesToggle
        }
    }
}
