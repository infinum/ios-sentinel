//
//  AgentAccessSettings.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Combine
import CryptoKit
import Foundation

/// What Sentinel Companion shares with AI agents through its MCP server, and the token they need.
///
/// The mode and the redaction rules are kept in user defaults, the token in the Keychain. The app's server
/// follows ``mode`` and reports back through ``serverStatus``.
@MainActor
public final class AgentAccessSettings: ObservableObject {

    public enum SharingMode: String, CaseIterable, Sendable {
        /// Nothing; the server isn't listening.
        case off
        /// Every captured request and log message.
        case all
        /// Only the requests and log messages marked as shared.
        case selected
    }

    public enum ServerStatus: Equatable, Sendable {
        case stopped
        case starting
        case listening(port: UInt16)
        case failed(String)
    }

    private enum Keys {
        static let mode = "com.infinum.sentinel.companion.agent.mode"
        static let rules = "com.infinum.sentinel.companion.agent.redaction"
    }

    @Published public var mode: SharingMode {
        didSet { defaults.set(mode.rawValue, forKey: Keys.mode) }
    }
    @Published public private(set) var token: String
    @Published var rules: AgentRedactionRules {
        didSet { saveRules() }
    }
    /// Set by the server the app runs.
    @Published public var serverStatus = ServerStatus.stopped

    private let defaults: UserDefaults
    private let tokenStore: AgentTokenStore

    /// The settings Sentinel Companion uses: user defaults and the Keychain.
    public convenience init() {
        self.init(defaults: .standard, tokenStore: AgentKeychainTokenStore())
    }

    init(defaults: UserDefaults, tokenStore: AgentTokenStore) {
        self.defaults = defaults
        self.tokenStore = tokenStore
        mode = defaults.string(forKey: Keys.mode).flatMap(SharingMode.init(rawValue:)) ?? .off
        rules = defaults.data(forKey: Keys.rules)
            .flatMap { try? JSONDecoder().decode(AgentRedactionRules.self, from: $0) }
            ?? AgentRedactionRules.defaults
        if let token = tokenStore.loadToken() {
            self.token = token
        } else {
            let token = Self.makeToken()
            tokenStore.saveToken(token)
            self.token = token
        }
    }
}

// MARK: - Server

public extension AgentAccessSettings {

    /// The address agents connect to, while the server listens.
    var serverURL: String? {
        guard case .listening(let port) = serverStatus else { return nil }
        return "http://127.0.0.1:\(port)/mcp"
    }

}

// MARK: - Token

public extension AgentAccessSettings {

    /// A new token. Clients using the old one are refused from their next request.
    func regenerateToken() {
        let token = Self.makeToken()
        tokenStore.saveToken(token)
        self.token = token
    }
}

// MARK: - Internal

extension AgentAccessSettings {

    /// Adds the server to Claude Code, while it listens.
    var setupCommand: String? {
        guard let serverURL else { return nil }
        return "claude mcp add --transport http sentinel \(serverURL) --header \"Authorization: Bearer \(token)\""
    }

    var redactor: AgentRedactor {
        AgentRedactor(rules: rules)
    }

    func resetRules() {
        rules = AgentRedactionRules.defaults
    }

    /// 32 random bytes, base64url without padding.
    static func makeToken() -> String {
        let bytes = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        return bytes.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func saveRules() {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        defaults.set(data, forKey: Keys.rules)
    }
}

#endif
