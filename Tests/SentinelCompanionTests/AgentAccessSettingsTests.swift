//
//  AgentAccessSettingsTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)
import Foundation
import Testing
@testable import SentinelCompanionKit

@MainActor
@Suite("Agent access settings")
struct AgentAccessSettingsTests {

    private let isolatedDefaults = IsolatedUserDefaults()

    @Test("Sharing starts off, with the default rules and a fresh token")
    func defaults() {
        let settings = makeSettings()

        #expect(settings.mode == .off)
        #expect(settings.rules == AgentRedactionRules.defaults)
        #expect(settings.token.count == 43)
        #expect(settings.token.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
    }

    @Test("The mode and the rules are kept")
    func persisted() {
        let settings = makeSettings()

        settings.mode = .selected
        settings.rules.keys.append("pin")

        let reloaded = makeSettings()
        #expect(reloaded.mode == .selected)
        #expect(reloaded.rules.keys.last == "pin")
    }

    @Test("Reset to Defaults brings back the default rules")
    func reset() {
        let settings = makeSettings()
        settings.rules = AgentRedactionRules(headerNames: [], keys: [])

        settings.resetRules()

        #expect(settings.rules == AgentRedactionRules.defaults)
        #expect(makeSettings().rules == AgentRedactionRules.defaults)
    }

    @Test("The token is kept in the store and read back")
    func tokenKept() {
        let store = AgentMemoryTokenStore()

        let first = makeSettings(tokenStore: store)
        let second = makeSettings(tokenStore: store)

        #expect(store.token == first.token)
        #expect(second.token == first.token)
    }

    @Test("Regenerating replaces the token in the store")
    func regenerate() {
        let store = AgentMemoryTokenStore()
        let settings = makeSettings(tokenStore: store)
        let old = settings.token

        settings.regenerateToken()

        #expect(settings.token != old)
        #expect(store.token == settings.token)
    }

    @Test("Each new token is different")
    func randomness() {
        let tokens = Set((0..<20).map { _ in AgentAccessSettings.makeToken() })

        #expect(tokens.count == 20)
    }

    @Test("The URL and the setup command name the port while the server listens")
    func setupCommand() {
        let settings = makeSettings()

        settings.serverStatus = .listening(port: 47654)

        #expect(settings.serverURL == "http://127.0.0.1:47654/mcp")
        #expect(
            settings.setupCommand
                == "claude mcp add --transport http sentinel http://127.0.0.1:47654/mcp --header \"Authorization: Bearer \(settings.token)\""
        )

        settings.serverStatus = .stopped

        #expect(settings.serverURL == nil)
        #expect(settings.setupCommand == nil)
    }

    @Test("The Keychain keeps the token")
    func keychain() {
        let store = AgentKeychainTokenStore(service: "com.infinum.sentinel.tests.\(UUID().uuidString)")
        defer { store.removeToken() }

        #expect(store.loadToken() == nil)

        store.saveToken("first")
        #expect(store.loadToken() == "first")

        store.saveToken("second")
        #expect(store.loadToken() == "second")
    }

    // MARK: - Helpers

    private func makeSettings(tokenStore: AgentTokenStore = AgentMemoryTokenStore()) -> AgentAccessSettings {
        AgentAccessSettings(defaults: isolatedDefaults.defaults, tokenStore: tokenStore)
    }
}
#endif
