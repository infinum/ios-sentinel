//
//  AgentTokenStore.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation
import Security

/// Where the token agents need is kept, behind a protocol so tests don't touch the Keychain.
protocol AgentTokenStore: AnyObject {

    func loadToken() -> String?
    func saveToken(_ token: String)
}

/// The token in the Keychain, like the pairing keys.
final class AgentKeychainTokenStore: AgentTokenStore {

    private let service: String

    init(service: String = "com.infinum.sentinel.companion.agent") {
        self.service = service
    }

    func loadToken() -> String? {
        var query = query
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func saveToken(_ token: String) {
        let data = Data(token.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            status = SecItemAdd(item as CFDictionary, nil)
        }
        if status != errSecSuccess {
            NSLog("Sentinel Companion couldn't save the agent token: %d", status)
        }
    }

    func removeToken() {
        SecItemDelete(query as CFDictionary)
    }

    // No kSecAttrAccessible or data-protection keychain: that needs a signed, entitled binary and would break
    // `swift test`. The file-based keychain defaults to when-unlocked.
    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "token"
        ]
    }
}

/// The token in memory only, for tests.
final class AgentMemoryTokenStore: AgentTokenStore {

    private(set) var token: String?

    func loadToken() -> String? {
        token
    }

    func saveToken(_ token: String) {
        self.token = token
    }
}

#endif
