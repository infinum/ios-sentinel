//
//  SourceScreenProviderIntegrationTests.swift
//  Sentinel_Tests
//
//  Created by Nikola Simunko on 12.10.2026..
//

import SwiftUI
import Testing
import UIKit
@testable import Sentinel

extension IntegrationTests {

    @Suite("Default source screen provider")
    @MainActor
    struct SourceScreenProviderIntegrationTests {

        private let provider = DefaultSourceScreenProvider()

        @Test("Nothing is shown before Sentinel is presented")
        func notShownInitially() {
            #expect(!provider.isShown())
        }

        @Test("Sentinel is presented on top of the app and dismissed again")
        func presentAndDismiss() async throws {
            let view = Sentinel.createSentinelView(with: Sentinel.Configuration(tools: []))

            provider.showTools(for: view)
            try await waitUntil { provider.isShown() }

            provider.dismiss()
            try await waitUntil { !provider.isShown() && !isPresenting() }
        }

        @Test("Sentinel is presented in a given scene and dismissed from it through the protocol")
        func presentAndDismissInScene() async throws {
            let provider: any SourceScreenProvider = DefaultSourceScreenProvider()
            let scene = try #require(hostScene())
            let view = Sentinel.createSentinelView(with: Sentinel.Configuration(tools: []), scene: scene)

            provider.showTools(for: view, in: scene)
            try await waitUntil { provider.isShown(in: scene) }

            provider.dismiss(in: scene)
            try await waitUntil { !provider.isShown(in: scene) && !isPresenting() }
        }

        @Test("A provider that only implements the scene-less methods gets them called by the scene ones")
        func sceneMethodsFallBackToSceneLessOnes() throws {
            let recorder = RecordingSourceScreenProvider()
            let provider: any SourceScreenProvider = recorder
            let scene = try #require(hostScene())

            provider.showTools(for: Text("Sentinel"), in: scene)
            #expect(provider.isShown(in: scene))
            provider.dismiss(in: scene)

            #expect(recorder.calls == ["showTools", "isShown", "dismiss"])
        }

        private func hostScene() -> UIWindowScene? {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
        }

        private func isPresenting() -> Bool {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .contains { $0.rootViewController?.presentedViewController != nil }
        }
    }
}

// MARK: - RecordingSourceScreenProvider

/// Implements only the requirements that predate scenes, so the scene ones come from the protocol extension.
private final class RecordingSourceScreenProvider: SourceScreenProvider {

    private(set) var calls: [String] = []

    func showTools(for view: some View) {
        calls.append("showTools")
    }

    func isShown() -> Bool {
        calls.append("isShown")
        return true
    }

    func dismiss() {
        calls.append("dismiss")
    }
}
