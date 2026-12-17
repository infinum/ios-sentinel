//
//  AgentDemo.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation
import Sentinel
import SentinelRemote

// The app's tests can't make a `RemoteDevice`, which is internal, or settings that stay out of the user's
// defaults and Keychain. These factories give them both, behind an SPI so they aren't part of the kit's API.

extension CompanionAgentAccess {

    /// Access to a device with sample traffic, holding secrets to mask, and mocks that change on the Mac as a
    /// connected device would change them.
    ///
    /// - Parameters:
    ///   - sharedURLs: The requests to mark for the Selected mode, by URL.
    ///   - isConnected: `false` for a device that went away, whose mocks can't be changed.
    @_spi(AgentTesting)
    public static func demo(
        settings: AgentAccessSettings,
        sharedURLs: Set<String> = [],
        isConnected: Bool = true
    ) -> CompanionAgentAccess {
        let device = RemoteDevice.demo()
        let shared = device.timeline.items.compactMap(\.request).filter { sharedURLs.contains($0.url) }
        device.setShared(true, requests: Set(shared.map(\.id)))
        if !isConnected {
            device.detach(reason: RemoteConnection.CloseReason.cancelled)
        }
        return CompanionAgentAccess(settings: settings) { device }
    }

    /// Access while no device is open in the window.
    @_spi(AgentTesting)
    public static func withoutDevice(settings: AgentAccessSettings) -> CompanionAgentAccess {
        CompanionAgentAccess(settings: settings) { nil }
    }
}

extension AgentAccessSettings {

    /// Settings in a throwaway defaults suite, with the token kept in memory.
    ///
    /// The suite is emptied right away rather than when the tests finish, which nothing here sees: the settings
    /// keep working from memory, and only what they write afterwards is left behind.
    @_spi(AgentTesting)
    public static func inMemory(mode: SharingMode) -> AgentAccessSettings {
        let suiteName = "com.infinum.sentinel.companion.tests.\(UUID().uuidString)"
        // Never the user's own defaults.
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            preconditionFailure("Couldn't make the defaults suite \(suiteName).")
        }
        let settings = AgentAccessSettings(defaults: defaults, tokenStore: AgentMemoryTokenStore())
        settings.mode = mode
        defaults.removePersistentDomain(forName: suiteName)
        return settings
    }
}

extension RemoteDevice {

    static func demo() -> RemoteDevice {
        let device = RemoteDevice(
            info: RemoteDeviceInfo(
                id: "demo",
                deviceName: "Demo iPhone",
                systemVersion: "iOS 26.0",
                appName: "Demo App",
                bundleID: "com.infinum.sentinel.demo",
                appVersion: "1.0"
            )
        )
        MockLoopback.attach(
            to: device,
            appMocks: [
                APIMock(
                    name: "Products",
                    method: APIMock.HTTPMethod.get,
                    url: APIMock.URLPattern.wildcard("/v1/products"),
                    body: APIMock.Body.json(#"{"products":[]}"#)
                )
            ]
        )
        let json = ["Content-Type": "application/json"]
        let entries = [
            RemoteNetworkEntry(
                id: UUID(),
                createdAt: Date(),
                method: "GET",
                url: "https://api.example.com/v1/search?q=shoes&token=demo-token",
                requestHeaders: ["Authorization": "Bearer demo-bearer"],
                statusCode: 200,
                responseHeaders: json,
                responseBody: RemoteNetworkEntry.Body(data: Data(#"{"results":[]}"#.utf8)),
                duration: 0.12,
                isMocked: false
            ),
            RemoteNetworkEntry(
                id: UUID(),
                createdAt: Date(),
                method: "POST",
                url: "https://api.example.com/v1/login",
                requestHeaders: json,
                requestBody: RemoteNetworkEntry.Body(data: Data(#"{"username":"ana","password":"hunter2"}"#.utf8)),
                statusCode: 200,
                responseHeaders: json,
                responseBody: RemoteNetworkEntry.Body(data: Data(#"{"access_token":"demo-access","expires_in":3600}"#.utf8)),
                duration: 0.3,
                isMocked: false
            ),
            RemoteNetworkEntry(
                id: UUID(),
                createdAt: Date(),
                method: "GET",
                url: "https://cdn.example.com/logo.png",
                requestHeaders: [:],
                statusCode: 200,
                responseHeaders: ["Content-Type": "image/png"],
                responseBody: RemoteNetworkEntry.Body(data: Data([0x89, 0x50, 0x4E, 0x47, 0xFF, 0xD8])),
                duration: 0.05,
                isMocked: false
            ),
            RemoteNetworkEntry(
                id: UUID(),
                createdAt: Date(),
                method: "GET",
                url: "https://api.example.com/v1/orders",
                requestHeaders: [:],
                errorDescription: "The Internet connection appears to be offline.",
                duration: 0.01,
                isMocked: false
            )
        ]
        for entry in entries {
            device.handle(RemoteMessage.networkEntry(entry))
        }
        device.handle(
            RemoteMessage.logMessage(
                RemoteLogMessage(
                    createdAt: Date(),
                    level: RemoteLogMessage.Level.info,
                    label: "app",
                    text: "Launched",
                    file: "AppDelegate.swift",
                    function: "application(_:didFinishLaunchingWithOptions:)",
                    line: 12
                )
            )
        )
        device.handle(
            RemoteMessage.logMessage(
                RemoteLogMessage(
                    createdAt: Date(),
                    level: RemoteLogMessage.Level.warning,
                    label: "auth",
                    text: "Refreshing the session with refresh_token=demo-refresh",
                    metadata: [
                        "token": "demo-token",
                        "screen": "Home"
                    ],
                    file: "Session.swift",
                    function: "refresh()",
                    line: 88
                )
            )
        )
        return device
    }
}

#endif
