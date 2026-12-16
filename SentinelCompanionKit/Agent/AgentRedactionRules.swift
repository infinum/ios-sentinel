//
//  AgentRedactionRules.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation

/// The names whose values are masked in everything an AI agent receives. Names match without regard to case.
struct AgentRedactionRules: Codable, Equatable {

    /// Request and response headers.
    var headerNames: [String]
    /// Keys in JSON bodies at any depth, URL query items, form bodies, log metadata, and `key=value` or
    /// `"key": "value"` pairs in log message text.
    var keys: [String]

    static let defaults = AgentRedactionRules(
        headerNames: [
            "Authorization",
            "Proxy-Authorization",
            "Cookie",
            "Set-Cookie",
            "X-API-Key",
            "X-Auth-Token"
        ],
        keys: [
            "password",
            "passwd",
            "secret",
            "token",
            "access_token",
            "refresh_token",
            "id_token",
            "client_secret",
            "api_key",
            "apikey"
        ]
    )
}
