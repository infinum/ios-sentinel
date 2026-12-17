//
//  AgentRedactionRules.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation

/// The names whose values are masked in everything an AI agent receives.
///
/// Header names match without regard to case or the whitespace around them, and also as keys in free text, such
/// as `Authorization: Bearer …`. Keys are normalised on both sides, lowercased and without `_`, `-` or whitespace,
/// so `access_token` matches `accessToken`, `ACCESS-TOKEN` and `Access Token`. A rule of 5 characters or more
/// also matches keys that end with it (`token` matches `sessionToken`, not `tokenizer`); a shorter one, such as
/// `pin`, matches only the whole key. A header named like a key, such as `X-Refresh-Token`, is masked too.
struct AgentRedactionRules: Codable, Equatable {

    /// Request and response headers.
    var headerNames: [String]
    /// Keys in JSON bodies at any depth, URL query items and fragments (also inside brackets, as in
    /// `user[password]`), form bodies, log metadata, and pairs such as `key=value`, `key: value`,
    /// `"key": "value"` or `key => value`, XML elements and multipart parts in free text.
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
            "auth_token",
            "client_secret",
            "private_key",
            "api_key",
            "apikey",
            "pin",
            "otp",
            "cvv",
            "cvc",
            "ssn"
        ]
    )
}
