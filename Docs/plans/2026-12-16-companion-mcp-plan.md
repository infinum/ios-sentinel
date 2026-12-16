# Sentinel Companion: MCP Server Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sentinel Companion runs an MCP server on localhost, off until switched on and protected by a token, through which an AI agent reads the open device's captured requests and log messages and manages its API mocks; a toolbar menu picks what is shared (nothing, everything or marked entries), secrets are masked in everything the agent receives, and bodies are sent only when the agent asks for one.
**Architecture:** Everything that touches device data stays in `SentinelCompanionKit` (macOS 13, Swift 5 mode): `AgentRedactor` masks secrets, `AgentAccessSettings` keeps the mode, token and rules, `RemoteDevice` keeps sharing marks, and `CompanionAgentAccess` (`@MainActor`) is the only way out, returning redacted `Sendable` snapshots and sending mock changes through the same `RemoteAPIMockStore` the UI uses. The Companion app (now macOS 15, Swift 6) adds the official MCP Swift SDK in its Xcode project only: `AgentTools` registers 14 tools that call the facade, and `AgentServer` listens on `127.0.0.1` with `NWListener`, parses HTTP/1.1, checks the bearer token and hands each request to the SDK's `StatefulHTTPServerTransport` of its session, writing back plain or streamed responses.
**Tech Stack:** Swift 5.9 tools for the package (unchanged), Swift 6 language mode for the app, Xcode 26.2 or later, SwiftUI (macOS 13 in the kit, macOS 15 in the app), Network.framework, CryptoKit, Security, MCP Swift SDK `1.0.0` (`upToNextMajor`), Swift Testing.
---

**Design:** `Docs/plans/2026-12-16-companion-mcp-design.md`. Read it first; where this plan differs, the "Notes" section at the end says why.

## Rules for whoever runs this

- **Indentation:** 4 spaces in Swift, as the rest of the repository (`CLAUDE.md` › Conventions). `project.pbxproj` and the scheme keep the tabs and spaces they already use.
- **No type-inferred `.init(...)`**: always write the type name (`AgentRedactor(rules: ...)`, not `.init(rules: ...)`). Enum cases and static members (`.off`, `.standard`, `.readOnly`) are fine.
- **More than two arguments** in a call or a declaration: one per line, closing parenthesis on its own line. Two or fewer may stay on one line.
- **Comments** only where they explain something the code doesn't: a constraint, a workaround, a non-obvious decision. Doc comments (`///`) on types and on anything non-obvious. `// MARK: -` sections as in the surrounding files.
- **New Swift files** start with the Xcode header the other files use, line 3 being the target name (`SentinelCompanionKit`, `SentinelCompanionTests`, `SentinelCompanion` or `SentinelCompanionAppTests`):
  ```swift
  //
  //  FileName.swift
  //  TargetName
  //
  //  Created by Nikola Simunko on 16.12.2026..
  //
  ```
- **Access:** `SentinelCompanionKit` stays on macOS 13 and Swift 5 mode, and `Package.swift` doesn't change. New kit types the app uses are `public`; everything else is internal, or `package` when another target of the package needs it. Two factories exist only for the app's tests and are `@_spi(AgentTesting) public`.
- **The MCP SDK** is a dependency of `SentinelCompanion.xcodeproj` only, never of `Package.swift`.
- **Commits:** a short capitalised sentence like the history (`Follow new requests by scrolling the table itself, which ScrollViewReader can't reach`), no prefix such as `feat:`, no `Co-Authored-By` or any other AI attribution. Stage the exact paths each task lists, never `git add -A`. Never push.
- **Test commands** (from the repository root):
  - macOS unit tests: `swift test`. Baseline before Task 1: **336 tests pass, with 6 known issues**.
  - one suite: `swift test --filter <SuiteTypeName>` (only for suites that compile on macOS).
  - iOS unit tests: `xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,id=50505C5C-A130-4607-A225-E7E1D7F72D2F'`. `AgentRedactorTests` runs there too; every other new kit suite is macOS-only.
  - iOS package build: `xcodebuild -scheme Sentinel -destination 'generic/platform=iOS' build`
  - Companion build: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
  - Companion tests (from Task 8 on): `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS'`, narrowed with `-only-testing:SentinelCompanionAppTests/<SuiteTypeName>`.
  - iOS example: `xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-iOS -destination 'generic/platform=iOS Simulator' build`
  - macOS example: `xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-MacOS -destination 'platform=macOS' build`
- **Swift language mode of the app:** Swift 6 (`SWIFT_VERSION = 6.0`) from Task 8 on, for the app and its test target. The SDK is built for strict concurrency and its handlers are `@Sendable`; Swift 6 checks that the tools only carry `Sendable` snapshots from the `@MainActor` facade. The kit, compiled by SwiftPM with tools 5.9, stays in Swift 5 mode.
- **SDK API:** the signatures used below were read from the SDK sources at tag `1.0.0` (see Notes › "What was checked in the SDK"). If one doesn't compile, look the symbol up in the checked-out sources (`find ~/Library/Developer/Xcode/DerivedData -path '*SourcePackages/checkouts/swift-sdk/Sources/MCP*' -name '*.swift'`), adapt the call, and record it in Notes.

## File map

**Created**

| Path | Responsibility |
|---|---|
| `SentinelCompanionKit/Agent/AgentRedactionRules.swift` | The header names and keys to mask, with the defaults |
| `SentinelCompanionKit/Agent/AgentRedactor.swift` | Masks headers, URLs, bodies, metadata and free text |
| `SentinelCompanionKit/Agent/AgentTokenStore.swift` | Where the token is kept: the Keychain, or memory in tests |
| `SentinelCompanionKit/Agent/AgentAccessSettings.swift` | Public: mode, token, rules, the server's status, URL and setup command |
| `SentinelCompanionKit/Agent/AgentSnapshots.swift` | Public `Sendable` snapshots and queries the tools send and receive |
| `SentinelCompanionKit/Agent/AgentAccessError.swift` | Public: the failures, with the sentence the agent gets |
| `SentinelCompanionKit/Agent/CompanionAgentAccess.swift` | Public facade: device, requests, bodies, log messages |
| `SentinelCompanionKit/Agent/CompanionAgentAccess+Mocks.swift` | The facade's mock reads and changes |
| `SentinelCompanionKit/Agent/AgentMockValues.swift` | A mock's fields as values, the agent's changes applied and checked |
| `SentinelCompanionKit/Agent/MockLoopback.swift` | Plays the device for mock commands, for tests and the demo |
| `SentinelCompanionKit/Agent/AgentDemo.swift` | SPI: a demo device and in-memory settings for the app's tests |
| `SentinelCompanionKit/Agent/AgentMenu.swift` | The toolbar's Agent menu |
| `SentinelCompanionKit/Agent/RowSharing.swift` | The share column's checkbox and the rows' context menu |
| `SentinelCompanionKit/Agent/AgentAccessSettingsView.swift` | Public: the Agent Access settings pane |
| `Tests/SentinelCompanionTests/Support/IsolatedUserDefaults.swift` | Copy of the `SentinelTests` helper |
| `Tests/SentinelCompanionTests/AgentRedactorTests.swift` | Redaction |
| `Tests/SentinelCompanionTests/AgentAccessSettingsTests.swift` | Settings and token store |
| `Tests/SentinelCompanionTests/AgentSharingTests.swift` | Marks on the device |
| `Tests/SentinelCompanionTests/CompanionAgentAccessTests.swift` | The facade's reads |
| `Tests/SentinelCompanionTests/CompanionAgentMockTests.swift` | The facade's mock changes |
| `SentinelCompanion/Sources/MCP/AgentTools.swift` | The 14 tools, their schemas and argument parsing |
| `SentinelCompanion/Sources/MCP/AgentServer.swift` | Listener, HTTP/1.1, bearer check, sessions, responses |
| `SentinelCompanion/Tests/SDKSmokeTests.swift` | The SDK links and runs in memory |
| `SentinelCompanion/Tests/AgentToolsTests.swift` | Every tool end to end through `InMemoryTransport` |
| `SentinelCompanion/Tests/AgentHTTPTests.swift` | Parsing, the token check, response heads |
| `SentinelCompanion/Tests/AgentServerTests.swift` | The server over real sockets |

**Modified**

| Path | Change |
|---|---|
| `Sentinel/Classes/APIMocking/Internal/APIMock+Helpers.swift` | `validationError` becomes `package` |
| `SentinelCompanionKit/Internal/LiveBuffer.swift` | `add` and `setPaused` return the IDs they trimmed |
| `SentinelCompanionKit/Internal/RemoteDevice.swift` | Sharing marks, `mockCommandSink` |
| `SentinelCompanionKit/Internal/RemoteDeviceServer.swift` | `devices` settable inside the module |
| `SentinelCompanionKit/Internal/CompanionWindowModel.swift` | Opening another device drops the previous one's marks |
| `SentinelCompanionKit/Session/TimelineTable.swift`, `NetworkView.swift`, `SessionView.swift` | Share column, context menu, Agent menu |
| `SentinelCompanionKit/Logs/LogTable.swift`, `LogsView.swift` | Share column, context menu |
| `SentinelCompanionKit/SentinelCompanionView.swift` | `init(agentSettings:)` |
| `SentinelCompanion/Sources/SentinelCompanionApp.swift` | Settings object, Settings scene, the server |
| `SentinelCompanion/SentinelCompanion.xcodeproj/project.pbxproj` | macOS 15, Swift 6, MCP package, test target |
| `SentinelCompanion/SentinelCompanion.xcodeproj/xcshareddata/xcschemes/SentinelCompanion.xcscheme` | The test target in the Test action |
| `SentinelCompanion/SentinelCompanion.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` | The SDK and its dependencies, pinned by Xcode |
| `Tests/SentinelCompanionTests/CompanionTestSupport.swift` | `createdAt` on `RemoteNetworkEntry.sample` |
| `Tests/SentinelCompanionTests/LiveBufferTests.swift` | Trimmed IDs |
| `README.md`, `Sentinel/Documentation.docc/Articles/Setup.md`, `CHANGELOG.md`, `CLAUDE.md` | Docs |

**Not changed:** `Package.swift`, the root `Package.resolved`, `SentinelRemote/` (no protocol change, so `RemoteHandshake.protocolVersion` stays 2).

---

## Task 1: Redaction rules and the redactor

**Files:**
- Create: `SentinelCompanionKit/Agent/AgentRedactionRules.swift`, `SentinelCompanionKit/Agent/AgentRedactor.swift`
- Test: `Tests/SentinelCompanionTests/AgentRedactorTests.swift`

Both files are platform-neutral (no `#if os(macOS)`), so the tests also run on the iOS simulator.

- [ ] **Step 1: Write the failing tests**

`Tests/SentinelCompanionTests/AgentRedactorTests.swift`:

```swift
//
//  AgentRedactorTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import Testing
@testable import SentinelCompanionKit

@Suite("Agent redaction")
struct AgentRedactorTests {

    private let redactor = AgentRedactor(rules: AgentRedactionRules.defaults)

    @Test("Listed headers are masked whatever their case, and others are left alone")
    func headers() {
        let headers = redactor.headers([
            "cookie": "a=1",
            "X-Api-Key": "k",
            "Accept": "application/json"
        ])

        #expect(headers == [
            "cookie": "•••• (redacted, 3 characters)",
            "X-Api-Key": "•••• (redacted, 1 character)",
            "Accept": "application/json"
        ])
    }

    @Test("Authorization keeps its scheme")
    func scheme() {
        #expect(redactor.headers(["Authorization": "Bearer abc.def"]) == ["Authorization": "Bearer •••• (redacted, 7 characters)"])
        #expect(redactor.headers(["Proxy-Authorization": "opaque"]) == ["Proxy-Authorization": "•••• (redacted, 6 characters)"])
    }

    @Test("The mask counts characters, not bytes")
    func maskLength() {
        #expect(AgentRedactor.mask("é👍🏽") == "•••• (redacted, 2 characters)")
        #expect(AgentRedactor.mask("x") == "•••• (redacted, 1 character)")
    }

    @Test("JSON keys are masked at any depth and in any case, and the body stays valid JSON")
    func nestedJSON() throws {
        let body = #"{"user":{"Password":"hunter2","name":"Ana"},"sessions":[{"refresh_token":"r1"}]}"#

        let redacted = redactor.body(body)

        let object = try #require(JSONSerialization.jsonObject(with: Data(redacted.utf8)) as? [String: Any])
        let user = try #require(object["user"] as? [String: Any])
        let sessions = try #require(object["sessions"] as? [[String: Any]])
        #expect(user["Password"] as? String == "•••• (redacted, 7 characters)")
        #expect(user["name"] as? String == "Ana")
        #expect(sessions.first?["refresh_token"] as? String == "•••• (redacted, 2 characters)")
        #expect(redacted.contains("\n"))
    }

    @Test("A secret that isn't a string is masked as one")
    func nonStringSecret() throws {
        let redacted = redactor.body(#"{"token":{"value":42},"apikey":12345}"#)

        let object = try #require(JSONSerialization.jsonObject(with: Data(redacted.utf8)) as? [String: Any])
        #expect(object["token"] as? String == "•••• (redacted, 12 characters)")
        #expect(object["apikey"] as? String == "•••• (redacted, 5 characters)")
    }

    @Test("A body that isn't valid JSON is masked as text")
    func invalidJSON() {
        let body = #"{"password": "hunter2", "name": "Ana""#

        #expect(redactor.body(body) == #"{"password": "•••• (redacted, 7 characters)", "name": "Ana""#)
    }

    @Test("Query items are masked in URLs, and a key has to start a word")
    func query() {
        #expect(
            redactor.url("https://example.com/a?token=abc&page=2&mytoken=x")
                == "https://example.com/a?token=•••• (redacted, 3 characters)&page=2&mytoken=x"
        )
        #expect(redactor.url("https://example.com/token=abc") == "https://example.com/token=abc")
    }

    @Test("Form bodies are masked by key")
    func form() {
        #expect(redactor.body("username=ana&password=hunter2") == "username=ana&password=•••• (redacted, 7 characters)")
    }

    @Test("Metadata is masked by key, and its values as text")
    func metadata() {
        let metadata = redactor.metadata([
            "Token": "abc",
            "request": "GET /a?api_key=k1",
            "screen": "Home"
        ])

        #expect(metadata == [
            "Token": "•••• (redacted, 3 characters)",
            "request": "GET /a?api_key=•••• (redacted, 2 characters)",
            "screen": "Home"
        ])
    }

    @Test("Log text is masked only in key=value and \"key\": \"value\" pairs")
    func logText() {
        let text = #"Signed in with password=hunter2, got {"access_token": "abc"}; the token was fresh"#

        #expect(
            redactor.text(text)
                == #"Signed in with password=•••• (redacted, 7 characters), got {"access_token": "•••• (redacted, 3 characters)"}; the token was fresh"#
        )
    }

    @Test("Empty rules mask nothing")
    func emptyRules() {
        let redactor = AgentRedactor(rules: AgentRedactionRules(headerNames: [], keys: []))

        #expect(redactor.headers(["Authorization": "Bearer a"]) == ["Authorization": "Bearer a"])
        #expect(redactor.text("token=abc") == "token=abc")
        #expect(redactor.body(#"{"token":"abc"}"#).contains("abc"))
    }

    @Test("A masked value is recognised")
    func containsMask() {
        #expect(AgentRedactor.containsMask("Bearer •••• (redacted, 12 characters)"))
        #expect(!AgentRedactor.containsMask("Bearer abc"))
    }
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `swift test --filter AgentRedactorTests`
Expected: the build fails with `cannot find 'AgentRedactor' in scope`.

- [ ] **Step 3: Write the rules**

`SentinelCompanionKit/Agent/AgentRedactionRules.swift`:

```swift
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
```

- [ ] **Step 4: Write the redactor**

`SentinelCompanionKit/Agent/AgentRedactor.swift`:

```swift
//
//  AgentRedactor.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation

/// Masks secrets in what an AI agent receives, by name: header names, and keys in JSON bodies, query items,
/// form bodies, log metadata and `key=value` or `"key": "value"` pairs in free text.
///
/// A masked value says how long it was, `•••• (redacted, 412 characters)`, so an agent can tell an empty token
/// from a real one. `Authorization` and `Proxy-Authorization` keep their scheme.
struct AgentRedactor {

    static let marker = "••••"

    /// Headers whose value starts with a scheme worth keeping, such as `Bearer`.
    private static let schemeHeaders: Set<String> = ["authorization", "proxy-authorization"]

    private let headerNames: Set<String>
    private let keys: Set<String>
    /// `key=value` first, then `"key": "value"`; none when there are no keys.
    private let textPatterns: [NSRegularExpression]

    init(rules: AgentRedactionRules) {
        headerNames = Set(rules.headerNames.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        let keys = rules.keys
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
        self.keys = Set(keys)
        textPatterns = Self.makeTextPatterns(keys: keys)
    }

    static func mask(_ value: String) -> String {
        let count = value.count
        return "\(marker) (redacted, \(count) \(count == 1 ? "character" : "characters"))"
    }

    /// Whether `text` holds a masked value, which mustn't be written back as if it were the real one.
    static func containsMask(_ text: String) -> Bool {
        text.contains("\(marker) (redacted, ")
    }
}

// MARK: - Headers

extension AgentRedactor {

    func headers(_ headers: [String: String]) -> [String: String] {
        var redacted = headers
        for (name, value) in headers where headerNames.contains(name.lowercased()) {
            redacted[name] = headerValue(value, name: name)
        }
        return redacted
    }

    private func headerValue(_ value: String, name: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard Self.schemeHeaders.contains(name.lowercased()), let space = trimmed.firstIndex(of: " ") else {
            return Self.mask(value)
        }
        let credentials = trimmed[trimmed.index(after: space)...].trimmingCharacters(in: .whitespaces)
        return "\(trimmed[..<space]) \(Self.mask(credentials))"
    }
}

// MARK: - Text

extension AgentRedactor {

    /// The URL with the values of matching query items masked; the rest stays as it was sent.
    func url(_ url: String) -> String {
        guard let queryStart = url.firstIndex(of: "?") else { return url }
        let query = String(url[url.index(after: queryStart)...])
        return String(url[...queryStart]) + text(query)
    }

    /// Free text, such as a log message: only `key=value` and `"key": "value"` pairs are masked.
    func text(_ text: String) -> String {
        var result = text
        for pattern in textPatterns {
            let matches = pattern.matches(in: result, range: NSRange(result.startIndex..., in: result))
            // From the end, so the ranges of earlier matches stay valid.
            for match in matches.reversed() {
                guard let range = Range(match.range(at: 2), in: result) else { continue }
                result.replaceSubrange(range, with: Self.mask(String(result[range])))
            }
        }
        return result
    }

    func metadata(_ metadata: [String: String]) -> [String: String] {
        var redacted: [String: String] = [:]
        for (key, value) in metadata {
            redacted[key] = keys.contains(key.lowercased()) ? Self.mask(value) : text(value)
        }
        return redacted
    }

    private static func makeTextPatterns(keys: [String]) -> [NSRegularExpression] {
        guard !keys.isEmpty else { return [] }
        // Longest first, so `access_token` is tried before `token`.
        let alternatives = keys
            .sorted { $0.count > $1.count }
            .map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: "|")
        let sources = [
            // The key has to start a word, so `token` doesn't match in `mytoken=`.
            #"(?<![A-Za-z0-9_])(\#(alternatives))=([^&\s,;"']+)"#,
            #""(\#(alternatives))"\s*:\s*"((?:[^"\\]|\\.)*)""#
        ]
        return sources.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }
}

// MARK: - Bodies

extension AgentRedactor {

    /// A body with secrets masked: JSON by key at any depth, pretty-printed and still valid JSON; anything
    /// else, including JSON the device cut off, as text.
    func body(_ body: String) -> String {
        guard let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let output = try? JSONSerialization.data(
                  withJSONObject: json(object),
                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              )
        else { return text(body) }
        return String(decoding: output, as: UTF8.self)
    }

    private func json(_ value: Any) -> Any {
        switch value {
        case let object as [String: Any]:
            var redacted: [String: Any] = [:]
            for (key, child) in object {
                redacted[key] = keys.contains(key.lowercased()) ? Self.mask(Self.jsonText(child)) : json(child)
            }
            return redacted
        case let array as [Any]:
            return array.map(json)
        case let string as String:
            return text(string)
        default:
            return value
        }
    }

    /// A JSON value as the text it stands for: a string as it is, anything else as JSON.
    private static func jsonText(_ value: Any) -> String {
        if let string = value as? String {
            return string
        }
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]) else {
            return "\(value)"
        }
        return String(decoding: data, as: UTF8.self)
    }
}
```

- [ ] **Step 5: Run the tests**

Run: `swift test --filter AgentRedactorTests`
Expected: 12 tests pass.

Run: `swift test`
Expected: all pass (348 tests, 6 known issues).

- [ ] **Step 6: Commit**

```bash
git add SentinelCompanionKit/Agent/AgentRedactionRules.swift SentinelCompanionKit/Agent/AgentRedactor.swift Tests/SentinelCompanionTests/AgentRedactorTests.swift
git commit -m "Mask secrets by header name and key for what Sentinel Companion shares with AI agents"
```

---

## Task 2: Agent access settings and the token store

**Files:**
- Create: `SentinelCompanionKit/Agent/AgentTokenStore.swift`, `SentinelCompanionKit/Agent/AgentAccessSettings.swift`, `Tests/SentinelCompanionTests/Support/IsolatedUserDefaults.swift`
- Test: `Tests/SentinelCompanionTests/AgentAccessSettingsTests.swift`

- [ ] **Step 1: Copy the defaults helper**

`Tests/SentinelCompanionTests/Support/IsolatedUserDefaults.swift`:

```swift
//
//  IsolatedUserDefaults.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation

/// A throwaway `UserDefaults` suite, so tests running in parallel never share keys. The suite is removed when
/// the instance is deallocated. A copy of the one in `SentinelTests`, as test targets can't share sources.
final class IsolatedUserDefaults {

    let suiteName = "com.infinum.sentinel.tests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: suiteName)!
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }
}
```

- [ ] **Step 2: Write the failing tests**

`Tests/SentinelCompanionTests/AgentAccessSettingsTests.swift`:

```swift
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
```

- [ ] **Step 3: Run the tests to see them fail**

Run: `swift test --filter AgentAccessSettingsTests`
Expected: the build fails with `cannot find 'AgentAccessSettings' in scope`.

- [ ] **Step 4: Write the token store**

`SentinelCompanionKit/Agent/AgentTokenStore.swift`:

```swift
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
        removeToken()
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess {
            NSLog("Sentinel Companion couldn't save the agent token: %d", status)
        }
    }

    func removeToken() {
        SecItemDelete(query as CFDictionary)
    }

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
```

- [ ] **Step 5: Write the settings**

`SentinelCompanionKit/Agent/AgentAccessSettings.swift`:

```swift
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
```

- [ ] **Step 6: Run the tests**

Run: `swift test --filter AgentAccessSettingsTests`
Expected: 8 tests pass.

Run: `swift test`
Expected: all pass (356 tests, 6 known issues).

- [ ] **Step 7: Commit**

```bash
git add SentinelCompanionKit/Agent/AgentTokenStore.swift SentinelCompanionKit/Agent/AgentAccessSettings.swift Tests/SentinelCompanionTests/Support/IsolatedUserDefaults.swift Tests/SentinelCompanionTests/AgentAccessSettingsTests.swift
git commit -m "Keep the agent sharing mode, token and redaction rules for Sentinel Companion"
```

---

## Task 3: Sharing marks on the device

**Files:**
- Modify: `SentinelCompanionKit/Internal/LiveBuffer.swift`, `SentinelCompanionKit/Internal/RemoteDevice.swift`, `SentinelCompanionKit/Internal/RemoteDeviceServer.swift`, `SentinelCompanionKit/Internal/CompanionWindowModel.swift`
- Test: `Tests/SentinelCompanionTests/LiveBufferTests.swift`, `Tests/SentinelCompanionTests/AgentSharingTests.swift` (new)

A mark lives as long as its entry, so the buffer has to say what it trims. `RemoteDevice` also gets `mockCommandSink`, which Task 5 uses to stand in for a device in tests.

- [ ] **Step 1: Write the failing tests**

Add to `Tests/SentinelCompanionTests/LiveBufferTests.swift`, after `trimmedComesBack()`:

```swift
    @Test("Trimming says which items it dropped, also while paused and on resuming")
    func trimmedIDs() {
        var buffer = LiveBuffer<RemoteLogMessage>(maximumCount: 2)
        let first = RemoteLogMessage.sample(text: "First")
        let second = RemoteLogMessage.sample(text: "Second")
        let third = RemoteLogMessage.sample(text: "Third")
        buffer.add(first)
        buffer.add(second)

        buffer.setPaused(true)
        #expect(buffer.add(third).isEmpty)
        #expect(buffer.add(RemoteLogMessage.sample(text: "Fourth")).isEmpty)
        #expect(buffer.add(RemoteLogMessage.sample(text: "Fifth")) == [third.id])

        #expect(buffer.setPaused(false) == [first.id, second.id])
    }
```

`Tests/SentinelCompanionTests/AgentSharingTests.swift`:

```swift
//
//  AgentSharingTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)
import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit
@testable import SentinelRemote

@Suite("Sharing with agents")
struct AgentSharingTests {

    @Test("Requests and messages are marked and unmarked apart")
    func marks() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample()
        let message = RemoteLogMessage.sample()
        device.handle(.networkEntry(entry))
        device.handle(.logMessage(message))

        device.setShared(true, requests: [entry.id])
        device.setShared(true, messages: [message.id])

        #expect(device.sharedRequestIDs == [entry.id])
        #expect(device.sharedMessageIDs == [message.id])

        device.setShared(false, requests: [entry.id])

        #expect(device.sharedRequestIDs.isEmpty)
        #expect(device.sharedMessageIDs == [message.id])
    }

    @Test("Clearing a view drops its own marks only")
    func clearing() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample()
        let message = RemoteLogMessage.sample()
        device.handle(.networkEntry(entry))
        device.handle(.logMessage(message))
        device.setShared(true, requests: [entry.id])
        device.setShared(true, messages: [message.id])

        device.clearTimeline()

        #expect(device.sharedRequestIDs.isEmpty)
        #expect(device.sharedMessageIDs == [message.id])

        device.clearLogs()

        #expect(device.sharedMessageIDs.isEmpty)
    }

    @Test("A request the cap trims off loses its mark")
    func trimmed() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteNetworkEntry.sample()
        device.handle(.networkEntry(first))
        device.setShared(true, requests: [first.id])

        for _ in 0..<RemoteDevice.maximumTimelineCount {
            device.handle(.networkEntry(RemoteNetworkEntry.sample()))
        }

        #expect(device.sharedRequestIDs.isEmpty)
    }

    @Test("A message trimmed off on resuming loses its mark")
    func trimmedOnResume() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteLogMessage.sample()
        device.handle(.logMessage(first))
        device.setShared(true, messages: [first.id])
        device.setPaused(true)

        for _ in 0..<RemoteDevice.maximumLogCount {
            device.handle(.logMessage(RemoteLogMessage.sample()))
        }
        #expect(device.sharedMessageIDs == [first.id])

        device.setPaused(false)

        #expect(device.sharedMessageIDs.isEmpty)
    }

    @Test("Share All Visible marks the requests the filters show")
    func shareVisibleRequests() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let failed = RemoteNetworkEntry.sample(statusCode: 500)
        let succeeded = RemoteNetworkEntry.sample()
        device.handle(.networkEntry(failed))
        device.handle(.networkEntry(succeeded))
        var filter = TimelineFilter()
        filter.showsErrorsOnly = true

        device.shareVisibleRequests(matching: filter)

        #expect(device.sharedRequestIDs == [failed.id])
    }

    @Test("Share All Visible marks the messages the filters show")
    func shareVisibleMessages() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let warning = RemoteLogMessage.sample(level: .warning)
        let info = RemoteLogMessage.sample(level: .info)
        device.handle(.logMessage(warning))
        device.handle(.logMessage(info))
        var filter = LogFilter()
        filter.threshold = .warning

        device.shareVisibleMessages(matching: filter)

        #expect(device.sharedMessageIDs == [warning.id])
    }

    @Test("Opening another device stops sharing what the previous one marked")
    func switchingDevice() {
        let server = RemoteDeviceServer(
            macID: RemoteLoopback.macID,
            macName: "Test Mac",
            keyStore: InMemoryPairingKeyStore()
        )
        let first = RemoteDevice(info: RemoteLoopback.device)
        let second = RemoteDevice(
            info: RemoteDeviceInfo(
                id: "other-device",
                deviceName: "Other iPhone",
                systemVersion: "iOS 26.0",
                appName: "Other App",
                bundleID: "com.infinum.other",
                appVersion: "1.0"
            )
        )
        server.devices = [first, second]
        let model = CompanionWindowModel(server: server)
        let entry = RemoteNetworkEntry.sample()
        model.open(first)
        first.handle(.networkEntry(entry))
        first.setShared(true, requests: [entry.id])

        model.open(second)

        #expect(first.sharedRequestIDs.isEmpty)
    }
}
#endif
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `swift test --filter AgentSharingTests`
Expected: the build fails with `value of type 'RemoteDevice' has no member 'setShared'` (and the same for the other new members).

- [ ] **Step 3: Let the buffer say what it trims**

In `SentinelCompanionKit/Internal/LiveBuffer.swift`, replace `add(_:)` and `setPaused(_:)` with:

```swift
    /// Adds or replaces the item, and returns the IDs of the items trimmed off to stay within the cap.
    @discardableResult
    mutating func add(_ item: Item) -> [Item.ID] {
        if ids.contains(item.id) {
            if let index = items.lastIndex(where: { $0.id == item.id }) {
                items[index] = item
            } else if let index = pendingItems.lastIndex(where: { $0.id == item.id }) {
                pendingItems[index] = item
            }
            return []
        }
        ids.insert(item.id)
        let trimmed: [Item.ID]
        if isPaused {
            pendingItems.append(item)
            trimmed = Self.trim(&pendingItems, to: maximumCount)
        } else {
            items.append(item)
            trimmed = Self.trim(&items, to: maximumCount)
        }
        for id in trimmed {
            ids.remove(id)
        }
        return trimmed
    }

    /// Resuming adds the waiting items; returns the IDs of the items that trimmed off.
    @discardableResult
    mutating func setPaused(_ isPaused: Bool) -> [Item.ID] {
        self.isPaused = isPaused
        guard !isPaused else { return [] }
        items.append(contentsOf: pendingItems)
        pendingItems = []
        let trimmed = Self.trim(&items, to: maximumCount)
        for id in trimmed {
            ids.remove(id)
        }
        return trimmed
    }
```

- [ ] **Step 4: Keep the marks on the device**

Replace `SentinelCompanionKit/Internal/RemoteDevice.swift` with:

```swift
//
//  RemoteDevice.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 13.10.2026..
//

#if os(macOS)

import Foundation
import Sentinel
import SentinelRemote

/// An app on a device, as Sentinel Companion sees it. Used from the main thread.
final class RemoteDevice: ObservableObject, Identifiable {

    enum State: Equatable {
        /// A new pairing, waiting for the user to compare the code with the one on the device.
        case pairing(code: String)
        case connected
        /// `canReconnect` is `false` when the device won't try again, as after the pairing was turned down.
        case disconnected(String, canReconnect: Bool)
    }

    /// The Mac keeps this many requests per device, dropping the oldest.
    static let maximumTimelineCount = 2000
    /// Apps log messages faster than they make requests, so more of them are kept.
    static let maximumLogCount = 5000

    let id: String
    @Published private(set) var info: RemoteDeviceInfo
    @Published private(set) var state = State.disconnected("Not connected yet.", canReconnect: true)
    /// The requests the app made, oldest first.
    @Published private(set) var timeline = LiveBuffer<TimelineItem>(maximumCount: RemoteDevice.maximumTimelineCount)
    /// The messages the app logged, oldest first.
    @Published private(set) var logs = LiveBuffer<RemoteLogMessage>(maximumCount: RemoteDevice.maximumLogCount)
    /// Requests and messages the device left out because the connection fell behind.
    @Published private(set) var droppedEventCount = 0
    /// The hosts of the requests since the timeline was last cleared, lowercased, for the host filter.
    @Published private(set) var hosts: Set<String> = []
    /// Requests marked to share with AI agents in the Selected mode. A mark lives as long as its request.
    @Published private(set) var sharedRequestIDs: Set<UUID> = []
    /// Log messages marked to share with AI agents in the Selected mode.
    @Published private(set) var sharedMessageIDs: Set<UUID> = []
    /// Takes mock commands in place of the connection, for tests and the demo device the app's tests use.
    var mockCommandSink: ((RemoteMockCommand) -> Void)?
    private(set) lazy var mockStore = RemoteAPIMockStore { [weak self] command in
        self?.send(command)
    }

    private var connection: RemoteConnection?

    // MARK: - Lifecycle

    init(info: RemoteDeviceInfo) {
        id = info.id
        self.info = info
    }

    func update(_ info: RemoteDeviceInfo) {
        if self.info != info {
            self.info = info
        }
    }
}

// MARK: - Connection

extension RemoteDevice {

    func attach(_ connection: RemoteConnection, state: State) {
        // The device came back before the Mac noticed its old connection was gone.
        if let current = self.connection, current !== connection {
            current.cancel()
        }
        self.connection = connection
        self.state = state
        mockStore.isEditable = state == .connected
    }

    func isAttached(to connection: RemoteConnection) -> Bool {
        self.connection === connection
    }

    func detach(reason: RemoteConnection.CloseReason) {
        connection = nil
        state = .disconnected(reason.message, canReconnect: reason.allowsReconnect)
        mockStore.isEditable = false
    }

    func allowPairing() {
        connection?.confirmPairing()
    }

    func rejectPairing() {
        connection?.rejectPairing()
    }

    func handle(_ message: RemoteMessage) {
        switch message {
        case .mocks(let mocks):
            mockStore.apply(mocks)
        case .mockSwitches(let switches):
            mockStore.apply(switches)
        case .networkEntry(let entry):
            record(entry)
        case .logMessage(let message):
            // A reconnecting device sends its kept messages again, with the same IDs, so they replace rather
            // than repeat.
            forgetShared(messages: logs.add(message))
        case .droppedEvents(let count):
            droppedEventCount += count
        default:
            break
        }
    }

    /// Empties the Network view. The left-out count goes with it, as the banner is shown in both views.
    func clearTimeline() {
        timeline.clear()
        droppedEventCount = 0
        hosts = []
        sharedRequestIDs = []
    }

    /// Empties the Logs view, and the left-out count like ``clearTimeline()``.
    func clearLogs() {
        logs.clear()
        droppedEventCount = 0
        sharedMessageIDs = []
    }

    var isPaused: Bool {
        timeline.isPaused
    }

    /// Pauses both views, as the device keeps sending to both.
    func setPaused(_ isPaused: Bool) {
        forgetShared(requests: timeline.setPaused(isPaused))
        forgetShared(messages: logs.setPaused(isPaused))
    }
}

// MARK: - Sharing with agents

extension RemoteDevice {

    func setShared(_ isShared: Bool, requests ids: Set<UUID>) {
        if isShared {
            sharedRequestIDs.formUnion(ids)
        } else {
            sharedRequestIDs.subtract(ids)
        }
    }

    func setShared(_ isShared: Bool, messages ids: Set<UUID>) {
        if isShared {
            sharedMessageIDs.formUnion(ids)
        } else {
            sharedMessageIDs.subtract(ids)
        }
    }

    /// *Share All Visible* in the Network view: the requests the filters show.
    func shareVisibleRequests(matching filter: TimelineFilter) {
        setShared(true, requests: Set(timeline.items.filter(filter.matches).map(\.id)))
    }

    /// *Share All Visible* in the Logs view: the messages the filters show.
    func shareVisibleMessages(matching filter: LogFilter) {
        setShared(true, messages: Set(logs.items.filter(filter.matches).map(\.id)))
    }

    /// Drops every mark, as when another device is opened.
    func clearSharing() {
        sharedRequestIDs = []
        sharedMessageIDs = []
    }
}

// MARK: - Helpers

private extension RemoteDevice {

    /// A device that reconnects sends its kept requests again; the buffer replaces them rather than listing
    /// them twice.
    func record(_ entry: RemoteNetworkEntry) {
        forgetShared(requests: timeline.add(TimelineItem.request(entry)))
        if let host = URLComponents(string: entry.url)?.host?.lowercased(), !hosts.contains(host) {
            hosts.insert(host)
        }
    }

    func send(_ command: RemoteMockCommand) {
        if let mockCommandSink {
            mockCommandSink(command)
        } else {
            connection?.send(RemoteMessage.mockCommand(command))
        }
    }

    /// Drops the marks of entries the buffer trimmed off. Most trims touch no mark, which doesn't publish.
    func forgetShared(requests ids: [UUID]) {
        guard !sharedRequestIDs.isDisjoint(with: ids) else { return }
        sharedRequestIDs.subtract(ids)
    }

    func forgetShared(messages ids: [UUID]) {
        guard !sharedMessageIDs.isDisjoint(with: ids) else { return }
        sharedMessageIDs.subtract(ids)
    }
}

#endif
```

- [ ] **Step 5: Let tests set the server's devices**

In `SentinelCompanionKit/Internal/RemoteDeviceServer.swift`, replace

```swift
    /// Every device that connected since launch, in the order they first did.
    @Published private(set) var devices: [RemoteDevice] = []
```

with

```swift
    /// Every device that connected since launch, in the order they first did. Only the server adds to it;
    /// tests set it to open devices without connecting them.
    @Published var devices: [RemoteDevice] = []
```

- [ ] **Step 6: Drop the marks when another device is opened**

In `SentinelCompanionKit/Internal/CompanionWindowModel.swift`, replace `open(_:)` with:

```swift
    func open(_ device: RemoteDevice) {
        // Marks are for the device being looked at; agents stop seeing what was marked on another one.
        if let current = openDevice, current !== device {
            current.clearSharing()
        }
        openDeviceID = device.id
        isChoosingDevice = false
        hasOpenedDevice = true
    }
```

- [ ] **Step 7: Run the tests**

Run: `swift test --filter AgentSharingTests`
Expected: 7 tests pass.

Run: `swift test`
Expected: all pass (364 tests, 6 known issues).

- [ ] **Step 8: Commit**

```bash
git add SentinelCompanionKit/Internal/LiveBuffer.swift SentinelCompanionKit/Internal/RemoteDevice.swift SentinelCompanionKit/Internal/RemoteDeviceServer.swift SentinelCompanionKit/Internal/CompanionWindowModel.swift Tests/SentinelCompanionTests/LiveBufferTests.swift Tests/SentinelCompanionTests/AgentSharingTests.swift
git commit -m "Mark requests and log messages to share with AI agents, for as long as they're kept"
```

---

## Task 4: Snapshots and the facade's reads

**Files:**
- Create: `SentinelCompanionKit/Agent/AgentSnapshots.swift`, `SentinelCompanionKit/Agent/AgentAccessError.swift`, `SentinelCompanionKit/Agent/CompanionAgentAccess.swift`
- Modify: `Tests/SentinelCompanionTests/CompanionTestSupport.swift`
- Test: `Tests/SentinelCompanionTests/CompanionAgentAccessTests.swift`

The facade is the only way from the device's data to an agent. Every list and detail goes through the sharing mode and the redactor here, and no method but `requestBody(id:part:maxBytes:)` returns a body.

- [ ] **Step 1: Let samples take a time**

In `Tests/SentinelCompanionTests/CompanionTestSupport.swift`, change `RemoteNetworkEntry.sample` to take the time it was made:

```swift
    /// A finished `GET` that answered 200, unless told otherwise.
    static func sample(
        createdAt: Date = Date(),
        method: String = "GET",
        url: String = "https://api.example.com/v1/users",
        requestHeaders: [String: String] = [:],
        requestBody: Data? = nil,
        statusCode: Int? = 200,
        responseHeaders: [String: String] = [:],
        responseBody: Data? = nil,
        errorDescription: String? = nil,
        isMocked: Bool = false,
        isCompleted: Bool = true
    ) -> RemoteNetworkEntry {
        RemoteNetworkEntry(
            id: UUID(),
            createdAt: createdAt,
            method: method,
            url: url,
            requestHeaders: requestHeaders,
            requestBody: requestBody.map(RemoteNetworkEntry.Body.init(data:)),
            statusCode: isCompleted ? statusCode : nil,
            responseHeaders: responseHeaders,
            responseBody: responseBody.map(RemoteNetworkEntry.Body.init(data:)),
            errorDescription: errorDescription,
            duration: isCompleted ? 0.2 : nil,
            isMocked: isMocked
        )
    }
```

- [ ] **Step 2: Write the failing tests**

`Tests/SentinelCompanionTests/CompanionAgentAccessTests.swift`:

```swift
//
//  CompanionAgentAccessTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)
import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit
@testable import SentinelRemote

@MainActor
@Suite("Agent access: reading")
struct CompanionAgentAccessTests {

    private let isolatedDefaults = IsolatedUserDefaults()

    // MARK: - Modes

    @Test("Nothing is shared while sharing is off")
    func off() {
        let access = makeAccess(.off, RemoteDevice(info: RemoteLoopback.device))

        #expect(throws: AgentAccessError.sharingOff) {
            try access.device()
        }
    }

    @Test("Without an open device, the tools say so")
    func noDevice() {
        let access = CompanionAgentAccess(settings: makeSettings(.all)) { nil }

        #expect(throws: AgentAccessError.noDevice) {
            try access.requests(AgentRequestQuery())
        }
    }

    @Test("All shares every request, newest first, also those waiting while paused")
    func all() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteNetworkEntry.sample(url: "https://api.example.com/first")
        let second = RemoteNetworkEntry.sample(url: "https://api.example.com/second")
        let waiting = RemoteNetworkEntry.sample(url: "https://api.example.com/waiting")
        device.handle(.networkEntry(first))
        device.handle(.networkEntry(second))
        device.setPaused(true)
        device.handle(.networkEntry(waiting))

        let page = try makeAccess(.all, device).requests(AgentRequestQuery())

        #expect(page.items.map(\.id) == [waiting, second, first].map(\.id.uuidString))
        #expect(page.more == 0)
    }

    @Test("Selected shares only marked entries, and an unmarked entry reads like a missing one")
    func selected() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let shared = RemoteNetworkEntry.sample()
        let hidden = RemoteNetworkEntry.sample()
        let message = RemoteLogMessage.sample()
        device.handle(.networkEntry(shared))
        device.handle(.networkEntry(hidden))
        device.handle(.logMessage(message))
        device.setShared(true, requests: [shared.id])
        let access = makeAccess(.selected, device)
        let missing = UUID().uuidString

        #expect(try access.requests(AgentRequestQuery()).items.map(\.id) == [shared.id.uuidString])
        #expect(throws: AgentAccessError.requestNotShared(hidden.id.uuidString)) {
            try access.request(id: hidden.id.uuidString)
        }
        #expect(throws: AgentAccessError.requestNotShared(missing)) {
            try access.request(id: missing)
        }
        #expect(throws: AgentAccessError.messageNotShared(message.id.uuidString)) {
            try access.logMessage(id: message.id.uuidString)
        }
        #expect(AgentAccessError.requestNotShared(missing).message == "Request \(missing) isn't shared.")
    }

    // MARK: - Requests

    @Test("A list stops at the limit and says how many more match")
    func limit() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        for _ in 0..<210 {
            device.handle(.networkEntry(RemoteNetworkEntry.sample()))
        }
        let access = makeAccess(.all, device)
        var query = AgentRequestQuery()

        let page = try access.requests(query)
        #expect(page.items.count == 50)
        #expect(page.more == 160)

        query.limit = 500
        let longest = try access.requests(query)
        #expect(longest.items.count == 200)
        #expect(longest.more == 10)

        query.limit = 0
        #expect(throws: AgentAccessError.invalidArgument("limit", "Expected a number from 1 to 200.")) {
            try access.requests(query)
        }
    }

    @Test("Requests filter by method, host, path, status, errors and mocks")
    func filters() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let get = RemoteNetworkEntry.sample(url: "https://api.example.com/v1/users?page=2")
        let post = RemoteNetworkEntry.sample(
            method: "POST",
            url: "https://auth.example.com/login",
            statusCode: 401
        )
        let failed = RemoteNetworkEntry.sample(
            url: "https://api.example.com/v1/orders",
            statusCode: nil,
            errorDescription: "The Internet connection appears to be offline."
        )
        let mocked = RemoteNetworkEntry.sample(
            url: "https://api.example.com/v1/products",
            responseHeaders: ["X-Sentinel-Mock": "Products"],
            isMocked: true
        )
        for entry in [get, post, failed, mocked] {
            device.handle(.networkEntry(entry))
        }
        let access = makeAccess(.all, device)
        func ids(_ configure: (inout AgentRequestQuery) -> Void) throws -> [UUID] {
            var query = AgentRequestQuery()
            configure(&query)
            return try access.requests(query).items.compactMap { UUID(uuidString: $0.id) }
        }

        #expect(try ids { $0.method = "post" } == [post.id])
        #expect(try ids { $0.host = "AUTH.example.com" } == [post.id])
        #expect(try ids { $0.pathContains = "/v1/" } == [mocked.id, failed.id, get.id])
        #expect(try ids { $0.status = "401" } == [post.id])
        #expect(try ids { $0.status = "400-499" } == [post.id])
        #expect(try ids { $0.errorsOnly = true } == [failed.id, post.id])
        #expect(try ids { $0.mockedOnly = true } == [mocked.id])
        #expect(try ids { $0.search = "ORDERS" } == [failed.id])
        #expect(throws: AgentAccessError.invalidArgument("status", "Expected a status code such as 404 or a range such as 400-499.")) {
            try ids { $0.status = "4xx" }
        }
    }

    @Test("Search looks at the method and the masked URL, never at bodies")
    func searchSkipsBodiesAndSecrets() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample(
            url: "https://api.example.com/search?token=abc123",
            responseBody: Data("needle".utf8)
        )
        device.handle(.networkEntry(entry))
        let access = makeAccess(.all, device)
        var query = AgentRequestQuery()

        query.search = "needle"
        #expect(try access.requests(query).items.isEmpty)
        query.search = "abc123"
        #expect(try access.requests(query).items.isEmpty)
        query.search = "search"
        #expect(try access.requests(query).items.count == 1)
    }

    @Test("Since takes the ID of an entry or a time")
    func since() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteNetworkEntry.sample(createdAt: Date(timeIntervalSince1970: 1000))
        let second = RemoteNetworkEntry.sample(createdAt: Date(timeIntervalSince1970: 2000))
        let third = RemoteNetworkEntry.sample(createdAt: Date(timeIntervalSince1970: 3000))
        for entry in [first, second, third] {
            device.handle(.networkEntry(entry))
        }
        let access = makeAccess(.all, device)
        var query = AgentRequestQuery()
        let missing = UUID().uuidString

        query.since = first.id.uuidString
        #expect(try access.requests(query).items.map(\.id) == [third, second].map(\.id.uuidString))

        query.since = "1970-01-01T00:25:00Z"
        #expect(try access.requests(query).items.map(\.id) == [third, second].map(\.id.uuidString))

        query.since = missing
        #expect(throws: AgentAccessError.requestNotShared(missing)) {
            try access.requests(query)
        }

        query.since = "yesterday"
        #expect(throws: AgentAccessError.invalidArgument("since", "Expected an ISO 8601 time or the ID of an entry.")) {
            try access.requests(query)
        }
    }

    @Test("A request's details mask secrets and leave the bodies out")
    func detail() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample(
            method: "POST",
            url: "https://api.example.com/login?token=abc123",
            requestHeaders: [
                "Authorization": "Bearer secret-value",
                "Content-Type": "application/json"
            ],
            requestBody: Data(#"{"password":"hunter2"}"#.utf8),
            responseHeaders: [
                "Set-Cookie": "session=1",
                "Content-Type": "application/json"
            ],
            responseBody: Data(#"{"name":"Ana"}"#.utf8)
        )
        device.handle(.networkEntry(entry))

        let detail = try makeAccess(.all, device).request(id: entry.id.uuidString)

        #expect(detail.url == "https://api.example.com/login?token=•••• (redacted, 6 characters)")
        #expect(detail.requestHeaders["Authorization"] == "Bearer •••• (redacted, 12 characters)")
        #expect(detail.responseHeaders["Set-Cookie"] == "•••• (redacted, 9 characters)")
        #expect(
            detail.requestBody
                == AgentBodyInfo(
                    size: 22,
                    contentType: "application/json",
                    isText: true,
                    isCutOffOnDevice: false
                )
        )
        #expect(detail.curl.contains("-X POST"))
        #expect(!detail.curl.contains("secret-value"))
        #expect(!detail.curl.contains("--data-raw"))
        let encoded = String(decoding: try JSONEncoder().encode(detail), as: UTF8.self)
        #expect(!encoded.contains("hunter2"))
        #expect(!encoded.contains("Ana"))
    }

    @Test("A mocked request names the mock that answered")
    func mockName() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        device.handle(.networkEntry(RemoteNetworkEntry.sample(responseHeaders: ["x-sentinel-mock": "Products"], isMocked: true)))

        let summary = try #require(makeAccess(.all, device).requests(AgentRequestQuery()).items.first)

        #expect(summary.mock == "Products")
        #expect(summary.status == 200)
        #expect(summary.durationMs == 200)
    }

    // MARK: - Bodies

    @Test("A JSON body comes pretty-printed with secrets masked")
    func jsonBody() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample(
            responseHeaders: ["Content-Type": "application/json"],
            responseBody: Data(#"{"user":{"name":"Ana","token":"abc"}}"#.utf8)
        )
        device.handle(.networkEntry(entry))

        let body = try makeAccess(.all, device).requestBody(
            id: entry.id.uuidString,
            part: .response,
            maxBytes: nil
        )

        let text = try #require(body.text)
        let object = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String: String]])
        #expect(object["user"] == ["name": "Ana", "token": "•••• (redacted, 3 characters)"])
        #expect(text.contains("\n"))
        #expect(body.contentType == "application/json")
        #expect(body.size == 37)
        #expect(!body.isCutOff)
        #expect(body.note == nil)
    }

    @Test("A binary body is described, not sent")
    func binaryBody() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample(
            responseHeaders: ["Content-Type": "image/png"],
            responseBody: Data([0x89, 0x50, 0x4E, 0x47, 0xFF, 0xD8, 0x00, 0x01])
        )
        device.handle(.networkEntry(entry))

        let body = try makeAccess(.all, device).requestBody(
            id: entry.id.uuidString,
            part: .response,
            maxBytes: nil
        )

        #expect(body.text == nil)
        #expect(body.note == "image/png, 8 bytes")
    }

    @Test("A body is cut off at max_bytes, and one the device cut off says so")
    func cutOffBody() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let short = RemoteNetworkEntry.sample(responseBody: Data(String(repeating: "a", count: 100).utf8))
        let long = RemoteNetworkEntry.sample(responseBody: Data(repeating: UInt8(ascii: "b"), count: RemoteNetworkEntry.maximumBodySize + 10))
        device.handle(.networkEntry(short))
        device.handle(.networkEntry(long))
        let access = makeAccess(.all, device)

        let cut = try access.requestBody(
            id: short.id.uuidString,
            part: .response,
            maxBytes: 10
        )
        #expect(cut.text == "aaaaaaaaaa")
        #expect(cut.isCutOff)
        #expect(cut.note?.contains("Cut off at 10 bytes") == true)

        let truncated = try access.requestBody(
            id: long.id.uuidString,
            part: .response,
            maxBytes: nil
        )
        #expect(truncated.text?.utf8.count == AgentRequestBodyLimit.defaultBytes)
        #expect(truncated.note?.contains("The device sent only the first") == true)

        #expect(throws: AgentAccessError.invalidArgument("max_bytes", "Expected a number from 1 to 1048576.")) {
            try access.requestBody(
                id: short.id.uuidString,
                part: .response,
                maxBytes: 0
            )
        }
    }

    @Test("A missing body says so")
    func emptyBody() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample()
        device.handle(.networkEntry(entry))

        let body = try makeAccess(.all, device).requestBody(
            id: entry.id.uuidString,
            part: .request,
            maxBytes: nil
        )

        #expect(body.text == nil)
        #expect(body.size == 0)
        #expect(body.note == "The request has no body.")
    }

    // MARK: - Log messages

    @Test("Log messages filter by level, label and search, newest first, with the start of the text")
    func logs() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let debug = RemoteLogMessage.sample(level: .debug, label: "network", text: "Fetching")
        let warning = RemoteLogMessage.sample(level: .warning, label: "auth", text: "Token refresh failed: token=abc123")
        let error = RemoteLogMessage.sample(level: .error, label: "auth", text: String(repeating: "x", count: 400))
        for message in [debug, warning, error] {
            device.handle(.logMessage(message))
        }
        let access = makeAccess(.all, device)
        func ids(_ configure: (inout AgentLogQuery) -> Void) throws -> [UUID] {
            var query = AgentLogQuery()
            configure(&query)
            return try access.logMessages(query).items.compactMap { UUID(uuidString: $0.id) }
        }

        #expect(try ids { _ in } == [error.id, warning.id, debug.id])
        #expect(try ids { $0.minLevel = "warning" } == [error.id, warning.id])
        #expect(try ids { $0.label = "AUTH" } == [error.id, warning.id])
        #expect(try ids { $0.search = "refresh" } == [warning.id])
        #expect(try ids { $0.search = "abc123" }.isEmpty)
        let summaries = try access.logMessages(AgentLogQuery()).items
        #expect(summaries[1].text == "Token refresh failed: token=•••• (redacted, 6 characters)")
        #expect(summaries[0].text.count == 300)
        #expect(summaries[0].isLonger)
        #expect(throws: AgentAccessError.invalidArgument("min_level", "Expected one of trace, debug, info, notice, warning, error, critical.")) {
            try ids { $0.minLevel = "loud" }
        }
    }

    @Test("A log message's detail has its whole text and masked metadata")
    func logDetail() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let message = RemoteLogMessage.sample(
            level: .warning,
            text: "Retrying with refresh_token=r1",
            metadata: ["token": "abc", "screen": "Home"]
        )
        device.handle(.logMessage(message))

        let detail = try makeAccess(.all, device).logMessage(id: message.id.uuidString)

        #expect(detail.text == "Retrying with refresh_token=•••• (redacted, 2 characters)")
        #expect(detail.metadata == ["token": "•••• (redacted, 3 characters)", "screen": "Home"])
        #expect(detail.level == "warning")
        #expect(detail.file == "Session.swift")
        #expect(detail.line == 42)
        #expect(detail.function == "signIn()")
    }

    // MARK: - Device

    @Test("The device summary counts what's captured and what's shared")
    func deviceSummary() throws {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let shared = RemoteNetworkEntry.sample()
        device.handle(.networkEntry(shared))
        device.handle(.networkEntry(RemoteNetworkEntry.sample()))
        device.handle(.logMessage(RemoteLogMessage.sample()))
        device.handle(.droppedEvents(3))
        device.setShared(true, requests: [shared.id])

        let snapshot = try makeAccess(.selected, device).device()

        #expect(snapshot.appName == "Test App")
        #expect(snapshot.deviceName == "Test iPhone")
        #expect(snapshot.sharingMode == "selected")
        #expect(snapshot.requestCount == 2)
        #expect(snapshot.sharedRequestCount == 1)
        #expect(snapshot.logMessageCount == 1)
        #expect(snapshot.sharedLogMessageCount == 0)
        #expect(snapshot.droppedEventCount == 3)
        #expect(!snapshot.isConnected)
        #expect(snapshot.connection == "disconnected: Not connected yet.")
        #expect(!snapshot.isPaused)
    }

    // MARK: - Helpers

    private func makeSettings(_ mode: AgentAccessSettings.SharingMode) -> AgentAccessSettings {
        let settings = AgentAccessSettings(defaults: isolatedDefaults.defaults, tokenStore: AgentMemoryTokenStore())
        settings.mode = mode
        return settings
    }

    private func makeAccess(_ mode: AgentAccessSettings.SharingMode, _ device: RemoteDevice) -> CompanionAgentAccess {
        CompanionAgentAccess(settings: makeSettings(mode)) { device }
    }
}
#endif
```

- [ ] **Step 3: Run the tests to see them fail**

Run: `swift test --filter CompanionAgentAccessTests`
Expected: the build fails with `cannot find 'CompanionAgentAccess' in scope`.

- [ ] **Step 4: Write the snapshots and queries**

`SentinelCompanionKit/Agent/AgentSnapshots.swift`:

```swift
//
//  AgentSnapshots.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation

// What the facade hands the MCP tools: plain values, already redacted, safe to send across actors and to encode
// as the tools' JSON answers.

// MARK: - Device

/// The open device, as an agent sees it.
public struct AgentDeviceSnapshot: Encodable, Equatable, Sendable {
    public let appName: String
    public let appVersion: String
    public let bundleID: String
    public let deviceName: String
    public let systemVersion: String
    public let isConnected: Bool
    /// `connected`, `waiting for pairing`, or `disconnected:` and the reason.
    public let connection: String
    /// `off`, `all` or `selected`.
    public let sharingMode: String
    public let requestCount: Int
    public let sharedRequestCount: Int
    public let logMessageCount: Int
    public let sharedLogMessageCount: Int
    /// Requests and messages the device left out because the connection fell behind.
    public let droppedEventCount: Int
    public let isPaused: Bool
    public let isMockingEnabled: Bool
}

// MARK: - Lists

/// A page of a list, newest first.
public struct AgentPage<Item: Encodable & Equatable & Sendable>: Encodable, Equatable, Sendable {
    public let items: [Item]
    /// How many more entries match than were returned.
    public let more: Int
}

// MARK: - Requests

public struct AgentRequestSummary: Encodable, Equatable, Sendable {
    public let id: String
    public let time: String
    public let method: String
    public let url: String
    public let status: Int?
    public let error: String?
    public let durationMs: Int?
    public let responseSize: Int?
    /// The mock that answered, if one did.
    public let mock: String?
    public let isInFlight: Bool
}

public struct AgentRequestDetail: Encodable, Equatable, Sendable {
    public let id: String
    public let time: String
    public let method: String
    public let url: String
    public let status: Int?
    public let error: String?
    public let durationMs: Int?
    public let mock: String?
    public let requestHeaders: [String: String]
    public let responseHeaders: [String: String]
    public let requestBody: AgentBodyInfo?
    public let responseBody: AgentBodyInfo?
    /// The request as a `curl` command, without its body.
    public let curl: String
}

/// What a body is, without the body.
public struct AgentBodyInfo: Encodable, Equatable, Sendable {
    public let size: Int
    public let contentType: String?
    public let isText: Bool
    /// The device sends at most 1 MB of a body.
    public let isCutOffOnDevice: Bool
}

public enum AgentBodyPart: String, CaseIterable, Sendable {
    case request
    case response
}

public struct AgentBody: Encodable, Equatable, Sendable {
    public let requestID: String
    public let part: String
    public let contentType: String?
    public let size: Int
    /// The body as text, JSON pretty-printed; `nil` for a binary or missing body, which ``note`` describes.
    public let text: String?
    public let isCutOff: Bool
    public let note: String?
}

// MARK: - Log messages

public struct AgentLogSummary: Encodable, Equatable, Sendable {
    public let id: String
    public let time: String
    public let level: String
    public let label: String
    /// The first 300 characters.
    public let text: String
    public let isLonger: Bool
}

public struct AgentLogDetail: Encodable, Equatable, Sendable {
    public let id: String
    public let time: String
    public let level: String
    public let label: String
    public let text: String
    /// The device sends at most 64 KB of a message.
    public let isCutOffOnDevice: Bool
    public let metadata: [String: String]
    public let file: String
    public let line: Int
    public let function: String
}

// MARK: - Mocks

public struct AgentMockList: Encodable, Equatable, Sendable {
    public let isMockingEnabled: Bool
    /// The device's own mocks first, then those defined in the app's code.
    public let mocks: [AgentMockSummary]
}

public struct AgentMockSummary: Encodable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let group: String?
    public let isEnabled: Bool
    /// `ANY` or an HTTP method.
    public let method: String
    /// `wildcard` or `regex`.
    public let matchKind: String
    public let urlPattern: String
    /// The status code, or `network error` and its name.
    public let response: String
    public let delay: Double
    /// `false` for mocks defined in the app's code, which can only be switched on or off.
    public let isEditable: Bool
    public let warning: String?
}

public struct AgentMockDetail: Encodable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let description: String
    public let group: String?
    public let isEnabled: Bool
    public let isEditable: Bool
    public let method: String
    public let matchKind: String
    public let urlPattern: String
    public let statusCode: Int?
    public let headers: [String: String]?
    public let body: String?
    public let networkError: String?
    public let delay: Double
    public let warning: String?
}

// MARK: - Queries

/// The filters of `list_requests`. `nil` leaves a filter out.
public struct AgentRequestQuery: Sendable {
    public var method: String?
    public var host: String?
    public var pathContains: String?
    /// A code such as `404`, or a range such as `400-499`.
    public var status: String?
    public var errorsOnly = false
    public var mockedOnly = false
    public var search: String?
    /// An ISO 8601 time, or the ID of a request to start after.
    public var since: String?
    public var limit: Int?

    public init() {}
}

/// The filters of `list_log_messages`. `nil` leaves a filter out.
public struct AgentLogQuery: Sendable {
    public var minLevel: String?
    public var label: String?
    public var search: String?
    /// An ISO 8601 time, or the ID of a message to start after.
    public var since: String?
    public var limit: Int?

    public init() {}
}

/// The fields of a mock an agent gives. `nil` keeps the current value, or the default for a new mock.
public struct AgentMockFields: Equatable, Sendable {
    public var name: String?
    public var group: String?
    /// `ANY` or an HTTP method.
    public var method: String?
    /// `wildcard` or `regex`.
    public var matchKind: String?
    public var urlPattern: String?
    public var statusCode: Int?
    public var headers: [String: String]?
    public var body: String?
    /// A name from `APIMock.NetworkError`, in place of a status code.
    public var networkError: String?
    public var delay: Double?
    public var enabled: Bool?

    public init() {}
}

#endif
```

- [ ] **Step 5: Write the errors**

`SentinelCompanionKit/Agent/AgentAccessError.swift`:

```swift
//
//  AgentAccessError.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation

/// Why the facade can't answer, with a sentence an agent can act on.
public enum AgentAccessError: Error, Equatable, Sendable {

    case sharingOff
    case noDevice
    case disconnected
    /// Also for a request that doesn't exist, so an agent can't tell the two apart.
    case requestNotShared(String)
    case messageNotShared(String)
    case mockNotFound(String)
    case mockDefinedInCode
    /// The agent called the tool wrongly: the argument's name, and what was expected.
    case invalidArgument(String, String)

    public var message: String {
        switch self {
        case .sharingOff:
            return "Sharing with agents is off in Sentinel Companion."
        case .noDevice:
            return "No device is open in Sentinel Companion."
        case .disconnected:
            return "The device is disconnected."
        case .requestNotShared(let id):
            return "Request \(id) isn't shared."
        case .messageNotShared(let id):
            return "Log message \(id) isn't shared."
        case .mockNotFound(let id):
            return "There's no mock \(id)."
        case .mockDefinedInCode:
            return "This mock is defined in the app's code and can only be switched on or off."
        case .invalidArgument(let name, let reason):
            return "\(name): \(reason)"
        }
    }

    public var isInvalidArgument: Bool {
        if case .invalidArgument = self {
            return true
        }
        return false
    }
}

#endif
```

- [ ] **Step 6: Write the facade's reads**

`SentinelCompanionKit/Agent/CompanionAgentAccess.swift`:

```swift
//
//  CompanionAgentAccess.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation
import Sentinel
import SentinelRemote

/// What an AI agent can read and change through the app's MCP server: the captured traffic of the device open
/// in the window, and its API mocks.
///
/// It applies the sharing mode and masks secrets before anything leaves it; there is no way to the device's data
/// that skips either. Only ``requestBody(id:part:maxBytes:)`` returns a body.
@MainActor
public final class CompanionAgentAccess {

    static let defaultLimit = 50
    static let maximumLimit = 200
    static let summaryLength = 300

    let settings: AgentAccessSettings
    private let openDevice: () -> RemoteDevice?

    /// Access to the device open in Sentinel Companion's window.
    public convenience init(settings: AgentAccessSettings) {
        self.init(settings: settings) { CompanionWindowModel.shared.openDevice }
    }

    init(settings: AgentAccessSettings, openDevice: @escaping () -> RemoteDevice?) {
        self.settings = settings
        self.openDevice = openDevice
    }
}

// MARK: - Device

public extension CompanionAgentAccess {

    func device() throws -> AgentDeviceSnapshot {
        let device = try currentDevice()
        return AgentDeviceSnapshot(
            appName: device.info.appName,
            appVersion: device.info.appVersion,
            bundleID: device.info.bundleID,
            deviceName: device.info.deviceName,
            systemVersion: device.info.systemVersion,
            isConnected: device.state == .connected,
            connection: Self.connectionText(device.state),
            sharingMode: settings.mode.rawValue,
            requestCount: device.timeline.items.count + device.timeline.pendingItems.count,
            sharedRequestCount: sharedRequests(of: device).count,
            logMessageCount: device.logs.items.count + device.logs.pendingItems.count,
            sharedLogMessageCount: sharedMessages(of: device).count,
            droppedEventCount: device.droppedEventCount,
            isPaused: device.isPaused,
            isMockingEnabled: device.mockStore.isMockingEnabled
        )
    }
}

// MARK: - Requests

public extension CompanionAgentAccess {

    func requests(_ query: AgentRequestQuery) throws -> AgentPage<AgentRequestSummary> {
        let device = try currentDevice()
        let redactor = settings.redactor
        var entries = sharedRequests(of: device)
        if let since = query.since {
            entries = try Self.entries(
                entries,
                after: since,
                date: \.createdAt,
                notShared: AgentAccessError.requestNotShared
            )
        }
        let filter = try AgentRequestFilter(query, redactor: redactor)
        let matching = Array(entries.filter(filter.matches).reversed())
        let limit = try Self.limit(query.limit)
        return AgentPage(
            items: matching.prefix(limit).map { summary(of: $0, redactor: redactor) },
            more: max(matching.count - limit, 0)
        )
    }

    func request(id: String) throws -> AgentRequestDetail {
        let entry = try sharedRequest(id, of: currentDevice())
        let redactor = settings.redactor
        return AgentRequestDetail(
            id: entry.id.uuidString,
            time: AgentTime.string(from: entry.createdAt),
            method: entry.method.uppercased(),
            url: redactor.url(entry.url),
            status: entry.statusCode,
            error: entry.errorDescription.map(redactor.text),
            durationMs: Self.milliseconds(entry.duration),
            mock: Self.mockName(of: entry),
            requestHeaders: redactor.headers(entry.requestHeaders),
            responseHeaders: redactor.headers(entry.responseHeaders),
            requestBody: Self.bodyInfo(entry.requestBody, headers: entry.requestHeaders),
            responseBody: Self.bodyInfo(entry.responseBody, headers: entry.responseHeaders),
            curl: Self.curl(for: entry, redactor: redactor)
        )
    }

    /// One body, masked, cut off at `maxBytes` (16 KB when `nil`, at most the 1 MB the device sends).
    func requestBody(id: String, part: AgentBodyPart, maxBytes: Int?) throws -> AgentBody {
        let entry = try sharedRequest(id, of: currentDevice())
        let limit = try AgentRequestBodyLimit.bytes(maxBytes)
        let body: RemoteNetworkEntry.Body?
        let headers: [String: String]
        switch part {
        case .request:
            body = entry.requestBody
            headers = entry.requestHeaders
        case .response:
            body = entry.responseBody
            headers = entry.responseHeaders
        }
        let contentType = Self.header("Content-Type", in: headers)
        guard let body, body.size > 0 else {
            return AgentBody(
                requestID: id,
                part: part.rawValue,
                contentType: contentType,
                size: 0,
                text: nil,
                isCutOff: false,
                note: "The \(part.rawValue) has no body."
            )
        }
        let size = ByteCountFormatter.string(fromByteCount: Int64(body.size), countStyle: .file)
        guard let text = body.readableText else {
            return AgentBody(
                requestID: id,
                part: part.rawValue,
                contentType: contentType,
                size: body.size,
                text: nil,
                isCutOff: false,
                note: "\(contentType ?? "Binary data"), \(size)"
            )
        }
        // Masked before it's cut, so a cut can't leave part of a secret behind.
        let (shown, isCutOff) = Self.prefix(settings.redactor.body(text), maxBytes: limit)
        var notes: [String] = []
        if body.isTruncated {
            let sent = ByteCountFormatter.string(fromByteCount: Int64(body.data.count), countStyle: .file)
            notes.append("The device sent only the first \(sent) of \(size).")
        }
        if isCutOff {
            notes.append("Cut off at \(limit) bytes. Ask again with a larger max_bytes, up to \(AgentRequestBodyLimit.maximumBytes), for more.")
        }
        return AgentBody(
            requestID: id,
            part: part.rawValue,
            contentType: contentType,
            size: body.size,
            text: shown,
            isCutOff: isCutOff,
            note: notes.isEmpty ? nil : notes.joined(separator: " ")
        )
    }
}

// MARK: - Log messages

public extension CompanionAgentAccess {

    func logMessages(_ query: AgentLogQuery) throws -> AgentPage<AgentLogSummary> {
        let device = try currentDevice()
        let redactor = settings.redactor
        var messages = sharedMessages(of: device)
        if let since = query.since {
            messages = try Self.entries(
                messages,
                after: since,
                date: \.createdAt,
                notShared: AgentAccessError.messageNotShared
            )
        }
        let minimumLevel = try query.minLevel.map(Self.level(named:))
        let label = query.label?.lowercased()
        let search = query.search?.trimmingCharacters(in: .whitespaces)
        let matching = messages.reversed().filter { message in
            if let minimumLevel, message.level < minimumLevel {
                return false
            }
            if let label, message.label.lowercased() != label {
                return false
            }
            if let search, !search.isEmpty {
                // The masked text, so a search can't be used to guess a secret.
                return message.label.range(of: search, options: .caseInsensitive) != nil
                    || redactor.text(message.text).range(of: search, options: .caseInsensitive) != nil
            }
            return true
        }
        let limit = try Self.limit(query.limit)
        return AgentPage(
            items: matching.prefix(limit).map { message in
                let text = redactor.text(message.text)
                return AgentLogSummary(
                    id: message.id.uuidString,
                    time: AgentTime.string(from: message.createdAt),
                    level: message.level.rawValue,
                    label: message.label,
                    text: String(text.prefix(Self.summaryLength)),
                    isLonger: text.count > Self.summaryLength
                )
            },
            more: max(matching.count - limit, 0)
        )
    }

    func logMessage(id: String) throws -> AgentLogDetail {
        let device = try currentDevice()
        guard let uuid = UUID(uuidString: id),
              let message = sharedMessages(of: device).first(where: { $0.id == uuid })
        else { throw AgentAccessError.messageNotShared(id) }
        let redactor = settings.redactor
        return AgentLogDetail(
            id: message.id.uuidString,
            time: AgentTime.string(from: message.createdAt),
            level: message.level.rawValue,
            label: message.label,
            text: redactor.text(message.text),
            isCutOffOnDevice: message.isTruncated,
            metadata: redactor.metadata(message.metadata),
            file: message.file,
            line: message.line,
            function: message.function
        )
    }
}

// MARK: - Sharing

extension CompanionAgentAccess {

    func currentDevice() throws -> RemoteDevice {
        guard settings.mode != .off else { throw AgentAccessError.sharingOff }
        guard let device = openDevice() else { throw AgentAccessError.noDevice }
        return device
    }

    /// The requests the agent may see, oldest first, including those waiting while the view is paused.
    func sharedRequests(of device: RemoteDevice) -> [RemoteNetworkEntry] {
        let entries = (device.timeline.items + device.timeline.pendingItems).compactMap(\.request)
        switch settings.mode {
        case .off:
            return []
        case .all:
            return entries
        case .selected:
            return entries.filter { device.sharedRequestIDs.contains($0.id) }
        }
    }

    func sharedMessages(of device: RemoteDevice) -> [RemoteLogMessage] {
        let messages = device.logs.items + device.logs.pendingItems
        switch settings.mode {
        case .off:
            return []
        case .all:
            return messages
        case .selected:
            return messages.filter { device.sharedMessageIDs.contains($0.id) }
        }
    }

    func sharedRequest(_ id: String, of device: RemoteDevice) throws -> RemoteNetworkEntry {
        guard let uuid = UUID(uuidString: id),
              let entry = sharedRequests(of: device).first(where: { $0.id == uuid })
        else { throw AgentAccessError.requestNotShared(id) }
        return entry
    }
}

// MARK: - Helpers

extension CompanionAgentAccess {

    /// The entries after `since`: the ID of an entry the agent can see, or an ISO 8601 time.
    static func entries<Entry: Identifiable>(
        _ entries: [Entry],
        after since: String,
        date: KeyPath<Entry, Date>,
        notShared: (String) -> AgentAccessError
    ) throws -> [Entry] where Entry.ID == UUID {
        if let id = UUID(uuidString: since) {
            guard let index = entries.firstIndex(where: { $0.id == id }) else { throw notShared(since) }
            return Array(entries[(index + 1)...])
        }
        guard let time = AgentTime.date(from: since) else {
            throw AgentAccessError.invalidArgument("since", "Expected an ISO 8601 time or the ID of an entry.")
        }
        return entries.filter { $0[keyPath: date] > time }
    }

    static func limit(_ limit: Int?) throws -> Int {
        guard let limit else { return defaultLimit }
        guard limit > 0 else {
            throw AgentAccessError.invalidArgument("limit", "Expected a number from 1 to \(maximumLimit).")
        }
        return min(limit, maximumLimit)
    }

    static func level(named name: String) throws -> RemoteLogMessage.Level {
        guard let level = RemoteLogMessage.Level(rawValue: name.lowercased()) else {
            let names = RemoteLogMessage.Level.allCases.map(\.rawValue).joined(separator: ", ")
            throw AgentAccessError.invalidArgument("min_level", "Expected one of \(names).")
        }
        return level
    }

    static func header(_ name: String, in headers: [String: String]) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    static func connectionText(_ state: RemoteDevice.State) -> String {
        switch state {
        case .connected:
            return "connected"
        case .pairing:
            return "waiting for pairing"
        case .disconnected(let message, _):
            return "disconnected: \(message)"
        }
    }

    static func milliseconds(_ duration: TimeInterval?) -> Int? {
        duration.map { Int(($0 * 1000).rounded()) }
    }

    /// The mock that answered: its name from the response, or `mock` when the response doesn't say.
    static func mockName(of entry: RemoteNetworkEntry) -> String? {
        guard entry.isMocked else { return nil }
        return header(APIMockHeader.mockName, in: entry.responseHeaders) ?? "mock"
    }

    static func bodyInfo(_ body: RemoteNetworkEntry.Body?, headers: [String: String]) -> AgentBodyInfo? {
        guard let body, body.size > 0 else { return nil }
        return AgentBodyInfo(
            size: body.size,
            contentType: header("Content-Type", in: headers),
            isText: body.readableText != nil,
            isCutOffOnDevice: body.isTruncated
        )
    }

    /// The `curl` command, masked and without the body, which only `get_request_body` returns.
    static func curl(for entry: RemoteNetworkEntry, redactor: AgentRedactor) -> String {
        var bare = entry
        bare.url = redactor.url(entry.url)
        bare.requestHeaders = redactor.headers(entry.requestHeaders)
        bare.requestBody = nil
        return CurlCommand.make(for: bare)
    }

    /// The longest run of whole characters from the start of `text` within `maxBytes` bytes of UTF-8.
    static func prefix(_ text: String, maxBytes: Int) -> (String, Bool) {
        guard text.utf8.count > maxBytes else { return (text, false) }
        var count = 0
        var end = text.startIndex
        for index in text.indices {
            let length = text[index].utf8.count
            guard count + length <= maxBytes else { break }
            count += length
            end = text.index(after: index)
        }
        return (String(text[..<end]), true)
    }

    func summary(of entry: RemoteNetworkEntry, redactor: AgentRedactor) -> AgentRequestSummary {
        AgentRequestSummary(
            id: entry.id.uuidString,
            time: AgentTime.string(from: entry.createdAt),
            method: entry.method.uppercased(),
            url: redactor.url(entry.url),
            status: entry.statusCode,
            error: entry.errorDescription.map(redactor.text),
            durationMs: Self.milliseconds(entry.duration),
            responseSize: entry.responseBody?.size,
            mock: Self.mockName(of: entry),
            isInFlight: !entry.isCompleted
        )
    }
}

// MARK: - Body limit

/// How much of a body `get_request_body` returns.
enum AgentRequestBodyLimit {

    static let defaultBytes = 16 * 1024
    /// What the device sends of a body.
    static let maximumBytes = RemoteNetworkEntry.maximumBodySize

    static func bytes(_ maxBytes: Int?) throws -> Int {
        guard let maxBytes else { return defaultBytes }
        guard maxBytes > 0 else {
            throw AgentAccessError.invalidArgument("max_bytes", "Expected a number from 1 to \(maximumBytes).")
        }
        return min(maxBytes, maximumBytes)
    }
}

// MARK: - Times

/// Times as agents read and write them: ISO 8601, with milliseconds.
enum AgentTime {

    static func string(from date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    static func date(from string: String) -> Date? {
        if let date = try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
            return date
        }
        return try? Date(string, strategy: Date.ISO8601FormatStyle())
    }
}

// MARK: - Request filter

/// The filters of `list_requests`, checked once and then applied to each request.
struct AgentRequestFilter {

    private let method: String?
    private let host: String?
    private let pathContains: String?
    private let statuses: ClosedRange<Int>?
    private let errorsOnly: Bool
    private let mockedOnly: Bool
    private let search: String?
    private let redactor: AgentRedactor

    init(_ query: AgentRequestQuery, redactor: AgentRedactor) throws {
        method = query.method?.uppercased()
        host = query.host?.lowercased()
        pathContains = query.pathContains
        statuses = try query.status.map(Self.statuses(from:))
        errorsOnly = query.errorsOnly
        mockedOnly = query.mockedOnly
        let search = query.search?.trimmingCharacters(in: .whitespaces)
        self.search = search?.isEmpty == true ? nil : search
        self.redactor = redactor
    }

    func matches(_ entry: RemoteNetworkEntry) -> Bool {
        let components = URLComponents(string: entry.url)
        if let method, entry.method.uppercased() != method {
            return false
        }
        if let host, components?.host?.lowercased() != host {
            return false
        }
        if let pathContains, components?.path.range(of: pathContains, options: .caseInsensitive) == nil {
            return false
        }
        if let statuses, !(entry.statusCode.map(statuses.contains) ?? false) {
            return false
        }
        if errorsOnly, entry.errorDescription == nil, (entry.statusCode ?? 0) < 400 {
            return false
        }
        if mockedOnly, !entry.isMocked {
            return false
        }
        if let search {
            // The masked URL, so a search can't be used to guess a secret.
            let fields = "\(entry.method) \(redactor.url(entry.url))"
            return fields.range(of: search, options: .caseInsensitive) != nil
        }
        return true
    }

    private static func statuses(from text: String) throws -> ClosedRange<Int> {
        let bounds = text.split(separator: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        if bounds.count == 1, let code = bounds[0] {
            return code...code
        }
        if bounds.count == 2, let lower = bounds[0], let upper = bounds[1], lower <= upper {
            return lower...upper
        }
        throw AgentAccessError.invalidArgument("status", "Expected a status code such as 404 or a range such as 400-499.")
    }
}

#endif
```

- [ ] **Step 7: Run the tests**

Run: `swift test --filter CompanionAgentAccessTests`
Expected: 18 tests pass.

Run: `swift test`
Expected: all pass (382 tests, 6 known issues).

- [ ] **Step 8: Commit**

```bash
git add SentinelCompanionKit/Agent/AgentSnapshots.swift SentinelCompanionKit/Agent/AgentAccessError.swift SentinelCompanionKit/Agent/CompanionAgentAccess.swift Tests/SentinelCompanionTests/CompanionTestSupport.swift Tests/SentinelCompanionTests/CompanionAgentAccessTests.swift
git commit -m "Give AI agents redacted, shared-only reads of the open device's requests and log messages"
```

---

## Task 5: Mock changes through the facade, and the demo device

**Files:**
- Modify: `Sentinel/Classes/APIMocking/Internal/APIMock+Helpers.swift`
- Create: `SentinelCompanionKit/Agent/AgentMockValues.swift`, `SentinelCompanionKit/Agent/CompanionAgentAccess+Mocks.swift`, `SentinelCompanionKit/Agent/MockLoopback.swift`, `SentinelCompanionKit/Agent/AgentDemo.swift`
- Test: `Tests/SentinelCompanionTests/CompanionAgentMockTests.swift`

Changes go through `RemoteAPIMockStore`, as the UI's do. The device has no way to refuse a command (it applies it and sends its mocks back), so the facade checks a mock with the editor's rules before sending it: a name, a valid URL pattern, a status from 100 to 599. `MockLoopback` plays the device in tests: it applies each command and sends the result back the way a device does. `AgentDemo` builds a device on it, with sample traffic, for the app's tests, which can't make a `RemoteDevice`.

- [ ] **Step 1: Write the failing tests**

`Tests/SentinelCompanionTests/CompanionAgentMockTests.swift`:

```swift
//
//  CompanionAgentMockTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)
import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit
@testable import SentinelRemote

@MainActor
@Suite("Agent access: mocks")
struct CompanionAgentMockTests {

    private let isolatedDefaults = IsolatedUserDefaults()
    private let appMock = APIMock(
        name: "Products",
        method: .get,
        url: .wildcard("/products"),
        body: .json("[]")
    )

    @Test("Mocks list the device's own first, saying which can be edited")
    func list() throws {
        let (device, _) = makeDevice()
        let access = makeAccess(device)

        let created = try access.createMock(fields(name: "Login", pattern: "/login"))
        let list = try access.mocks()

        #expect(created.id.hasPrefix("local."))
        #expect(list.isMockingEnabled)
        #expect(list.mocks.map(\.name) == ["Login", "Products"])
        #expect(list.mocks.map(\.isEditable) == [true, false])
        #expect(list.mocks.map(\.isEnabled) == [true, false])
        #expect(list.mocks.map(\.method) == ["ANY", "GET"])
        #expect(list.mocks.first?.response == "200")
    }

    @Test("A mock's details mask its secrets")
    func detailMasked() throws {
        let (device, _) = makeDevice()
        let access = makeAccess(device)
        var new = fields(name: "Login", pattern: "/login")
        new.headers = ["Authorization": "Bearer abc"]
        new.body = #"{"token":"abc","id":1}"#

        let created = try access.createMock(new)
        let detail = try access.mock(id: created.id)

        #expect(detail.headers?["Authorization"] == "Bearer •••• (redacted, 3 characters)")
        #expect(detail.body?.contains("abc") == false)
        #expect(detail.body?.contains("\"id\"") == true)
        #expect(detail.isEditable)
    }

    @Test("A new mock answers any method with 200, starts on, and reaches the device")
    func create() throws {
        let (device, loopback) = makeDevice()

        let detail = try makeAccess(device).createMock(fields(name: "Login", pattern: "/login"))

        let saved = try #require(loopback.localMocks.first)
        #expect(saved.id == detail.id)
        #expect(saved.name == "Login")
        #expect(saved.method == nil)
        #expect(saved.url == .wildcard("/login"))
        #expect(saved.response == .http(statusCode: 200, headers: [:], body: .json("")))
        #expect(loopback.enabledIDs == [saved.id])
        #expect(detail.isEnabled)
        #expect(detail.statusCode == 200)
    }

    @Test("A mock the device couldn't use is refused, naming the argument")
    func invalid() {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        func expectInvalid(_ name: String, _ reason: String, _ configure: (inout AgentMockFields) -> Void) {
            var mockFields = self.fields(name: "Login", pattern: "/login")
            configure(&mockFields)
            #expect(throws: AgentAccessError.invalidArgument(name, reason)) {
                try access.createMock(mockFields)
            }
        }

        expectInvalid("name", "A mock needs a name.") { $0.name = "  " }
        expectInvalid("url_pattern", "The URL pattern is empty.") { $0.urlPattern = "" }
        expectInvalid("url_pattern", "Invalid regular expression.") {
            $0.matchKind = "regex"
            $0.urlPattern = "("
        }
        expectInvalid("match_kind", "Expected wildcard or regex.") { $0.matchKind = "glob" }
        expectInvalid("status_code", "Expected a status code from 100 to 599.") { $0.statusCode = 700 }
        expectInvalid("network_error", "Give either status_code or network_error, not both.") {
            $0.statusCode = 500
            $0.networkError = "timedOut"
        }
        expectInvalid("network_error", "Expected one of notConnectedToInternet, timedOut, cannotConnectToHost, cannotFindHost, networkConnectionLost, secureConnectionFailed.") {
            $0.networkError = "offline"
        }
        expectInvalid("method", "Expected ANY or one of GET, POST, PUT, PATCH, DELETE, HEAD, OPTIONS.") { $0.method = "FETCH" }
        expectInvalid("delay", "Expected seconds from 0 to 3600.") { $0.delay = -1 }
        expectInvalid("headers", "Authorization holds a masked value, which can't be saved.") {
            $0.headers = ["Authorization": "Bearer •••• (redacted, 3 characters)"]
        }
        #expect(loopback.localMocks.isEmpty)
    }

    @Test("A mock can fail requests with a network error after a delay")
    func networkError() throws {
        let (device, loopback) = makeDevice()
        var new = fields(name: "Offline", pattern: "/orders")
        new.networkError = "timedOut"
        new.delay = 2

        let detail = try makeAccess(device).createMock(new)

        let saved = try #require(loopback.localMocks.first)
        #expect(saved.response == .networkError(.timedOut))
        #expect(saved.delay == 2)
        #expect(detail.networkError == "timedOut")
        #expect(detail.statusCode == nil)
    }

    @Test("A mock from a request answers like the request was answered, with the fields given")
    func fromRequest() throws {
        let (device, loopback) = makeDevice()
        let entry = RemoteNetworkEntry.sample(
            method: "POST",
            url: "https://api.example.com/v1/orders?page=1",
            statusCode: 201,
            responseHeaders: [
                "Content-Type": "application/json",
                "Content-Length": "8"
            ],
            responseBody: Data(#"{"id":7}"#.utf8)
        )
        device.handle(.networkEntry(entry))
        var overrides = AgentMockFields()
        overrides.statusCode = 500

        _ = try makeAccess(device).createMock(fromRequest: entry.id.uuidString, fields: overrides)

        let saved = try #require(loopback.localMocks.first)
        #expect(saved.name == "POST /v1/orders")
        #expect(saved.method == .post)
        #expect(saved.url == .wildcard("/v1/orders"))
        guard case .http(let status, let headers, .json(let body)) = saved.response else {
            Issue.record("Expected an HTTP response, got \(saved.response)")
            return
        }
        #expect(status == 500)
        #expect(headers == ["Content-Type": "application/json"])
        #expect(body.contains("\"id\""))
        #expect(throws: AgentAccessError.requestNotShared(entry.id.uuidString)) {
            try makeAccess(device, mode: .selected).createMock(fromRequest: entry.id.uuidString, fields: AgentMockFields())
        }
    }

    @Test("An update changes only the fields given")
    func update() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        var new = fields(name: "Login", pattern: "/login")
        new.body = #"{"ok":true}"#
        let created = try access.createMock(new)
        var change = AgentMockFields()
        change.statusCode = 401

        _ = try access.updateMock(id: created.id, fields: change)

        let saved = try #require(loopback.localMocks.first)
        #expect(loopback.localMocks.count == 1)
        #expect(saved.name == "Login")
        #expect(saved.url == .wildcard("/login"))
        #expect(saved.response == .http(statusCode: 401, headers: [:], body: .json(#"{"ok":true}"#)))
    }

    @Test("A header or body still holding the mask keeps its value")
    func maskKept() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        var new = fields(name: "Login", pattern: "/login")
        new.headers = [
            "Authorization": "Bearer real",
            "Accept": "a"
        ]
        new.body = #"{"token":"real"}"#
        let created = try access.createMock(new)
        let detail = try access.mock(id: created.id)
        var headers = try #require(detail.headers)
        headers["Accept"] = "b"
        var change = AgentMockFields()
        change.headers = headers
        change.body = detail.body

        _ = try access.updateMock(id: created.id, fields: change)

        let saved = try #require(loopback.localMocks.first)
        let expectedHeaders = [
            "Authorization": "Bearer real",
            "Accept": "b"
        ]
        #expect(saved.response == .http(statusCode: 200, headers: expectedHeaders, body: .json(#"{"token":"real"}"#)))
    }

    @Test("A mock defined in the app's code can only be switched on or off")
    func definedInCode() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)

        #expect(throws: AgentAccessError.mockDefinedInCode) {
            try access.updateMock(id: appMock.id, fields: AgentMockFields())
        }
        #expect(throws: AgentAccessError.mockDefinedInCode) {
            try access.deleteMock(id: appMock.id)
        }
        #expect(throws: AgentAccessError.mockNotFound("nope")) {
            try access.mock(id: "nope")
        }

        let summary = try access.setMockEnabled(id: appMock.id, isEnabled: true)

        #expect(summary.isEnabled)
        #expect(loopback.enabledIDs.contains(appMock.id))
    }

    @Test("A mock made on the Mac can be deleted")
    func delete() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)
        let created = try access.createMock(fields(name: "Login", pattern: "/login"))

        let message = try access.deleteMock(id: created.id)

        #expect(message == "Deleted the mock Login.")
        #expect(loopback.localMocks.isEmpty)
        #expect(!loopback.enabledIDs.contains(created.id))
    }

    @Test("While the device is disconnected, mocks can be read but not changed")
    func disconnected() throws {
        let (device, _) = makeDevice()
        device.mockStore.isEditable = false
        let access = makeAccess(device)

        #expect(try access.mocks().mocks.count == 1)
        #expect(throws: AgentAccessError.disconnected) {
            try access.createMock(fields(name: "Login", pattern: "/login"))
        }
        #expect(throws: AgentAccessError.disconnected) {
            try access.setMockingEnabled(false)
        }
    }

    @Test("Mocking can be switched off as a whole")
    func mockingSwitch() throws {
        let (device, loopback) = makeDevice()
        let access = makeAccess(device)

        let message = try access.setMockingEnabled(false)

        #expect(message == "Mocking is off.")
        #expect(!loopback.isMockingEnabled)
        #expect(try !access.mocks().isMockingEnabled)
    }

    // MARK: - Helpers

    private func makeDevice() -> (RemoteDevice, MockLoopback) {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let loopback = MockLoopback.attach(to: device, appMocks: [appMock])
        return (device, loopback)
    }

    private func makeAccess(
        _ device: RemoteDevice,
        mode: AgentAccessSettings.SharingMode = .all
    ) -> CompanionAgentAccess {
        let settings = AgentAccessSettings(defaults: isolatedDefaults.defaults, tokenStore: AgentMemoryTokenStore())
        settings.mode = mode
        return CompanionAgentAccess(settings: settings) { device }
    }

    private func fields(name: String, pattern: String) -> AgentMockFields {
        var fields = AgentMockFields()
        fields.name = name
        fields.urlPattern = pattern
        return fields
    }
}
#endif
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `swift test --filter CompanionAgentMockTests`
Expected: the build fails with `cannot find 'MockLoopback' in scope`.

- [ ] **Step 3: Let the kit check URL patterns**

In `Sentinel/Classes/APIMocking/Internal/APIMock+Helpers.swift`, replace

```swift
    /// Why the pattern can't match anything, or `nil` when it's usable.
    var validationError: String? {
```

with

```swift
    /// Why the pattern can't match anything, or `nil` when it's usable.
    package var validationError: String? {
```

- [ ] **Step 4: Write the mock values**

`SentinelCompanionKit/Agent/AgentMockValues.swift`:

```swift
//
//  AgentMockValues.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation
import Sentinel

/// A mock's fields as plain values, to apply an agent's changes to and check before the mock is sent.
struct AgentMockValues {

    var name: String
    var description: String
    var group: String?
    var method: APIMock.HTTPMethod?
    var matchKind: APIMock.URLPattern.Kind
    var pattern: String
    var response: APIMock.Response
    var delay: TimeInterval

    /// A new mock: any method, a wildcard pattern, 200 with no body.
    static let blank = AgentMockValues(
        name: "",
        description: "",
        group: nil,
        method: nil,
        matchKind: APIMock.URLPattern.Kind.wildcard,
        pattern: "",
        response: APIMock.Response.http(statusCode: 200, headers: [:], body: APIMock.Body.json("")),
        delay: 0
    )
}

// MARK: - Starting points

extension AgentMockValues {

    init(mock: APIMock) {
        name = mock.name
        description = mock.description
        group = mock.group
        method = mock.method
        matchKind = mock.url.kind
        pattern = mock.url.pattern
        response = mock.response
        delay = mock.delay
    }

    /// What *Mock This Response* would start from.
    init(draft: APIMockDraft) {
        name = draft.name
        description = ""
        group = nil
        method = draft.method
        matchKind = draft.matchKind
        pattern = draft.pattern
        switch draft.responseKind {
        case .http:
            response = APIMock.Response.http(
                statusCode: Int(draft.statusCode) ?? 200,
                headers: draft.headers,
                body: APIMock.Body.json(draft.body)
            )
        case .networkError:
            response = APIMock.Response.networkError(APIMock.NetworkError.notConnectedToInternet)
        }
        delay = 0
    }
}

// MARK: - Changes

extension AgentMockValues {

    /// Applies the fields the agent gave. A header or body still holding the mask keeps its current value, so
    /// an agent can't overwrite a real secret with the mask it was shown.
    mutating func apply(_ fields: AgentMockFields) throws {
        if let name = fields.name {
            self.name = name
        }
        if let group = fields.group {
            let trimmed = group.trimmingCharacters(in: .whitespacesAndNewlines)
            self.group = trimmed.isEmpty ? nil : trimmed
        }
        if let method = fields.method {
            self.method = try Self.method(named: method)
        }
        if let kind = fields.matchKind {
            guard let matchKind = APIMock.URLPattern.Kind(rawValue: kind.lowercased()) else {
                throw AgentAccessError.invalidArgument("match_kind", "Expected wildcard or regex.")
            }
            self.matchKind = matchKind
        }
        if let pattern = fields.urlPattern {
            self.pattern = pattern
        }
        try applyResponse(fields)
        if let delay = fields.delay {
            guard (0...3600).contains(delay) else {
                throw AgentAccessError.invalidArgument("delay", "Expected seconds from 0 to 3600.")
            }
            self.delay = delay
        }
    }

    /// The mock to send, checked as the editor checks it before saving.
    func makeMock(id: String) throws -> APIMock {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw AgentAccessError.invalidArgument("name", "A mock needs a name.")
        }
        let url = APIMock.URLPattern(kind: matchKind, pattern: pattern)
        if let error = url.validationError {
            throw AgentAccessError.invalidArgument("url_pattern", error)
        }
        return APIMock(
            id: id,
            name: name,
            description: description,
            group: group,
            method: method,
            url: url,
            response: response,
            delay: delay
        )
    }

    private mutating func applyResponse(_ fields: AgentMockFields) throws {
        if fields.networkError != nil, fields.statusCode != nil {
            throw AgentAccessError.invalidArgument("network_error", "Give either status_code or network_error, not both.")
        }
        if let name = fields.networkError {
            guard let error = APIMock.NetworkError(rawValue: name) else {
                let names = APIMock.NetworkError.allCases.map(\.rawValue).joined(separator: ", ")
                throw AgentAccessError.invalidArgument("network_error", "Expected one of \(names).")
            }
            response = APIMock.Response.networkError(error)
            return
        }
        guard fields.statusCode != nil || fields.headers != nil || fields.body != nil else { return }
        var statusCode = 200
        var headers: [String: String] = [:]
        var body = ""
        if case .http(let currentStatus, let currentHeaders, let currentBody) = response {
            statusCode = currentStatus
            headers = currentHeaders
            if case .json(let text) = currentBody {
                body = text
            }
        }
        if let newStatus = fields.statusCode {
            guard (100...599).contains(newStatus) else {
                throw AgentAccessError.invalidArgument("status_code", "Expected a status code from 100 to 599.")
            }
            statusCode = newStatus
        }
        if let newHeaders = fields.headers {
            headers = try Self.headers(newHeaders, keeping: headers)
        }
        if let newBody = fields.body, !AgentRedactor.containsMask(newBody) {
            body = newBody
        }
        response = APIMock.Response.http(
            statusCode: statusCode,
            headers: headers,
            body: APIMock.Body.json(body)
        )
    }

    private static func method(named name: String) throws -> APIMock.HTTPMethod? {
        let name = name.uppercased()
        if name == "ANY" {
            return nil
        }
        guard let method = APIMock.HTTPMethod(rawValue: name) else {
            let names = APIMock.HTTPMethod.allCases.map(\.rawValue).joined(separator: ", ")
            throw AgentAccessError.invalidArgument("method", "Expected ANY or one of \(names).")
        }
        return method
    }

    /// The new headers, with a masked value replaced by the current one of the same name.
    private static func headers(_ new: [String: String], keeping current: [String: String]) throws -> [String: String] {
        var headers: [String: String] = [:]
        for (name, value) in new {
            guard AgentRedactor.containsMask(value) else {
                headers[name] = value
                continue
            }
            guard let kept = current.first(where: { $0.key.caseInsensitiveCompare(name) == .orderedSame })?.value else {
                throw AgentAccessError.invalidArgument("headers", "\(name) holds a masked value, which can't be saved.")
            }
            headers[name] = kept
        }
        return headers
    }
}

#endif
```

- [ ] **Step 5: Write the facade's mock methods**

`SentinelCompanionKit/Agent/CompanionAgentAccess+Mocks.swift`:

```swift
//
//  CompanionAgentAccess+Mocks.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation
import Sentinel

// Changes go to the device as the UI's do, and the device sends back its mocks; what these methods return is
// the mock as it was sent.

public extension CompanionAgentAccess {

    func mocks() throws -> AgentMockList {
        let store = try currentDevice().mockStore
        let mocks = store.localMocks.map { summary(of: $0, isEditable: true, store: store) }
            + store.appMocks.map { summary(of: $0, isEditable: false, store: store) }
        return AgentMockList(isMockingEnabled: store.isMockingEnabled, mocks: mocks)
    }

    func mock(id: String) throws -> AgentMockDetail {
        let store = try currentDevice().mockStore
        let (mock, isEditable) = try Self.find(id, in: store)
        return detail(
            of: mock,
            isEnabled: store.isEnabled(mock),
            isEditable: isEditable,
            warning: store.warning(for: mock)
        )
    }

    func createMock(_ fields: AgentMockFields) throws -> AgentMockDetail {
        let store = try editableStore()
        var values = AgentMockValues.blank
        try values.apply(fields)
        let mock = try values.makeMock(id: Self.newMockID())
        return save(mock, isEnabled: fields.enabled ?? true, in: store)
    }

    /// Starts from the request's response, like *Mock This Response*, with the device's full response body,
    /// which the agent hasn't seen.
    func createMock(fromRequest requestID: String, fields: AgentMockFields) throws -> AgentMockDetail {
        let device = try currentDevice()
        let entry = try sharedRequest(requestID, of: device)
        let store = try editableStore()
        guard entry.isCompleted else {
            throw AgentAccessError.invalidArgument("request_id", "The request hasn't finished yet.")
        }
        var values = AgentMockValues(draft: APIMockDraft(response: entry))
        try values.apply(fields)
        let mock = try values.makeMock(id: Self.newMockID())
        return save(mock, isEnabled: fields.enabled ?? true, in: store)
    }

    func updateMock(id: String, fields: AgentMockFields) throws -> AgentMockDetail {
        let store = try editableStore()
        let (current, isEditable) = try Self.find(id, in: store)
        guard isEditable else { throw AgentAccessError.mockDefinedInCode }
        var values = AgentMockValues(mock: current)
        try values.apply(fields)
        let mock = try values.makeMock(id: current.id)
        return save(mock, isEnabled: fields.enabled ?? store.isEnabled(current), in: store)
    }

    func setMockEnabled(id: String, isEnabled: Bool) throws -> AgentMockSummary {
        let store = try editableStore()
        let (mock, isEditable) = try Self.find(id, in: store)
        store.setEnabled(isEnabled, for: mock)
        let summary = summary(of: mock, isEditable: isEditable, store: store)
        return AgentMockSummary(
            id: summary.id,
            name: summary.name,
            group: summary.group,
            isEnabled: isEnabled,
            method: summary.method,
            matchKind: summary.matchKind,
            urlPattern: summary.urlPattern,
            response: summary.response,
            delay: summary.delay,
            isEditable: summary.isEditable,
            warning: summary.warning
        )
    }

    func setMockingEnabled(_ isEnabled: Bool) throws -> String {
        let store = try editableStore()
        store.setMockingEnabled(isEnabled)
        return isEnabled ? "Mocking is on." : "Mocking is off."
    }

    func deleteMock(id: String) throws -> String {
        let store = try editableStore()
        let (mock, isEditable) = try Self.find(id, in: store)
        guard isEditable else { throw AgentAccessError.mockDefinedInCode }
        store.delete(mock)
        return "Deleted the mock \(mock.name)."
    }
}

// MARK: - Helpers

private extension CompanionAgentAccess {

    func editableStore() throws -> RemoteAPIMockStore {
        let store = try currentDevice().mockStore
        guard store.isEditable else { throw AgentAccessError.disconnected }
        return store
    }

    /// The mock, and whether it's one of the device's own, which only those can be edited.
    static func find(_ id: String, in store: RemoteAPIMockStore) throws -> (APIMock, Bool) {
        if let mock = store.localMocks.first(where: { $0.id == id }) {
            return (mock, true)
        }
        if let mock = store.appMocks.first(where: { $0.id == id }) {
            return (mock, false)
        }
        throw AgentAccessError.mockNotFound(id)
    }

    /// The same form of ID the mock editor gives a new mock.
    static func newMockID() -> String {
        "local.\(UUID().uuidString)"
    }

    func save(_ mock: APIMock, isEnabled: Bool, in store: RemoteAPIMockStore) -> AgentMockDetail {
        store.save(mock)
        store.setEnabled(isEnabled, for: mock)
        return detail(
            of: mock,
            isEnabled: isEnabled,
            isEditable: true,
            warning: nil
        )
    }

    func summary(of mock: APIMock, isEditable: Bool, store: RemoteAPIMockStore) -> AgentMockSummary {
        let response: String
        switch mock.response {
        case .http(let statusCode, _, _):
            response = "\(statusCode)"
        case .networkError(let error):
            response = "network error \(error.rawValue)"
        }
        return AgentMockSummary(
            id: mock.id,
            name: mock.name,
            group: mock.group,
            isEnabled: store.isEnabled(mock),
            method: mock.method?.rawValue ?? "ANY",
            matchKind: mock.url.kind.rawValue,
            urlPattern: mock.url.pattern,
            response: response,
            delay: mock.delay,
            isEditable: isEditable,
            warning: store.warning(for: mock)
        )
    }

    func detail(
        of mock: APIMock,
        isEnabled: Bool,
        isEditable: Bool,
        warning: String?
    ) -> AgentMockDetail {
        let redactor = settings.redactor
        var statusCode: Int?
        var headers: [String: String]?
        var body: String?
        var networkError: String?
        switch mock.response {
        case .http(let code, let responseHeaders, let responseBody):
            statusCode = code
            headers = redactor.headers(responseHeaders)
            // The Mac's copy of a mock always has its body written into it.
            if case .json(let text) = responseBody {
                body = redactor.body(text)
            }
        case .networkError(let error):
            networkError = error.rawValue
        }
        return AgentMockDetail(
            id: mock.id,
            name: mock.name,
            description: mock.description,
            group: mock.group,
            isEnabled: isEnabled,
            isEditable: isEditable,
            method: mock.method?.rawValue ?? "ANY",
            matchKind: mock.url.kind.rawValue,
            urlPattern: mock.url.pattern,
            statusCode: statusCode,
            headers: headers,
            body: body,
            networkError: networkError,
            delay: mock.delay,
            warning: warning
        )
    }
}

#endif
```

- [ ] **Step 6: Write the loopback**

`SentinelCompanionKit/Agent/MockLoopback.swift`:

```swift
//
//  MockLoopback.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation
import Sentinel
import SentinelRemote

/// Plays the device's part for mock commands: keeps the mocks, applies each command and sends the new state
/// back the way a device does. For tests, and the demo device the app's tests use.
final class MockLoopback {

    let appMocks: [APIMock]
    private(set) var localMocks: [APIMock] = []
    private(set) var enabledIDs: Set<String> = []
    private(set) var isMockingEnabled = true
    private weak var device: RemoteDevice?

    private init(device: RemoteDevice, appMocks: [APIMock]) {
        self.device = device
        self.appMocks = appMocks
    }

    /// Makes `device` send its mock commands here and accept changes, and sends it the starting mocks.
    @discardableResult
    static func attach(to device: RemoteDevice, appMocks: [APIMock] = []) -> MockLoopback {
        let loopback = MockLoopback(device: device, appMocks: appMocks)
        device.mockCommandSink = loopback.apply
        device.mockStore.isEditable = true
        loopback.publish()
        return loopback
    }

    func apply(_ command: RemoteMockCommand) {
        switch command {
        case .setMockingEnabled(let isEnabled):
            isMockingEnabled = isEnabled
        case .setEnabled(let id, let isEnabled):
            if isEnabled {
                enabledIDs.insert(id)
            } else {
                enabledIDs.remove(id)
            }
        case .save(let remoteMock):
            guard let mock = try? remoteMock.makeAPIMock() else { return }
            if let index = localMocks.firstIndex(where: { $0.id == mock.id }) {
                localMocks[index] = mock
            } else {
                localMocks.append(mock)
            }
        case .delete(let id):
            localMocks.removeAll { $0.id == id }
            enabledIDs.remove(id)
        }
        publish()
    }

    private func publish() {
        device?.handle(RemoteMessage.mocks(RemoteMock.list(appMocks: appMocks, localMocks: localMocks)))
        device?.handle(
            RemoteMessage.mockSwitches(
                RemoteMockSwitches(isMockingEnabled: isMockingEnabled, enabledIDs: enabledIDs.sorted())
            )
        )
    }
}

#endif
```

- [ ] **Step 7: Write the demo for the app's tests**

`SentinelCompanionKit/Agent/AgentDemo.swift`:

```swift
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
    @_spi(AgentTesting)
    public static func demo(settings: AgentAccessSettings) -> CompanionAgentAccess {
        let device = RemoteDevice.demo()
        return CompanionAgentAccess(settings: settings) { device }
    }
}

extension AgentAccessSettings {

    /// Settings in a throwaway defaults suite, with the token kept in memory.
    @_spi(AgentTesting)
    public static func inMemory(mode: SharingMode) -> AgentAccessSettings {
        let suiteName = "com.infinum.sentinel.companion.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
        let settings = AgentAccessSettings(defaults: defaults, tokenStore: AgentMemoryTokenStore())
        settings.mode = mode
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
```

- [ ] **Step 8: Run the tests**

Run: `swift test --filter CompanionAgentMockTests`
Expected: 12 tests pass.

Run: `swift test`
Expected: all pass (394 tests, 6 known issues).

Run: `xcodebuild -scheme Sentinel -destination 'generic/platform=iOS' build`
Expected: `** BUILD SUCCEEDED **` (the agent files compile to nothing on iOS, apart from the redactor).

- [ ] **Step 9: Commit**

```bash
git add Sentinel/Classes/APIMocking/Internal/APIMock+Helpers.swift SentinelCompanionKit/Agent/AgentMockValues.swift SentinelCompanionKit/Agent/CompanionAgentAccess+Mocks.swift SentinelCompanionKit/Agent/MockLoopback.swift SentinelCompanionKit/Agent/AgentDemo.swift Tests/SentinelCompanionTests/CompanionAgentMockTests.swift
git commit -m "Let AI agents change the open device's mocks through the commands the Companion's UI sends"
```

---

## Task 6: The Agent menu, the share column and the context menu

**Files:**
- Create: `SentinelCompanionKit/Agent/AgentMenu.swift`, `SentinelCompanionKit/Agent/RowSharing.swift`
- Modify: `SentinelCompanionKit/Session/TimelineTable.swift`, `SentinelCompanionKit/Session/NetworkView.swift`, `SentinelCompanionKit/Logs/LogTable.swift`, `SentinelCompanionKit/Logs/LogsView.swift`, `SentinelCompanionKit/Session/SessionView.swift`, `SentinelCompanionKit/SentinelCompanionView.swift`, `SentinelCompanion/Sources/SentinelCompanionApp.swift`

UI only; the logic it calls was tested in Tasks 3 and 4. `SentinelCompanionView` now takes the settings, so the app changes in the same commit to keep the build green. The server doesn't exist yet: with the mode on, the menu says it's starting.

- [ ] **Step 1: Write the share controls**

`SentinelCompanionKit/Agent/RowSharing.swift`:

```swift
//
//  RowSharing.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import SwiftUI

/// What a table needs to show and change its rows' sharing marks, in the Selected sharing mode.
struct RowSharing {

    let sharedIDs: Set<UUID>
    let setShared: (Bool, Set<UUID>) -> Void
    /// Marks the rows the filters show.
    let shareAllVisible: () -> Void
}

/// A row's mark in the share column.
struct ShareToggle: View {

    let isShared: Bool
    let setShared: (Bool) -> Void

    var body: some View {
        Toggle(
            "Share with Agent",
            isOn: Binding(
                get: { isShared },
                set: setShared
            )
        )
        .toggleStyle(.checkbox)
        .labelsHidden()
        .help(isShared ? "Shared with AI agents" : "Not shared with AI agents")
    }
}

/// The rows' context menu: the rows it was opened on, and every row the filters show.
struct SharingMenuItems: View {

    let ids: Set<UUID>
    let sharing: RowSharing

    var body: some View {
        if !ids.isEmpty {
            Button("Share with Agent") {
                sharing.setShared(true, ids)
            }
            Button("Stop Sharing") {
                sharing.setShared(false, ids)
            }
            Divider()
        }
        Button("Share All Visible", action: sharing.shareAllVisible)
    }
}

#endif
```

- [ ] **Step 2: Write the Agent menu**

`SentinelCompanionKit/Agent/AgentMenu.swift`:

```swift
//
//  AgentMenu.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import AppKit
import SwiftUI

/// The toolbar's Agent menu: what AI agents may see through the MCP server, and the server's state.
struct AgentMenu: View {

    @ObservedObject var settings: AgentAccessSettings

    var body: some View {
        Menu {
            Picker("Share with Agents", selection: $settings.mode) {
                Text("Off").tag(AgentAccessSettings.SharingMode.off)
                Text("All Requests and Messages").tag(AgentAccessSettings.SharingMode.all)
                Text("Selected Requests and Messages").tag(AgentAccessSettings.SharingMode.selected)
            }
            .pickerStyle(.inline)
            Divider()
            Text(statusText)
            settingsButton
        } label: {
            Label(title, systemImage: "sparkles")
                .labelStyle(.titleAndIcon)
        }
        .help("What AI agents can see through Sentinel Companion's MCP server")
    }
}

// MARK: - Parts

private extension AgentMenu {

    var title: String {
        switch settings.mode {
        case .off:
            return "Agent"
        case .all:
            return "Agent: All"
        case .selected:
            return "Agent: Selected"
        }
    }

    var statusText: String {
        switch settings.serverStatus {
        case .failed(let message):
            return "The server couldn't start: \(message)"
        case .listening(let port):
            return "Listening on 127.0.0.1:\(port)"
        case .starting, .stopped:
            return settings.mode == .off ? "The server is off." : "Starting the server…"
        }
    }

    @ViewBuilder
    var settingsButton: some View {
        if #available(macOS 14, *) {
            SettingsLink {
                Text("Agent Access Settings…")
            }
        } else {
            Button("Agent Access Settings…") {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
        }
    }
}

#endif
```

- [ ] **Step 3: Add the share column to the timeline**

Replace the `TimelineTable` struct in `SentinelCompanionKit/Session/TimelineTable.swift` (everything between `#if os(macOS)` imports and the final `#endif`) with:

```swift
/// The timeline, oldest first. It follows the newest item while `followsNewest` is on.
struct TimelineTable: View {

    let items: [TimelineItem]
    @Binding var selection: TimelineItem.ID?
    let followsNewest: Bool
    /// The share column and the rows' context menu, in the Selected sharing mode.
    let sharing: RowSharing?

    var body: some View {
        table
            .contextMenu(forSelectionType: TimelineItem.ID.self) { ids in
                if let sharing {
                    SharingMenuItems(ids: ids, sharing: sharing)
                }
            }
            .background(
                NewestRowScroller(
                    newestID: items.last?.id,
                    isEnabled: followsNewest
                )
            )
    }
}

// MARK: - Parts

private extension TimelineTable {

    /// Two tables rather than one with a column that comes and goes, which a table can't have on macOS 13.
    @ViewBuilder
    var table: some View {
        if let sharing {
            Table(items, selection: $selection) {
                TableColumn("Share") { item in
                    ShareToggle(isShared: sharing.sharedIDs.contains(item.id)) { isShared in
                        sharing.setShared(isShared, [item.id])
                    }
                }
                .width(44)
                columns
            }
        } else {
            Table(items, selection: $selection) {
                columns
            }
        }
    }

    @TableColumnBuilder<TimelineItem, Never>
    var columns: some TableColumnContent<TimelineItem, Never> {
        TableColumn("Time") { item in
            Text(item.date, format: Date.FormatStyle().hour().minute().second())
                .monospacedDigit()
                .foregroundColor(.secondary)
        }
        .width(min: 64, ideal: 76, max: 100)

        TableColumn("Status") { item in
            Text(item.statusText)
                .foregroundColor(item.statusColor)
        }
        .width(min: 44, ideal: 56, max: 80)

        TableColumn("Method") { item in
            Text(item.kind)
                .font(.system(.body, design: .monospaced))
        }
        .width(min: 50, ideal: 64, max: 90)

        TableColumn("URL") { item in
            HStack(spacing: 6) {
                if item.isMocked {
                    Text("MOCK")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange.opacity(0.3)))
                }
                Text(item.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }
}
```

In `SentinelCompanionKit/Session/NetworkView.swift`, add the property after `@Binding var editor: APIMockEditorRoute?`:

```swift
    /// The share column and context menu, in the Selected sharing mode.
    let sharing: RowSharing?
```

and pass it to the table, replacing

```swift
                TimelineTable(
                    items: visibleItems,
                    selection: $selectedID,
                    // A selection the filters hide isn't being read, so it doesn't hold the timeline still.
                    followsNewest: !device.timeline.isPaused && !visibleItems.contains { $0.id == selectedID }
                )
```

with

```swift
                TimelineTable(
                    items: visibleItems,
                    selection: $selectedID,
                    // A selection the filters hide isn't being read, so it doesn't hold the timeline still.
                    followsNewest: !device.timeline.isPaused && !visibleItems.contains { $0.id == selectedID },
                    sharing: sharing
                )
```

- [ ] **Step 4: Add the share column to the logs**

Replace the `LogTable` struct in `SentinelCompanionKit/Logs/LogTable.swift` (keep `LogLevelTag` below it as it is) with:

```swift
/// The log messages, oldest first. It follows the newest message while `followsNewest` is on.
struct LogTable: View {

    let messages: [RemoteLogMessage]
    @Binding var selection: RemoteLogMessage.ID?
    let followsNewest: Bool
    /// The share column and the rows' context menu, in the Selected sharing mode.
    let sharing: RowSharing?

    var body: some View {
        table
            .contextMenu(forSelectionType: RemoteLogMessage.ID.self) { ids in
                if let sharing {
                    SharingMenuItems(ids: ids, sharing: sharing)
                }
            }
            .background(
                NewestRowScroller(
                    newestID: messages.last?.id,
                    isEnabled: followsNewest
                )
            )
    }
}

// MARK: - Parts

private extension LogTable {

    /// Two tables rather than one with a column that comes and goes, which a table can't have on macOS 13.
    @ViewBuilder
    var table: some View {
        if let sharing {
            Table(messages, selection: $selection) {
                TableColumn("Share") { message in
                    ShareToggle(isShared: sharing.sharedIDs.contains(message.id)) { isShared in
                        sharing.setShared(isShared, [message.id])
                    }
                }
                .width(44)
                columns
            }
        } else {
            Table(messages, selection: $selection) {
                columns
            }
        }
    }

    @TableColumnBuilder<RemoteLogMessage, Never>
    var columns: some TableColumnContent<RemoteLogMessage, Never> {
        TableColumn("Time") { message in
            Text(message.createdAt, format: Date.FormatStyle.logTime)
                .monospacedDigit()
                .foregroundColor(.secondary)
        }
        .width(
            min: 84,
            ideal: 100,
            max: 120
        )

        TableColumn("Level") { message in
            LogLevelTag(level: message.level)
        }
        .width(
            min: 64,
            ideal: 72,
            max: 90
        )

        TableColumn("Label") { message in
            Text(message.label)
                .lineLimit(1)
                .foregroundColor(.secondary)
        }
        .width(
            min: 60,
            ideal: 90,
            max: 160
        )

        TableColumn("Message") { message in
            Text(message.summary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}
```

In `SentinelCompanionKit/Logs/LogsView.swift`, add after `@Binding var fraction: CGFloat`:

```swift
    /// The share column and context menu, in the Selected sharing mode.
    let sharing: RowSharing?
```

and replace

```swift
            LogTable(
                messages: visibleMessages,
                selection: $selectedID,
                // A selection the filters hide isn't being read, so it doesn't hold the table still.
                followsNewest: !device.logs.isPaused && !visibleMessages.contains { $0.id == selectedID }
            )
```

with

```swift
            LogTable(
                messages: visibleMessages,
                selection: $selectedID,
                // A selection the filters hide isn't being read, so it doesn't hold the table still.
                followsNewest: !device.logs.isPaused && !visibleMessages.contains { $0.id == selectedID },
                sharing: sharing
            )
```

- [ ] **Step 5: Wire the session view**

In `SentinelCompanionKit/Session/SessionView.swift`:

1. After `@ObservedObject var mockStore: RemoteAPIMockStore`, add:

   ```swift
       @ObservedObject var agentSettings: AgentAccessSettings
   ```

2. Replace the two views in `body`:

   ```swift
               case .network:
                   NetworkView(
                       device: device,
                       mockStore: mockStore,
                       filter: networkFilter,
                       selectedID: $selectedRequestID,
                       fraction: $networkFraction,
                       editor: $editor,
                       sharing: requestSharing
                   )
               case .logs:
                   LogsView(
                       device: device,
                       filter: logFilter,
                       selectedID: $selectedMessageID,
                       fraction: $logsFraction,
                       sharing: messageSharing
                   )
   ```

3. In the `.primaryAction` toolbar group, after the Mocks button's `.popover { ... }`, add:

   ```swift
                   AgentMenu(settings: agentSettings)
   ```

4. Add at the end of the `// MARK: - Shown view` extension:

   ```swift
       /// The Network view's share controls, in the Selected sharing mode.
       var requestSharing: RowSharing? {
           guard agentSettings.mode == .selected else { return nil }
           let device = device
           let filter = networkFilter
           return RowSharing(
               sharedIDs: device.sharedRequestIDs,
               setShared: { device.setShared($0, requests: $1) },
               shareAllVisible: { device.shareVisibleRequests(matching: filter) }
           )
       }

       /// The Logs view's share controls, in the Selected sharing mode.
       var messageSharing: RowSharing? {
           guard agentSettings.mode == .selected else { return nil }
           let device = device
           let filter = logFilter
           return RowSharing(
               sharedIDs: device.sharedMessageIDs,
               setShared: { device.setShared($0, messages: $1) },
               shareAllVisible: { device.shareVisibleMessages(matching: filter) }
           )
       }
   ```

- [ ] **Step 6: Take the settings in the window**

Replace `SentinelCompanionKit/SentinelCompanionView.swift`'s public struct and `CompanionWindow`'s properties and session view:

```swift
/// The window of Sentinel Companion: the connect view until a device is opened, then that device's session.
/// One device at a time. Showing it starts listening for devices. The devices and the open session outlive
/// the view, so a window that is closed and opened again carries on where it was.
public struct SentinelCompanionView: View {

    private let agentSettings: AgentAccessSettings

    /// - Parameter agentSettings: What AI agents may see through the app's MCP server. The toolbar's Agent
    ///   menu and the tables' share column change it.
    public init(agentSettings: AgentAccessSettings) {
        self.agentSettings = agentSettings
    }

    public var body: some View {
        CompanionWindow(
            model: CompanionWindowModel.shared,
            server: CompanionWindowModel.shared.server,
            agentSettings: agentSettings
        )
    }
}

// MARK: - Window

private struct CompanionWindow: View {

    @ObservedObject var model: CompanionWindowModel
    @ObservedObject var server: RemoteDeviceServer
    let agentSettings: AgentAccessSettings

    var body: some View {
        Group {
            if let device = model.openDevice, !model.isChoosingDevice {
                SessionView(
                    device: device,
                    mockStore: device.mockStore,
                    agentSettings: agentSettings,
                    waitingDeviceCount: waitingDeviceCount,
                    switchDevice: model.chooseDevice
                )
                .id(device.id)
```

(The rest of `CompanionWindow` stays as it is.)

- [ ] **Step 7: Give the window the settings in the app**

Replace `SentinelCompanion/Sources/SentinelCompanionApp.swift` with:

```swift
//
//  SentinelCompanionApp.swift
//  SentinelCompanion
//
//  Created by Nikola Simunko on 13.10.2026..
//

import SwiftUI
import SentinelCompanionKit

@main
struct SentinelCompanionApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // A single window, as the app shows one device at a time.
        Window("Sentinel Companion", id: "main") {
            SentinelCompanionView(agentSettings: appDelegate.agentSettings)
                .frame(minWidth: 860, minHeight: 520)
        }
    }
}

// MARK: - App delegate

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {

    /// What AI agents may see, shared by the window and the settings.
    let agentSettings = AgentAccessSettings()

    /// Devices stay connected with the window closed; the Dock icon or the Window menu opens it again.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
```

- [ ] **Step 8: Build and look**

Run: `swift test`
Expected: all pass (394 tests, 6 known issues).

Run: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

If `some TableColumnContent<TimelineItem, Never>` doesn't compile (the protocol's primary associated types need the macOS 14 SDK, which Xcode 26 has, so it should), inline `columns` into both `Table` builders instead and note it in Notes.

Run the Companion and the iOS example app on the Simulator (as in Task 13, Step 2), then check: the toolbar shows **Agent** with a sparkles icon; its menu has Off, All Requests and Messages, Selected Requests and Messages, "The server is off." and *Agent Access Settings…* (which does nothing until Task 7). Choosing *Selected* adds a **Share** checkbox column to Network and Logs; right-clicking a row offers *Share with Agent*, *Stop Sharing* and *Share All Visible*; *Clear* empties the marks of the view cleared. Choosing *All* or *Off* hides the column and the menu items, and the menu says "Starting the server…" for *All*.

- [ ] **Step 9: Commit**

```bash
git add SentinelCompanionKit/Agent/AgentMenu.swift SentinelCompanionKit/Agent/RowSharing.swift SentinelCompanionKit/Session/TimelineTable.swift SentinelCompanionKit/Session/NetworkView.swift SentinelCompanionKit/Logs/LogTable.swift SentinelCompanionKit/Logs/LogsView.swift SentinelCompanionKit/Session/SessionView.swift SentinelCompanionKit/SentinelCompanionView.swift SentinelCompanion/Sources/SentinelCompanionApp.swift
git commit -m "Choose what AI agents see from the Companion's toolbar, and mark rows to share"
```

---

## Task 7: The Agent Access settings pane

**Files:**
- Create: `SentinelCompanionKit/Agent/AgentAccessSettingsView.swift`
- Modify: `SentinelCompanion/Sources/SentinelCompanionApp.swift`

- [ ] **Step 1: Write the pane**

`SentinelCompanionKit/Agent/AgentAccessSettingsView.swift`:

```swift
//
//  AgentAccessSettingsView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import AppKit
import Sentinel
import SwiftUI

/// The Agent Access pane of Sentinel Companion's settings: the MCP server's address and token, the command that
/// adds it to Claude Code, and the redaction rules.
public struct AgentAccessSettingsView: View {

    @ObservedObject private var settings: AgentAccessSettings

    public init(settings: AgentAccessSettings) {
        _settings = ObservedObject(wrappedValue: settings)
    }

    public var body: some View {
        Form {
            Section("Server") {
                LabeledContent("Status", value: statusText)
                LabeledContent("URL") {
                    Text(settings.serverURL ?? "Not listening")
                        .textSelection(.enabled)
                }
                LabeledContent("Token") {
                    HStack {
                        Text(settings.token)
                            .font(.system(.body, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Button("Copy") {
                            copy(settings.token)
                        }
                        Button("Regenerate", action: settings.regenerateToken)
                            .help("Clients using the current token are refused from their next request.")
                    }
                }
            }
            Section("Claude Code") {
                if let command = settings.setupCommand {
                    Text(command)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                    Button("Copy Command") {
                        copy(command)
                    }
                } else {
                    Text("Choose All or Selected in the toolbar's Agent menu to start the server.")
                        .foregroundColor(.secondary)
                }
            }
            Section("Redaction") {
                Text("Values under these names are masked in everything an agent receives. Log message text is only searched for key=value and \"key\": \"value\" pairs, so a secret under another name, or in free text, isn't caught; Selected mode shares only what you've looked at.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                RuleList(title: "Header Names", names: $settings.rules.headerNames)
                RuleList(title: "Keys in Bodies, Queries and Metadata", names: $settings.rules.keys)
                Button("Reset to Defaults", action: settings.resetRules)
                    .disabled(settings.rules == AgentRedactionRules.defaults)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 640)
    }
}

// MARK: - Parts

private extension AgentAccessSettingsView {

    var statusText: String {
        switch settings.serverStatus {
        case .failed(let message):
            return "Couldn't start: \(message)"
        case .listening(let port):
            return "Listening on port \(port)"
        case .starting:
            return "Starting…"
        case .stopped:
            return "Off"
        }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - Rule list

/// An editable list of names: remove one with its button, add one by typing it.
private struct RuleList: View {

    let title: String
    @Binding var names: [String]
    @State private var newName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
            if names.isEmpty {
                Text("None")
                    .foregroundColor(.secondary)
            }
            ForEach(names, id: \.self) { name in
                HStack {
                    Text(name)
                        .font(.system(.body, design: .monospaced))
                    Spacer()
                    Button {
                        names.removeAll { $0 == name }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Remove \(name)")
                }
            }
            HStack {
                TextField("Add a name", text: $newName)
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(trimmedName.isEmpty)
            }
        }
    }

    private var trimmedName: String {
        newName.trimmingCharacters(in: .whitespaces)
    }

    private func add() {
        let name = trimmedName
        newName = ""
        guard !name.isEmpty, !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        names.append(name)
    }
}

#endif
```

- [ ] **Step 2: Add the Settings scene**

In `SentinelCompanion/Sources/SentinelCompanionApp.swift`, add after the `Window` scene in `body`:

```swift
        Settings {
            TabView {
                AgentAccessSettingsView(settings: appDelegate.agentSettings)
                    .tabItem {
                        Label("Agent Access", systemImage: "sparkles")
                    }
            }
        }
```

- [ ] **Step 3: Build and look**

Run: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

Run the Companion: ⌘, and *Agent Access Settings…* in the Agent menu open the pane; Status "Off", URL "Not listening"; Copy puts the token on the clipboard and Regenerate changes it; the Claude Code section explains how to start the server; removing and adding names works and survives a relaunch; Reset to Defaults brings back the defaults and is disabled when they're shown.

- [ ] **Step 4: Commit**

```bash
git add SentinelCompanionKit/Agent/AgentAccessSettingsView.swift SentinelCompanion/Sources/SentinelCompanionApp.swift
git commit -m "Show the agent token, setup command and redaction rules in the Companion's settings"
```

---

## Task 8: The Companion project: macOS 15, Swift 6, the MCP SDK and a test target

**Files:**
- Modify: `SentinelCompanion/SentinelCompanion.xcodeproj/project.pbxproj`, `SentinelCompanion/SentinelCompanion.xcodeproj/xcshareddata/xcschemes/SentinelCompanion.xcscheme`, `SentinelCompanion/SentinelCompanion.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` (Xcode rewrites it)
- Create: `SentinelCompanion/Tests/SDKSmokeTests.swift`

The project file is small and uses readable object IDs (`5E1A…0001` to `…0014`), so it's rewritten whole below, with new objects numbered on from `…0015`. Both groups are folder-synchronised (`PBXFileSystemSynchronizedRootGroup`), so files added under `Sources/` (including the new `Sources/MCP/`) and `Tests/` need no project change. The test target is called `SentinelCompanionAppTests`, as the package already has a `SentinelCompanionTests` target. It runs inside the app (`TEST_HOST`, `BUNDLE_LOADER`) and links nothing itself, so there is one copy of the kit and the SDK in the process.

- [ ] **Step 1: Write the smoke test**

`SentinelCompanion/Tests/SDKSmokeTests.swift`:

```swift
//
//  SDKSmokeTests.swift
//  SentinelCompanionAppTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import MCP
import Testing

/// The SDK's parts the Companion relies on, in memory. Fails first when an SDK update changes them.
@Suite("MCP SDK")
struct SDKSmokeTests {

    @Test("A tool registered on a server answers a client in memory")
    func roundTrip() async throws {
        let server = Server(name: "Smoke", version: "1.0")
        await server.addTool(
            Tool(
                name: "echo",
                description: "Echoes the text.",
                inputSchema: ["type": "object"]
            )
        ) { arguments, _ in
            CallTool.Result.text(arguments["text"]?.stringValue ?? "")
        }
        let transports = InMemoryTransport.makePair()
        try await server.start(transport: transports.server)
        let client = Client(name: "Smoke", version: "1.0")
        try await client.connect(transport: transports.client)

        let result = try await client.callTool(name: "echo", arguments: ["text": "hello"])

        #expect(result.content.compactMap(\.textValue) == ["hello"])
        #expect(!result.isError)
        await client.disconnect()
        await server.stop()
    }
}
```

- [ ] **Step 2: Rewrite the project file**

Replace `SentinelCompanion/SentinelCompanion.xcodeproj/project.pbxproj` with (tabs for indentation, as Xcode writes it):

```
// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 77;
	objects = {

/* Begin PBXBuildFile section */
		5E1A0000000000000000000C /* SentinelCompanionKit in Frameworks */ = {isa = PBXBuildFile; productRef = 5E1A0000000000000000000E /* SentinelCompanionKit */; };
		5E1A00000000000000000017 /* MCP in Frameworks */ = {isa = PBXBuildFile; productRef = 5E1A00000000000000000016 /* MCP */; };
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
		5E1A0000000000000000001E /* PBXContainerItemProxy */ = {
			isa = PBXContainerItemProxy;
			containerPortal = 5E1A00000000000000000001 /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = 5E1A00000000000000000008;
			remoteInfo = SentinelCompanion;
		};
/* End PBXContainerItemProxy section */

/* Begin PBXFileReference section */
		5E1A00000000000000000005 /* SentinelCompanion.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = SentinelCompanion.app; sourceTree = BUILT_PRODUCTS_DIR; };
		5E1A00000000000000000006 /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; };
		5E1A00000000000000000007 /* SentinelCompanion.entitlements */ = {isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = SentinelCompanion.entitlements; sourceTree = "<group>"; };
		5E1A00000000000000000019 /* SentinelCompanionAppTests.xctest */ = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = SentinelCompanionAppTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; };
/* End PBXFileReference section */

/* Begin PBXFileSystemSynchronizedRootGroup section */
		5E1A00000000000000000004 /* Sources */ = {
			isa = PBXFileSystemSynchronizedRootGroup;
			path = Sources;
			sourceTree = "<group>";
		};
		5E1A00000000000000000018 /* Tests */ = {
			isa = PBXFileSystemSynchronizedRootGroup;
			path = Tests;
			sourceTree = "<group>";
		};
/* End PBXFileSystemSynchronizedRootGroup section */

/* Begin PBXFrameworksBuildPhase section */
		5E1A0000000000000000000A /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				5E1A0000000000000000000C /* SentinelCompanionKit in Frameworks */,
				5E1A00000000000000000017 /* MCP in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
		5E1A0000000000000000001C /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		5E1A00000000000000000002 = {
			isa = PBXGroup;
			children = (
				5E1A00000000000000000004 /* Sources */,
				5E1A00000000000000000018 /* Tests */,
				5E1A00000000000000000006 /* Info.plist */,
				5E1A00000000000000000007 /* SentinelCompanion.entitlements */,
				5E1A00000000000000000003 /* Products */,
			);
			sourceTree = "<group>";
		};
		5E1A00000000000000000003 /* Products */ = {
			isa = PBXGroup;
			children = (
				5E1A00000000000000000005 /* SentinelCompanion.app */,
				5E1A00000000000000000019 /* SentinelCompanionAppTests.xctest */,
			);
			name = Products;
			sourceTree = "<group>";
		};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		5E1A00000000000000000008 /* SentinelCompanion */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = 5E1A00000000000000000012 /* Build configuration list for PBXNativeTarget "SentinelCompanion" */;
			buildPhases = (
				5E1A00000000000000000009 /* Sources */,
				5E1A0000000000000000000A /* Frameworks */,
				5E1A0000000000000000000B /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			fileSystemSynchronizedGroups = (
				5E1A00000000000000000004 /* Sources */,
			);
			name = SentinelCompanion;
			packageProductDependencies = (
				5E1A0000000000000000000E /* SentinelCompanionKit */,
				5E1A00000000000000000016 /* MCP */,
			);
			productName = SentinelCompanion;
			productReference = 5E1A00000000000000000005 /* SentinelCompanion.app */;
			productType = "com.apple.product-type.application";
		};
		5E1A0000000000000000001A /* SentinelCompanionAppTests */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = 5E1A00000000000000000020 /* Build configuration list for PBXNativeTarget "SentinelCompanionAppTests" */;
			buildPhases = (
				5E1A0000000000000000001B /* Sources */,
				5E1A0000000000000000001C /* Frameworks */,
				5E1A0000000000000000001D /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
				5E1A0000000000000000001F /* PBXTargetDependency */,
			);
			fileSystemSynchronizedGroups = (
				5E1A00000000000000000018 /* Tests */,
			);
			name = SentinelCompanionAppTests;
			packageProductDependencies = (
			);
			productName = SentinelCompanionAppTests;
			productReference = 5E1A00000000000000000019 /* SentinelCompanionAppTests.xctest */;
			productType = "com.apple.product-type.bundle.unit-test";
		};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		5E1A00000000000000000001 /* Project object */ = {
			isa = PBXProject;
			attributes = {
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 2660;
				LastUpgradeCheck = 2660;
				ORGANIZATIONNAME = Infinum;
				TargetAttributes = {
					5E1A00000000000000000008 = {
						CreatedOnToolsVersion = 26.6;
					};
					5E1A0000000000000000001A = {
						CreatedOnToolsVersion = 26.6;
						TestTargetID = 5E1A00000000000000000008;
					};
				};
			};
			buildConfigurationList = 5E1A0000000000000000000F /* Build configuration list for PBXProject "SentinelCompanion" */;
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
			);
			mainGroup = 5E1A00000000000000000002;
			minimizedProjectReferenceProxies = 1;
			packageReferences = (
				5E1A0000000000000000000D /* XCLocalSwiftPackageReference ".." */,
				5E1A00000000000000000015 /* XCRemoteSwiftPackageReference "swift-sdk" */,
			);
			preferredProjectObjectVersion = 77;
			productRefGroup = 5E1A00000000000000000003 /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				5E1A00000000000000000008 /* SentinelCompanion */,
				5E1A0000000000000000001A /* SentinelCompanionAppTests */,
			);
		};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		5E1A0000000000000000000B /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
		5E1A0000000000000000001D /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		5E1A00000000000000000009 /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
		5E1A0000000000000000001B /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		5E1A0000000000000000001F /* PBXTargetDependency */ = {
			isa = PBXTargetDependency;
			target = 5E1A00000000000000000008 /* SentinelCompanion */;
			targetProxy = 5E1A0000000000000000001E /* PBXContainerItemProxy */;
		};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
		5E1A00000000000000000010 /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_TESTABILITY = YES;
				ENABLE_USER_SCRIPT_SANDBOXING = YES;
				GCC_DYNAMIC_NO_PIC = NO;
				GCC_OPTIMIZATION_LEVEL = 0;
				GCC_PREPROCESSOR_DEFINITIONS = (
					"DEBUG=1",
					"$(inherited)",
				);
				MACOSX_DEPLOYMENT_TARGET = 15.0;
				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = macosx;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
			};
			name = Debug;
		};
		5E1A00000000000000000011 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_USER_SCRIPT_SANDBOXING = YES;
				MACOSX_DEPLOYMENT_TARGET = 15.0;
				MTL_ENABLE_DEBUG_INFO = NO;
				SDKROOT = macosx;
				SWIFT_COMPILATION_MODE = wholemodule;
			};
			name = Release;
		};
		5E1A00000000000000000013 /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_ENTITLEMENTS = SentinelCompanion.entitlements;
				CODE_SIGN_STYLE = Automatic;
				COMBINE_HIDPI_IMAGES = YES;
				CURRENT_PROJECT_VERSION = 1;
				ENABLE_HARDENED_RUNTIME = YES;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_FILE = Info.plist;
				INFOPLIST_KEY_CFBundleDisplayName = "Sentinel Companion";
				INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.developer-tools";
				INFOPLIST_KEY_NSHumanReadableCopyright = "Copyright © 2026 Infinum. All rights reserved.";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/../Frameworks",
				);
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.infinum.sentinel.companion;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 6.0;
			};
			name = Debug;
		};
		5E1A00000000000000000014 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_ENTITLEMENTS = SentinelCompanion.entitlements;
				CODE_SIGN_STYLE = Automatic;
				COMBINE_HIDPI_IMAGES = YES;
				CURRENT_PROJECT_VERSION = 1;
				ENABLE_HARDENED_RUNTIME = YES;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_FILE = Info.plist;
				INFOPLIST_KEY_CFBundleDisplayName = "Sentinel Companion";
				INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.developer-tools";
				INFOPLIST_KEY_NSHumanReadableCopyright = "Copyright © 2026 Infinum. All rights reserved.";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/../Frameworks",
				);
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.infinum.sentinel.companion;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 6.0;
			};
			name = Release;
		};
		5E1A00000000000000000021 /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				BUNDLE_LOADER = "$(TEST_HOST)";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				GENERATE_INFOPLIST_FILE = YES;
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.infinum.sentinel.companion.tests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = NO;
				SWIFT_VERSION = 6.0;
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/SentinelCompanion.app/Contents/MacOS/SentinelCompanion";
			};
			name = Debug;
		};
		5E1A00000000000000000022 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				BUNDLE_LOADER = "$(TEST_HOST)";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				GENERATE_INFOPLIST_FILE = YES;
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.infinum.sentinel.companion.tests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = NO;
				SWIFT_VERSION = 6.0;
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/SentinelCompanion.app/Contents/MacOS/SentinelCompanion";
			};
			name = Release;
		};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		5E1A0000000000000000000F /* Build configuration list for PBXProject "SentinelCompanion" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				5E1A00000000000000000010 /* Debug */,
				5E1A00000000000000000011 /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
		5E1A00000000000000000012 /* Build configuration list for PBXNativeTarget "SentinelCompanion" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				5E1A00000000000000000013 /* Debug */,
				5E1A00000000000000000014 /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
		5E1A00000000000000000020 /* Build configuration list for PBXNativeTarget "SentinelCompanionAppTests" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				5E1A00000000000000000021 /* Debug */,
				5E1A00000000000000000022 /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
/* End XCConfigurationList section */

/* Begin XCLocalSwiftPackageReference section */
		5E1A0000000000000000000D /* XCLocalSwiftPackageReference ".." */ = {
			isa = XCLocalSwiftPackageReference;
			relativePath = ..;
		};
/* End XCLocalSwiftPackageReference section */

/* Begin XCRemoteSwiftPackageReference section */
		5E1A00000000000000000015 /* XCRemoteSwiftPackageReference "swift-sdk" */ = {
			isa = XCRemoteSwiftPackageReference;
			repositoryURL = "https://github.com/modelcontextprotocol/swift-sdk.git";
			requirement = {
				kind = upToNextMajorVersion;
				minimumVersion = 1.0.0;
			};
		};
/* End XCRemoteSwiftPackageReference section */

/* Begin XCSwiftPackageProductDependency section */
		5E1A0000000000000000000E /* SentinelCompanionKit */ = {
			isa = XCSwiftPackageProductDependency;
			productName = SentinelCompanionKit;
		};
		5E1A00000000000000000016 /* MCP */ = {
			isa = XCSwiftPackageProductDependency;
			package = 5E1A00000000000000000015 /* XCRemoteSwiftPackageReference "swift-sdk" */;
			productName = MCP;
		};
/* End XCSwiftPackageProductDependency section */
	};
	rootObject = 5E1A00000000000000000001 /* Project object */;
}
```

Check it parses: `plutil -lint SentinelCompanion/SentinelCompanion.xcodeproj/project.pbxproj` prints `OK`.

What changed against the old file: `MACOSX_DEPLOYMENT_TARGET` 13.0 → 15.0 in both project configurations, `SWIFT_VERSION` 5.0 → 6.0 in both app configurations, the MCP package (`…0015`, `…0016`, `…0017`), and the test target (`…0018` to `…0022`).

- [ ] **Step 3: Add the test target to the scheme**

In `SentinelCompanion/SentinelCompanion.xcodeproj/xcshareddata/xcschemes/SentinelCompanion.xcscheme`, replace the `TestAction` element with:

```xml
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "5E1A0000000000000000001A"
               BuildableName = "SentinelCompanionAppTests.xctest"
               BlueprintName = "SentinelCompanionAppTests"
               ReferencedContainer = "container:SentinelCompanion.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
```

- [ ] **Step 4: Resolve the packages**

Run: `xcodebuild -resolvePackageDependencies -project SentinelCompanion/SentinelCompanion.xcodeproj`
Expected: `resolved source packages:` lists `swift-sdk @ 1.x.y` (1.0.0 or a later 1.x) and its dependencies (swift-system, swift-log, swift-crypto, Yams, and whatever else 1.x pins), next to Pulse. `SentinelCompanion/SentinelCompanion.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` now pins them.

Run: `git diff --exit-code Package.swift Package.resolved`
Expected: no output; the package itself didn't change.

- [ ] **Step 5: Build and test**

Run: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`. Swift 6 mode may report concurrency errors in `SentinelCompanionApp.swift`; `AppDelegate` is already `@MainActor` (Task 6), which is what they would ask for.

Run: `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS'`
Expected: `** TEST SUCCEEDED **`, 1 test.

If the bundle fails to load into the app with a code signature or library validation error (hardened runtime refusing a bundle signed to run locally), add `ENABLE_HARDENED_RUNTIME = NO;` to the app's Debug configuration only (`5E1A00000000000000000013`), keep it on for Release, and note it in Notes. If the test target can't `import MCP` (`no such module` or a missing C module such as `CSystem`), add `5E1A00000000000000000016 /* MCP */` to the test target's `packageProductDependencies` and an MCP build file to its Frameworks phase, and note it.

Run: `swift test`
Expected: all pass (394 tests, 6 known issues).

- [ ] **Step 6: Commit**

```bash
git add SentinelCompanion/SentinelCompanion.xcodeproj/project.pbxproj SentinelCompanion/SentinelCompanion.xcodeproj/xcshareddata/xcschemes/SentinelCompanion.xcscheme SentinelCompanion/SentinelCompanion.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved SentinelCompanion/Tests/SDKSmokeTests.swift
git commit -m "Build Sentinel Companion for macOS 15 in Swift 6 with the MCP Swift SDK, and give it unit tests"
```

---

## Task 9: The tools

**Files:**
- Create: `SentinelCompanion/Sources/MCP/AgentTools.swift`
- Test: `SentinelCompanion/Tests/AgentToolsTests.swift`

Each tool reads its arguments, calls `CompanionAgentAccess` on the main actor and answers with JSON text (camelCase keys, sorted, pretty-printed). Failures the agent can act on are error results with the facade's sentence; bad arguments are thrown as `MCPError.invalidParams`, which the SDK rethrows as a JSON-RPC error (an error of any other type would become an error result). The tests run every tool through the SDK's `InMemoryTransport` against `CompanionAgentAccess.demo(settings:)`.

- [ ] **Step 1: Write the failing tests**

`SentinelCompanion/Tests/AgentToolsTests.swift`:

```swift
//
//  AgentToolsTests.swift
//  SentinelCompanionAppTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import MCP
@_spi(AgentTesting) import SentinelCompanionKit
import Testing
@testable import SentinelCompanion

@MainActor
@Suite("Agent tools")
struct AgentToolsTests {

    @Test("Every tool is offered")
    func listed() async throws {
        let connection = try await connect()

        let names = try await connection.client.listTools().tools.map(\.name)

        #expect(Set(names) == [
            "get_device",
            "list_requests",
            "get_request",
            "get_request_body",
            "list_log_messages",
            "get_log_message",
            "list_mocks",
            "get_mock",
            "create_mock",
            "create_mock_from_request",
            "update_mock",
            "set_mock_enabled",
            "set_mocking_enabled",
            "delete_mock"
        ])
    }

    @Test("get_device describes the open device")
    func device() async throws {
        let connection = try await connect()

        let result = try await connection.client.callTool(name: "get_device")
        let device = try decode(DeviceAnswer.self, from: result)

        #expect(device.appName == "Demo App")
        #expect(device.requestCount == 4)
        #expect(device.sharingMode == "all")
    }

    @Test("list_requests lists newest first with secrets in URLs masked")
    func listRequests() async throws {
        let connection = try await connect()

        let page = try await requests(connection)

        #expect(page.items.map(\.url).last == "https://api.example.com/v1/search?q=shoes&token=•••• (redacted, 10 characters)")
        #expect(page.items.first?.url == "https://api.example.com/v1/orders")
        #expect(page.more == 0)
        let errors = try await connection.client.callTool(
            name: "list_requests",
            arguments: ["errors_only": true]
        )
        #expect(try decode(Page<RequestRow>.self, from: errors).items.map(\.url) == ["https://api.example.com/v1/orders"])
    }

    @Test("get_request masks headers and leaves the body out; get_request_body masks the body")
    func requestAndBody() async throws {
        let connection = try await connect()
        let page = try await requests(connection)
        let login = try #require(page.items.first { $0.url.hasSuffix("/login") })

        let detail = try await connection.client.callTool(
            name: "get_request",
            arguments: ["id": .string(login.id)]
        )
        let body = try await connection.client.callTool(
            name: "get_request_body",
            arguments: [
                "id": .string(login.id),
                "part": "request"
            ]
        )

        #expect(!text(of: detail).contains("hunter2"))
        #expect(!text(of: detail).contains("demo-access"))
        #expect(text(of: body).contains("password"))
        #expect(!text(of: body).contains("hunter2"))
    }

    @Test("In Selected mode nothing unmarked is shared")
    func selected() async throws {
        let connection = try await connect(mode: .selected)
        let id = UUID().uuidString

        let page = try await requests(connection)
        let result = try await connection.client.callTool(
            name: "get_request",
            arguments: ["id": .string(id)]
        )

        #expect(page.items.isEmpty)
        #expect(result.isError)
        #expect(text(of: result) == "Request \(id) isn't shared.")
    }

    @Test("Bad arguments are protocol errors, not results")
    func badArguments() async throws {
        let connection = try await connect()

        await #expect(throws: (any Error).self) {
            try await connection.client.callTool(name: "get_request")
        }
        await #expect(throws: (any Error).self) {
            try await connection.client.callTool(
                name: "list_requests",
                arguments: ["status": "4xx"]
            )
        }
        await #expect(throws: (any Error).self) {
            try await connection.client.callTool(
                name: "get_request_body",
                arguments: [
                    "id": .string(UUID().uuidString),
                    "part": "headers"
                ]
            )
        }
    }

    @Test("Log messages are listed and read with secrets masked")
    func logMessages() async throws {
        let connection = try await connect()

        let list = try await connection.client.callTool(
            name: "list_log_messages",
            arguments: ["min_level": "warning"]
        )
        let page = try decode(Page<MessageRow>.self, from: list)
        let id = try #require(page.items.first?.id)
        let detail = try await connection.client.callTool(
            name: "get_log_message",
            arguments: ["id": .string(id)]
        )

        #expect(page.items.count == 1)
        #expect(!text(of: list).contains("demo-refresh"))
        #expect(!text(of: detail).contains("demo-token"))
        #expect(text(of: detail).contains("Home"))
    }

    @Test("Mocks are created, changed, switched and deleted")
    func mocks() async throws {
        let connection = try await connect()
        let client = connection.client

        let created = try await client.callTool(
            name: "create_mock",
            arguments: [
                "name": "Login fails",
                "method": "POST",
                "url_pattern": "/v1/login",
                "status_code": 401,
                "body": #"{"error":"expired"}"#
            ]
        )
        let mock = try decode(MockRow.self, from: created)
        let updated = try await client.callTool(
            name: "update_mock",
            arguments: [
                "id": .string(mock.id),
                "status_code": 403
            ]
        )
        let switched = try await client.callTool(
            name: "set_mock_enabled",
            arguments: [
                "id": .string(mock.id),
                "enabled": false
            ]
        )
        let listed = try decode(MockList.self, from: try await client.callTool(name: "list_mocks"))
        let deleted = try await client.callTool(
            name: "delete_mock",
            arguments: ["id": .string(mock.id)]
        )
        let afterDelete = try decode(MockList.self, from: try await client.callTool(name: "list_mocks"))

        #expect(!created.isError)
        #expect(text(of: updated).contains("403"))
        #expect(text(of: switched).contains(#""isEnabled" : false"#))
        #expect(listed.mocks.map(\.name) == ["Login fails", "Products"])
        #expect(text(of: deleted) == "Deleted the mock Login fails.")
        #expect(afterDelete.mocks.map(\.name) == ["Products"])
    }

    @Test("A mock can start from a captured request, and code-defined mocks can't be deleted")
    func mockFromRequestAndCodeMock() async throws {
        let connection = try await connect()
        let client = connection.client
        let page = try await requests(connection)
        let login = try #require(page.items.first { $0.url.hasSuffix("/login") })

        let created = try await client.callTool(
            name: "create_mock_from_request",
            arguments: ["request_id": .string(login.id)]
        )
        let list = try decode(MockList.self, from: try await client.callTool(name: "list_mocks"))
        let products = try #require(list.mocks.first { !$0.isEditable })
        let refused = try await client.callTool(
            name: "delete_mock",
            arguments: ["id": .string(products.id)]
        )
        let mockingOff = try await client.callTool(
            name: "set_mocking_enabled",
            arguments: ["enabled": false]
        )

        #expect(!created.isError)
        #expect(list.mocks.map(\.name) == ["POST /v1/login", "Products"])
        #expect(refused.isError)
        #expect(text(of: refused) == "This mock is defined in the app's code and can only be switched on or off.")
        #expect(text(of: mockingOff) == "Mocking is off.")
    }

    @Test("Sharing switched off answers with an error result")
    func sharingOff() async throws {
        let connection = try await connect()
        connection.settings.mode = .off

        let result = try await connection.client.callTool(name: "list_mocks")

        #expect(result.isError)
        #expect(text(of: result) == "Sharing with agents is off in Sentinel Companion.")
    }

    // MARK: - Helpers

    private struct Connection {
        let client: Client
        let server: Server
        let settings: AgentAccessSettings
    }

    private func connect(mode: AgentAccessSettings.SharingMode = .all) async throws -> Connection {
        let settings = AgentAccessSettings.inMemory(mode: mode)
        let access = CompanionAgentAccess.demo(settings: settings)
        let server = Server(name: "Test", version: "1.0")
        await AgentTools.register(on: server, access: access)
        let transports = InMemoryTransport.makePair()
        try await server.start(transport: transports.server)
        let client = Client(name: "Tests", version: "1.0")
        try await client.connect(transport: transports.client)
        return Connection(
            client: client,
            server: server,
            settings: settings
        )
    }

    private func requests(_ connection: Connection) async throws -> Page<RequestRow> {
        try decode(Page<RequestRow>.self, from: try await connection.client.callTool(name: "list_requests"))
    }

    private func text(of result: CallTool.Result) -> String {
        result.content.compactMap(\.textValue).joined()
    }

    private func decode<Answer: Decodable>(_ type: Answer.Type, from result: CallTool.Result) throws -> Answer {
        try JSONDecoder().decode(type, from: Data(text(of: result).utf8))
    }
}

// MARK: - Answers

private struct Page<Item: Decodable>: Decodable {
    let items: [Item]
    let more: Int
}

private struct RequestRow: Decodable {
    let id: String
    let url: String
}

private struct MessageRow: Decodable {
    let id: String
}

private struct DeviceAnswer: Decodable {
    let appName: String
    let requestCount: Int
    let sharingMode: String
}

private struct MockRow: Decodable {
    let id: String
    let name: String
    let isEditable: Bool
}

private struct MockList: Decodable {
    let isMockingEnabled: Bool
    let mocks: [MockRow]
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' -only-testing:SentinelCompanionAppTests/AgentToolsTests`
Expected: the build fails with `cannot find 'AgentTools' in scope`.

- [ ] **Step 3: Write the tools**

`SentinelCompanion/Sources/MCP/AgentTools.swift`:

```swift
//
//  AgentTools.swift
//  SentinelCompanion
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import MCP
import SentinelCompanionKit

/// The tools Sentinel Companion offers AI agents. Each one turns its arguments into a call on
/// ``CompanionAgentAccess`` and the answer into JSON text, and keeps no state. A failure the agent can act on
/// is an error result; only bad arguments are JSON-RPC errors.
enum AgentTools {

    static let instructions = """
        Sentinel Companion shows the network requests and log messages of an app running on a device or in the \
        Simulator, and manages the app's API mocks. You see only what the developer chose to share, with secrets \
        masked as "•••• (redacted, N characters)". List requests and log messages first, then read the ones you \
        need by ID. Fetch a body with get_request_body only when the headers and status aren't enough.
        """

    static func register(on server: Server, access: CompanionAgentAccess) async {
        for tool in all {
            let run = tool.run
            await server.addTool(tool.definition) { arguments, _ in
                try await run(AgentArguments(arguments), access)
            }
        }
    }
}

// MARK: - Running

/// A tool's definition and what it does.
struct AgentTool: Sendable {
    let definition: Tool
    let run: @Sendable (AgentArguments, CompanionAgentAccess) async throws -> CallTool.Result
}

extension AgentTools {

    /// Runs `body` on the main actor, where the facade lives, and turns its answer into text or its error into
    /// an error result. A bad argument is thrown as `invalidParams`.
    static func answer<Answer: Encodable & Sendable>(
        _ access: CompanionAgentAccess,
        _ body: @escaping @MainActor @Sendable (CompanionAgentAccess) throws -> Answer
    ) async throws -> CallTool.Result {
        do {
            let answer = try await MainActor.run {
                try body(access)
            }
            return CallTool.Result.text(try encode(answer))
        } catch let error as AgentAccessError {
            if error.isInvalidArgument {
                throw MCPError.invalidParams(error.message)
            }
            return CallTool.Result.error(error.message)
        }
    }

    /// A sentence as it is; anything else as JSON.
    static func encode(_ answer: some Encodable) throws -> String {
        if let text = answer as? String {
            return text
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(answer), as: UTF8.self)
    }
}

// MARK: - Tools

extension AgentTools {

    static let all: [AgentTool] = [
        getDevice,
        listRequests,
        getRequest,
        getRequestBody,
        listLogMessages,
        getLogMessage,
        listMocks,
        getMock,
        createMock,
        createMockFromRequest,
        updateMock,
        setMockEnabled,
        setMockingEnabled,
        deleteMock
    ]

    static let getDevice = AgentTool(
        definition: Tool(
            name: "get_device",
            description: "The app and device open in Sentinel Companion: names, versions, whether it's connected, how many requests and log messages were captured and are shared, whether the view is paused and whether API mocking is on.",
            inputSchema: AgentSchema.object([:]),
            annotations: [.readOnly]
        ),
        run: { _, access in
            try await AgentTools.answer(access) { try $0.device() }
        }
    )

    static let listRequests = AgentTool(
        definition: Tool(
            name: "list_requests",
            description: "The captured network requests, newest first: ID, time, method, URL, status or error, duration, response size and the mock that answered. No headers or bodies. Says how many more match than were returned.",
            inputSchema: AgentSchema.object([
                "method": AgentSchema.string("Only this HTTP method, such as GET."),
                "host": AgentSchema.string("Only this host, such as api.example.com."),
                "path_contains": AgentSchema.string("Only URLs whose path contains this text."),
                "status": AgentSchema.string("A status code such as 404, or a range such as 400-499."),
                "errors_only": AgentSchema.boolean("Only requests that failed or answered 400 or more."),
                "mocked_only": AgentSchema.boolean("Only requests an API mock answered."),
                "search": AgentSchema.string("Text to find in the method or URL. Bodies aren't searched."),
                "since": AgentSchema.string("An ISO 8601 time, or the ID of a request to list the ones after."),
                "limit": AgentSchema.integer("How many to return; 50 by default, at most 200.")
            ]),
            annotations: [.readOnly]
        ),
        run: { arguments, access in
            let query = try arguments.requestQuery()
            return try await AgentTools.answer(access) { try $0.requests(query) }
        }
    )

    static let getRequest = AgentTool(
        definition: Tool(
            name: "get_request",
            description: "One request's headers, timing, body sizes and content types, error, and a cURL command without the body. Bodies aren't included; use get_request_body.",
            inputSchema: AgentSchema.object(
                ["id": AgentSchema.string("The request's ID from list_requests.")],
                required: ["id"]
            ),
            annotations: [.readOnly]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            return try await AgentTools.answer(access) { try $0.request(id: id) }
        }
    )

    static let getRequestBody = AgentTool(
        definition: Tool(
            name: "get_request_body",
            description: "One body of a request, the request's or the response's, as text with JSON pretty-printed; a binary body is described instead. Fetch a body only when the headers and status from get_request aren't enough, and keep max_bytes small.",
            inputSchema: AgentSchema.object(
                [
                    "id": AgentSchema.string("The request's ID from list_requests."),
                    "part": AgentSchema.enumeration(["request", "response"], "Which body."),
                    "max_bytes": AgentSchema.integer("Where to cut the body off; 16384 by default, at most 1048576.")
                ],
                required: ["id", "part"]
            ),
            annotations: [.readOnly]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            let part = try arguments.bodyPart()
            let maxBytes = try arguments.int("max_bytes")
            return try await AgentTools.answer(access) {
                try $0.requestBody(
                    id: id,
                    part: part,
                    maxBytes: maxBytes
                )
            }
        }
    )

    static let listLogMessages = AgentTool(
        definition: Tool(
            name: "list_log_messages",
            description: "The app's captured log messages, newest first: ID, time, level, label and the first 300 characters of the text. Says how many more match than were returned.",
            inputSchema: AgentSchema.object([
                "min_level": AgentSchema.enumeration(
                    ["trace", "debug", "info", "notice", "warning", "error", "critical"],
                    "Only messages at this level or above."
                ),
                "label": AgentSchema.string("Only messages with this label."),
                "search": AgentSchema.string("Text to find in the message or its label."),
                "since": AgentSchema.string("An ISO 8601 time, or the ID of a message to list the ones after."),
                "limit": AgentSchema.integer("How many to return; 50 by default, at most 200.")
            ]),
            annotations: [.readOnly]
        ),
        run: { arguments, access in
            let query = try arguments.logQuery()
            return try await AgentTools.answer(access) { try $0.logMessages(query) }
        }
    )

    static let getLogMessage = AgentTool(
        definition: Tool(
            name: "get_log_message",
            description: "One log message: its whole text, its metadata, and the file, line and function it was logged from.",
            inputSchema: AgentSchema.object(
                ["id": AgentSchema.string("The message's ID from list_log_messages.")],
                required: ["id"]
            ),
            annotations: [.readOnly]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            return try await AgentTools.answer(access) { try $0.logMessage(id: id) }
        }
    )

    static let listMocks = AgentTool(
        definition: Tool(
            name: "list_mocks",
            description: "The app's API mocks: ID, name, group, whether it's on, method, URL pattern, response, delay and whether it can be edited (mocks defined in the app's code can only be switched on or off); and whether mocking is on at all.",
            inputSchema: AgentSchema.object([:]),
            annotations: [.readOnly]
        ),
        run: { _, access in
            try await AgentTools.answer(access) { try $0.mocks() }
        }
    )

    static let getMock = AgentTool(
        definition: Tool(
            name: "get_mock",
            description: "One mock with its response headers and body.",
            inputSchema: AgentSchema.object(
                ["id": AgentSchema.string("The mock's ID from list_mocks.")],
                required: ["id"]
            ),
            annotations: [.readOnly]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            return try await AgentTools.answer(access) { try $0.mock(id: id) }
        }
    )

    static let createMock = AgentTool(
        definition: Tool(
            name: "create_mock",
            description: "Creates an API mock on the device: it answers requests whose method and URL match with the given status, headers and body, or fails them with a network error, after the delay. It starts on unless enabled is false, and switches off mocks for the same endpoint.",
            inputSchema: AgentSchema.object(AgentSchema.mockProperties, required: ["name", "url_pattern"])
        ),
        run: { arguments, access in
            let fields = try arguments.mockFields()
            return try await AgentTools.answer(access) { try $0.createMock(fields) }
        }
    )

    static let createMockFromRequest = AgentTool(
        definition: Tool(
            name: "create_mock_from_request",
            description: "Creates a mock that answers like a captured request was answered: the same method and path, status, headers and full response body, which you don't need to fetch first. Any field given overrides the captured one.",
            inputSchema: AgentSchema.object(
                AgentSchema.mockProperties.merging(
                    ["request_id": AgentSchema.string("The request's ID from list_requests.")]
                ) { _, new in new },
                required: ["request_id"]
            )
        ),
        run: { arguments, access in
            let requestID = try arguments.requiredString("request_id")
            let fields = try arguments.mockFields()
            return try await AgentTools.answer(access) { try $0.createMock(fromRequest: requestID, fields: fields) }
        }
    )

    static let updateMock = AgentTool(
        definition: Tool(
            name: "update_mock",
            description: "Changes the fields given of a mock made on the device; the others keep their values. A header or body still holding a masked value keeps its real value.",
            inputSchema: AgentSchema.object(
                AgentSchema.mockProperties.merging(
                    ["id": AgentSchema.string("The mock's ID from list_mocks.")]
                ) { _, new in new },
                required: ["id"]
            )
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            let fields = try arguments.mockFields()
            return try await AgentTools.answer(access) { try $0.updateMock(id: id, fields: fields) }
        }
    )

    static let setMockEnabled = AgentTool(
        definition: Tool(
            name: "set_mock_enabled",
            description: "Switches one mock on or off. Switching one on switches off the mocks for the same endpoint.",
            inputSchema: AgentSchema.object(
                [
                    "id": AgentSchema.string("The mock's ID from list_mocks."),
                    "enabled": AgentSchema.boolean("On or off.")
                ],
                required: ["id", "enabled"]
            )
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            let isEnabled = try arguments.requiredBool("enabled")
            return try await AgentTools.answer(access) { try $0.setMockEnabled(id: id, isEnabled: isEnabled) }
        }
    )

    static let setMockingEnabled = AgentTool(
        definition: Tool(
            name: "set_mocking_enabled",
            description: "Switches API mocking on or off as a whole; while it's off, no mock answers.",
            inputSchema: AgentSchema.object(
                ["enabled": AgentSchema.boolean("On or off.")],
                required: ["enabled"]
            )
        ),
        run: { arguments, access in
            let isEnabled = try arguments.requiredBool("enabled")
            return try await AgentTools.answer(access) { try $0.setMockingEnabled(isEnabled) }
        }
    )

    static let deleteMock = AgentTool(
        definition: Tool(
            name: "delete_mock",
            description: "Deletes a mock made on the device. Mocks defined in the app's code can't be deleted.",
            inputSchema: AgentSchema.object(
                ["id": AgentSchema.string("The mock's ID from list_mocks.")],
                required: ["id"]
            ),
            annotations: [.destructive]
        ),
        run: { arguments, access in
            let id = try arguments.requiredString("id")
            return try await AgentTools.answer(access) { try $0.deleteMock(id: id) }
        }
    )
}

// MARK: - Schemas

/// The pieces of the tools' input schemas.
enum AgentSchema {

    static let mockProperties: [String: Value] = [
        "name": string("The name shown in the mock list."),
        "group": string("The group the mock is listed in; empty for none."),
        "method": string("ANY, GET, POST, PUT, PATCH, DELETE, HEAD or OPTIONS. ANY by default."),
        "match_kind": enumeration(["wildcard", "regex"], "How url_pattern matches; wildcard by default."),
        "url_pattern": string("A wildcard pattern matching the end of the URL, where * stands for any text, such as /api/v2/products*; or a regular expression matched anywhere in the URL."),
        "status_code": integer("The response's status, 100 to 599; 200 by default."),
        "headers": stringMap("The response's headers."),
        "body": string("The response's body, usually JSON."),
        "network_error": enumeration(
            [
                "notConnectedToInternet",
                "timedOut",
                "cannotConnectToHost",
                "cannotFindHost",
                "networkConnectionLost",
                "secureConnectionFailed"
            ],
            "Fail the request with this error instead of answering; not together with status_code."
        ),
        "delay": number("Seconds to wait before answering, 0 to 3600."),
        "enabled": boolean("Whether the mock is on; on by default for a new mock.")
    ]

    static func object(_ properties: [String: Value], required: [String] = []) -> Value {
        var schema: [String: Value] = [
            "type": Value.string("object"),
            "properties": Value.object(properties)
        ]
        if !required.isEmpty {
            schema["required"] = Value.array(required.map(Value.string))
        }
        return Value.object(schema)
    }

    static func string(_ description: String) -> Value {
        property("string", description)
    }

    static func integer(_ description: String) -> Value {
        property("integer", description)
    }

    static func number(_ description: String) -> Value {
        property("number", description)
    }

    static func boolean(_ description: String) -> Value {
        property("boolean", description)
    }

    static func enumeration(_ cases: [String], _ description: String) -> Value {
        Value.object([
            "type": Value.string("string"),
            "enum": Value.array(cases.map(Value.string)),
            "description": Value.string(description)
        ])
    }

    static func stringMap(_ description: String) -> Value {
        Value.object([
            "type": Value.string("object"),
            "additionalProperties": Value.object(["type": Value.string("string")]),
            "description": Value.string(description)
        ])
    }

    private static func property(_ type: String, _ description: String) -> Value {
        Value.object([
            "type": Value.string(type),
            "description": Value.string(description)
        ])
    }
}

// MARK: - Arguments

/// A tool call's arguments. A missing required argument, or one of the wrong type, is `invalidParams` naming it.
struct AgentArguments: Sendable {

    let values: [String: Value]

    init(_ values: [String: Value]) {
        self.values = values
    }

    func string(_ name: String) throws -> String? {
        guard let value = present(name) else { return nil }
        guard let string = value.stringValue else { throw Self.wrongType(name, "a string") }
        return string
    }

    func requiredString(_ name: String) throws -> String {
        guard let string = try string(name) else { throw MCPError.invalidParams("\(name) is required.") }
        return string
    }

    func int(_ name: String) throws -> Int? {
        guard let value = present(name) else { return nil }
        if let int = value.intValue {
            return int
        }
        // Some clients send every number as a double.
        if let double = value.doubleValue, double.rounded() == double, abs(double) < 1e15 {
            return Int(double)
        }
        throw Self.wrongType(name, "a whole number")
    }

    func double(_ name: String) throws -> Double? {
        guard let value = present(name) else { return nil }
        guard let number = value.numberValue else { throw Self.wrongType(name, "a number") }
        return number
    }

    func bool(_ name: String) throws -> Bool? {
        guard let value = present(name) else { return nil }
        guard let bool = value.boolValue else { throw Self.wrongType(name, "true or false") }
        return bool
    }

    func requiredBool(_ name: String) throws -> Bool {
        guard let bool = try bool(name) else { throw MCPError.invalidParams("\(name) is required.") }
        return bool
    }

    func stringMap(_ name: String) throws -> [String: String]? {
        guard let value = present(name) else { return nil }
        guard let object = value.objectValue else { throw Self.wrongType(name, "an object of strings") }
        var map: [String: String] = [:]
        for (key, value) in object {
            guard let string = value.stringValue else { throw Self.wrongType("\(name).\(key)", "a string") }
            map[key] = string
        }
        return map
    }

    /// The argument, or `nil` when it's missing or `null`.
    private func present(_ name: String) -> Value? {
        guard let value = values[name], !value.isNull else { return nil }
        return value
    }

    private static func wrongType(_ name: String, _ expected: String) -> MCPError {
        MCPError.invalidParams("\(name) must be \(expected).")
    }
}

extension AgentArguments {

    func requestQuery() throws -> AgentRequestQuery {
        var query = AgentRequestQuery()
        query.method = try string("method")
        query.host = try string("host")
        query.pathContains = try string("path_contains")
        // A code may come as a number.
        if let code = values["status"]?.intValue {
            query.status = String(code)
        } else {
            query.status = try string("status")
        }
        query.errorsOnly = try bool("errors_only") ?? false
        query.mockedOnly = try bool("mocked_only") ?? false
        query.search = try string("search")
        query.since = try string("since")
        query.limit = try int("limit")
        return query
    }

    func logQuery() throws -> AgentLogQuery {
        var query = AgentLogQuery()
        query.minLevel = try string("min_level")
        query.label = try string("label")
        query.search = try string("search")
        query.since = try string("since")
        query.limit = try int("limit")
        return query
    }

    func bodyPart() throws -> AgentBodyPart {
        let name = try requiredString("part")
        guard let part = AgentBodyPart(rawValue: name) else {
            throw MCPError.invalidParams("part must be request or response.")
        }
        return part
    }

    func mockFields() throws -> AgentMockFields {
        var fields = AgentMockFields()
        fields.name = try string("name")
        fields.group = try string("group")
        fields.method = try string("method")
        fields.matchKind = try string("match_kind")
        fields.urlPattern = try string("url_pattern")
        fields.statusCode = try int("status_code")
        fields.headers = try stringMap("headers")
        fields.body = try string("body")
        fields.networkError = try string("network_error")
        fields.delay = try double("delay")
        fields.enabled = try bool("enabled")
        return fields
    }
}
```

- [ ] **Step 4: Run the tests**

Run: `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' -only-testing:SentinelCompanionAppTests/AgentToolsTests`
Expected: `** TEST SUCCEEDED **`, 10 tests.

If a test in `badArguments` fails because the call returned instead of throwing, the SDK turned the `MCPError` into an error result; check `executeToolHandler` in the checked-out `Server+Tools.swift` and record what it does in Notes before changing the test.

- [ ] **Step 5: Commit**

```bash
git add SentinelCompanion/Sources/MCP/AgentTools.swift SentinelCompanion/Tests/AgentToolsTests.swift
git commit -m "Offer the open device's requests, log messages and mocks to AI agents as MCP tools"
```

---

## Task 10: Reading HTTP requests and writing responses

**Files:**
- Create: `SentinelCompanion/Sources/MCP/AgentServer.swift` (the HTTP part; Task 11 adds the listener to the same file)
- Test: `SentinelCompanion/Tests/AgentHTTPTests.swift`

The SDK's HTTP transport takes an `HTTPRequest` and gives back an `HTTPResponse`; it doesn't own a socket. The Companion reads one HTTP/1.1 request per connection, answers it and closes the connection (`Connection: close`), so a body is delimited by the close and no chunked encoding is needed in either direction. A request with `Transfer-Encoding` is refused with 501: MCP clients send JSON with a `Content-Length`.

- [ ] **Step 1: Write the failing tests**

`SentinelCompanion/Tests/AgentHTTPTests.swift`:

```swift
//
//  AgentHTTPTests.swift
//  SentinelCompanionAppTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import MCP
import Testing
@testable import SentinelCompanion

@Suite("Agent HTTP")
struct AgentHTTPTests {

    @Test("A whole request is read, with the query left off the path")
    func complete() throws {
        let data = request(
            "POST /mcp?debug=1 HTTP/1.1",
            headers: [
                "Host: 127.0.0.1:47654",
                "content-type: application/json",
                "Content-Length: 2"
            ],
            body: "{}"
        )

        guard case .request(let request) = AgentHTTPRequestParser.parse(data) else {
            Issue.record("Expected a request")
            return
        }

        #expect(request.method == "POST")
        #expect(request.path == "/mcp")
        #expect(request.value(forHeader: "Content-Type") == "application/json")
        #expect(request.body == Data("{}".utf8))
        #expect(request.mcpRequest.value(forHeader: "Content-Type") == "application/json")
        #expect(request.mcpRequest.body == Data("{}".utf8))
    }

    @Test("A request whose head hasn't all arrived waits for more")
    func incompleteHead() {
        let data = Data("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\n".utf8)

        #expect(isIncomplete(AgentHTTPRequestParser.parse(data)))
    }

    @Test("A request whose body hasn't all arrived waits for more")
    func incompleteBody() {
        let whole = request(
            "POST /mcp HTTP/1.1",
            headers: ["Content-Length: 10"],
            body: "0123456789"
        )

        #expect(isIncomplete(AgentHTTPRequestParser.parse(whole.dropLast(4))))
        guard case .request(let request) = AgentHTTPRequestParser.parse(whole) else {
            Issue.record("Expected a request")
            return
        }
        #expect(request.body.count == 10)
    }

    @Test("A malformed request line is a bad request")
    func malformed() {
        let data = request("HELLO", headers: [])

        #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 400)
    }

    @Test("A Content-Length that isn't a number is a bad request")
    func badLength() {
        let data = request("POST /mcp HTTP/1.1", headers: ["Content-Length: ten"])

        #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 400)
    }

    @Test("A chunked request isn't supported")
    func chunked() {
        let data = request("POST /mcp HTTP/1.1", headers: ["Transfer-Encoding: chunked"])

        #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 501)
    }

    @Test("A body over 4 MB is refused before it arrives")
    func tooLarge() {
        let data = request("POST /mcp HTTP/1.1", headers: ["Content-Length: 5000000"])

        #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 413)
    }

    @Test("A head over 32 KB is refused")
    func headTooLarge() {
        let data = Data(("POST /mcp HTTP/1.1\r\nX-Filler: " + String(repeating: "a", count: 40_000)).utf8)

        #expect(failureStatus(AgentHTTPRequestParser.parse(data)) == 431)
    }

    @Test("Only the bearer token itself is authorised")
    func authorization() {
        let token = "abc123"

        #expect(AgentHTTP.isAuthorized("Bearer abc123", token: token))
        #expect(AgentHTTP.isAuthorized("bearer abc123", token: token))
        #expect(!AgentHTTP.isAuthorized("Bearer abc124", token: token))
        #expect(!AgentHTTP.isAuthorized("Bearer abc1234", token: token))
        #expect(!AgentHTTP.isAuthorized("Basic abc123", token: token))
        #expect(!AgentHTTP.isAuthorized(nil, token: token))
    }

    @Test("A response head has the status, the headers, a length when known, and closes the connection")
    func head() {
        let response = HTTPResponse(
            statusCode: 200,
            headers: [
                "Content-Type": "application/json",
                "Content-Length": "999"
            ],
            body: HTTPResponse.Body.data(Data("{}".utf8))
        )

        let head = String(decoding: AgentHTTP.head(of: response, contentLength: 2), as: UTF8.self)
        let streamHead = String(decoding: AgentHTTP.head(of: response, contentLength: nil), as: UTF8.self)

        #expect(head == "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n")
        #expect(streamHead == "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n")
    }

    // MARK: - Helpers

    private func request(_ line: String, headers: [String], body: String = "") -> Data {
        Data(([line] + headers + ["", body]).joined(separator: "\r\n").utf8)
    }

    private func isIncomplete(_ result: AgentHTTPRequestParser.Result) -> Bool {
        if case .incomplete = result {
            return true
        }
        return false
    }

    private func failureStatus(_ result: AgentHTTPRequestParser.Result) -> Int? {
        if case .failure(let response) = result {
            return response.statusCode
        }
        return nil
    }
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' -only-testing:SentinelCompanionAppTests/AgentHTTPTests`
Expected: the build fails with `cannot find 'AgentHTTPRequestParser' in scope`.

- [ ] **Step 3: Write the HTTP part**

`SentinelCompanion/Sources/MCP/AgentServer.swift`:

```swift
//
//  AgentServer.swift
//  SentinelCompanion
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import MCP

// MARK: - Requests

/// A header as it came, in order, as a request may repeat one.
struct AgentHTTPHeader: Equatable, Sendable {
    let name: String
    let value: String
}

/// An HTTP/1.1 request read from a connection.
struct AgentHTTPRequest: Equatable, Sendable {

    let method: String
    /// The path without the query.
    let path: String
    let headers: [AgentHTTPHeader]
    let body: Data

    /// The first value of the header, whatever the case of its name.
    func value(forHeader name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    /// The request as the SDK's transport takes it. Repeated headers are joined with commas, as HTTP allows.
    var mcpRequest: HTTPRequest {
        var merged: [String: String] = [:]
        for header in headers {
            if let existing = merged[header.name] {
                merged[header.name] = "\(existing), \(header.value)"
            } else {
                merged[header.name] = header.value
            }
        }
        return HTTPRequest(
            method: method,
            headers: merged,
            body: body.isEmpty ? nil : body,
            path: path
        )
    }
}

/// Reads one request from the bytes a connection has received so far.
enum AgentHTTPRequestParser {

    static let maximumHeadBytes = 32 * 1024
    static let maximumBodyBytes = 4 * 1024 * 1024

    enum Result {
        /// More bytes are needed.
        case incomplete
        case request(AgentHTTPRequest)
        /// The request can't be served; the response says why.
        case failure(HTTPResponse)
    }

    private static let headEnd = Data("\r\n\r\n".utf8)

    static func parse(_ data: Data) -> Result {
        guard let headRange = data.range(of: headEnd) else {
            return data.count > maximumHeadBytes ? failure(431, "The request's headers are too large.") : Result.incomplete
        }
        let headLength = headRange.lowerBound - data.startIndex
        guard headLength <= maximumHeadBytes else {
            return failure(431, "The request's headers are too large.")
        }
        // A byte that isn't UTF-8 becomes U+FFFD rather than failing the request.
        let head = String(decoding: data[data.startIndex..<headRange.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard requestLine.count == 3, requestLine[2].hasPrefix("HTTP/1."), let path = path(of: String(requestLine[1])) else {
            return failure(400, "Malformed request line.")
        }
        var headers: [AgentHTTPHeader] = []
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else {
                return failure(400, "Malformed header.")
            }
            let name = String(line[..<colon])
            guard !name.isEmpty, !name.contains(where: \.isWhitespace) else {
                return failure(400, "Malformed header.")
            }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers.append(AgentHTTPHeader(name: name, value: value))
        }
        let request = AgentHTTPRequest(
            method: String(requestLine[0]),
            path: path,
            headers: headers,
            body: Data()
        )
        if request.value(forHeader: "Transfer-Encoding") != nil {
            return failure(501, "Chunked requests aren't supported; send a Content-Length.")
        }
        var length = 0
        if let text = request.value(forHeader: "Content-Length") {
            guard let value = Int(text), value >= 0 else {
                return failure(400, "Malformed Content-Length.")
            }
            length = value
        }
        guard length <= maximumBodyBytes else {
            return failure(413, "The request's body is larger than 4 MB.")
        }
        let bodyStart = headRange.upperBound
        guard data.endIndex - bodyStart >= length else { return Result.incomplete }
        return Result.request(
            AgentHTTPRequest(
                method: request.method,
                path: request.path,
                headers: headers,
                body: Data(data[bodyStart..<(bodyStart + length)])
            )
        )
    }

    /// The path of an origin-form (`/mcp?x=1`) or absolute-form (`http://host/mcp`) target.
    private static func path(of target: String) -> String? {
        if target.hasPrefix("/") {
            return String(target.prefix { $0 != "?" && $0 != "#" })
        }
        guard let components = URLComponents(string: target), components.scheme != nil else { return nil }
        return components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
    }

    private static func failure(_ status: Int, _ message: String) -> Result {
        Result.failure(AgentHTTP.plain(status, message))
    }
}

// MARK: - Responses

enum AgentHTTP {

    /// A short plain-text response, for answers the SDK doesn't give.
    static func plain(_ status: Int, _ message: String, headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(
            statusCode: status,
            headers: headers.merging(["Content-Type": "text/plain; charset=utf-8"]) { current, _ in current },
            body: HTTPResponse.Body.data(Data((message + "\n").utf8))
        )
    }

    /// The status line and headers. Framing is the server's: the SDK's own `Content-Length`, `Connection` and
    /// `Transfer-Encoding` are replaced, the length given when the body is known, and the connection closed after.
    static func head(of response: HTTPResponse, contentLength: Int?) -> Data {
        let framing: Set<String> = ["content-length", "connection", "transfer-encoding"]
        var lines = ["HTTP/1.1 \(response.statusCode) \(reason(for: response.statusCode))"]
        for (name, value) in response.headers.sorted(by: { $0.key < $1.key }) where !framing.contains(name.lowercased()) {
            lines.append("\(name): \(value)")
        }
        if let contentLength {
            lines.append("Content-Length: \(contentLength)")
        }
        lines.append("Connection: close")
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    /// Whether the `Authorization` header holds the token, compared in constant time for tokens of its length.
    static func isAuthorized(_ header: String?, token: String) -> Bool {
        guard let header, header.count > 7, header.prefix(7).lowercased() == "bearer " else { return false }
        let given = Array(header.dropFirst(7).utf8)
        let expected = Array(token.utf8)
        guard given.count == expected.count else { return false }
        var difference: UInt8 = 0
        for index in expected.indices {
            difference |= given[index] ^ expected[index]
        }
        return difference == 0
    }

    static func reason(for status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 202: return "Accepted"
        case 204: return "No Content"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 406: return "Not Acceptable"
        case 409: return "Conflict"
        case 413: return "Content Too Large"
        case 415: return "Unsupported Media Type"
        case 421: return "Misdirected Request"
        case 431: return "Request Header Fields Too Large"
        case 500: return "Internal Server Error"
        case 501: return "Not Implemented"
        case 503: return "Service Unavailable"
        default: return "Status \(status)"
        }
    }
}
```

- [ ] **Step 4: Run the tests**

Run: `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' -only-testing:SentinelCompanionAppTests/AgentHTTPTests`
Expected: `** TEST SUCCEEDED **`, 10 tests.

If `HTTPRequest(method:headers:body:path:)` doesn't compile, use the `headerFields:` initialiser with `headers.map { (name: $0.name, value: $0.value) }` and record it in Notes.

- [ ] **Step 5: Commit**

```bash
git add SentinelCompanion/Sources/MCP/AgentServer.swift SentinelCompanion/Tests/AgentHTTPTests.swift
git commit -m "Read MCP clients' HTTP requests and write the SDK's responses for Sentinel Companion"
```

---

## Task 11: The server

**Files:**
- Modify: `SentinelCompanion/Sources/MCP/AgentServer.swift`
- Test: `SentinelCompanion/Tests/AgentServerTests.swift`

`AgentServer` listens while the mode isn't Off. It binds to `127.0.0.1` only (`requiredLocalEndpoint`, and `acceptLocalOnly`), on the first free port of 47654–47663, so a second copy of the app doesn't stop the first. Every request is checked in this order: the path is `/mcp` (else 404), the bearer token matches the current one (else 401 with `WWW-Authenticate: Bearer`), then it goes to its session. A request without `Mcp-Session-Id` must be a POST and gets a new SDK `Server` with the tools and its own `StatefulHTTPServerTransport`; the session is kept once the transport's response carries an ID. An unknown ID gets 404, which tells an MCP client to start over. If no port is free or the listener fails, the server switches the mode back to Off and says why in `serverStatus`.

The tests talk to a real listener on an ephemeral port (`ports: [0]`) with `URLSession`, against `CompanionAgentAccess.demo(settings:)`.

- [ ] **Step 1: Write the failing tests**

`SentinelCompanion/Tests/AgentServerTests.swift`:

```swift
//
//  AgentServerTests.swift
//  SentinelCompanionAppTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
@_spi(AgentTesting) import SentinelCompanionKit
import Testing
@testable import SentinelCompanion

@MainActor
@Suite("Agent server", .serialized)
struct AgentServerTests {

    @Test("The server listens on 127.0.0.1 while sharing is on, and stops when it's off")
    func followsMode() async throws {
        let (server, settings) = makeServer(mode: .off)
        server.followSettings()

        #expect(settings.serverStatus == .stopped)
        settings.mode = .all
        let port = try await waitForPort(settings)
        settings.mode = .off

        #expect(port > 0)
        #expect(settings.serverStatus == .stopped)
        #expect(settings.serverURL == nil)
    }

    @Test("Requests without the token, or outside /mcp, are refused")
    func refused() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { settings.mode = .off }

        let (_, noToken) = try await post(port: port, token: nil, body: initializeBody)
        let (_, wrongToken) = try await post(port: port, token: "wrong", body: initializeBody)
        let (_, wrongPath) = try await post(
            port: port,
            path: "/other",
            token: settings.token,
            body: initializeBody
        )
        let oldToken = settings.token
        settings.regenerateToken()
        let (_, regenerated) = try await post(port: port, token: oldToken, body: initializeBody)

        #expect(noToken.statusCode == 401)
        #expect(noToken.value(forHTTPHeaderField: "WWW-Authenticate") == "Bearer")
        #expect(wrongToken.statusCode == 401)
        #expect(wrongPath.statusCode == 404)
        #expect(regenerated.statusCode == 401)
    }

    @Test("A client starts a session and calls a tool")
    func session() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { settings.mode = .off }

        let session = try await initialize(port: port, token: settings.token)
        let (body, response) = try await post(
            port: port,
            token: settings.token,
            session: session,
            body: #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_device","arguments":{}}}"#
        )

        #expect(response.statusCode == 200)
        #expect(body.contains("Demo App"))
    }

    @Test("Ending a session forgets it")
    func endSession() async throws {
        let (server, settings) = makeServer(mode: .all)
        server.followSettings()
        let port = try await waitForPort(settings)
        defer { settings.mode = .off }
        let session = try await initialize(port: port, token: settings.token)

        let (_, deleted) = try await send(
            "DELETE",
            port: port,
            token: settings.token,
            session: session,
            body: nil
        )
        let (_, after) = try await post(
            port: port,
            token: settings.token,
            session: session,
            body: #"{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{}}"#
        )
        let (_, unknown) = try await post(
            port: port,
            token: settings.token,
            session: SessionInfo(id: "nope", protocolVersion: session.protocolVersion),
            body: #"{"jsonrpc":"2.0","id":4,"method":"tools/list","params":{}}"#
        )

        #expect((200..<300).contains(deleted.statusCode))
        #expect(after.statusCode == 404)
        #expect(unknown.statusCode == 404)
    }

    // MARK: - Helpers

    private struct SessionInfo {
        let id: String
        let protocolVersion: String
    }

    private let initializeBody = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"Tests","version":"1.0"}}}"#

    private func makeServer(mode: AgentAccessSettings.SharingMode) -> (AgentServer, AgentAccessSettings) {
        let settings = AgentAccessSettings.inMemory(mode: mode)
        let server = AgentServer(
            settings: settings,
            access: CompanionAgentAccess.demo(settings: settings),
            ports: [0]
        )
        return (server, settings)
    }

    private func waitForPort(_ settings: AgentAccessSettings) async throws -> UInt16 {
        for _ in 0..<250 {
            if case .listening(let port) = settings.serverStatus {
                return port
            }
            if case .failed(let message) = settings.serverStatus {
                Issue.record("The server failed: \(message)")
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("The server didn't start listening")
        throw CancellationError()
    }

    /// Initialises a session and sends the `initialized` notification, as a client does.
    private func initialize(port: UInt16, token: String) async throws -> SessionInfo {
        let (body, response) = try await post(port: port, token: token, body: initializeBody)
        let id = try #require(response.value(forHTTPHeaderField: "Mcp-Session-Id"))
        let line = try #require(body.split(separator: "\n").first { $0.hasPrefix("data:") || $0.hasPrefix("{") })
        let json = line.hasPrefix("data:") ? line.dropFirst(5) : line
        let message = try JSONDecoder().decode(InitializeAnswer.self, from: Data(json.utf8))
        let session = SessionInfo(id: id, protocolVersion: message.result.protocolVersion)
        let (_, notified) = try await post(
            port: port,
            token: token,
            session: session,
            body: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#
        )
        #expect(response.statusCode == 200)
        #expect(notified.statusCode == 202)
        return session
    }

    private func post(
        port: UInt16,
        path: String = "/mcp",
        token: String?,
        session: SessionInfo? = nil,
        body: String
    ) async throws -> (String, HTTPURLResponse) {
        try await send(
            "POST",
            port: port,
            path: path,
            token: token,
            session: session,
            body: body
        )
    }

    private func send(
        _ method: String,
        port: UInt16,
        path: String = "/mcp",
        token: String?,
        session: SessionInfo?,
        body: String?
    ) async throws -> (String, HTTPURLResponse) {
        let url = try #require(URL(string: "http://127.0.0.1:\(port)\(path)"))
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let session {
            request.setValue(session.id, forHTTPHeaderField: "Mcp-Session-Id")
            request.setValue(session.protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
        }
        request.httpBody = body.map { Data($0.utf8) }
        let (data, response) = try await URLSession.shared.data(for: request)
        let httpResponse = try #require(response as? HTTPURLResponse)
        return (String(decoding: data, as: UTF8.self), httpResponse)
    }
}

private struct InitializeAnswer: Decodable {
    struct Result: Decodable {
        let protocolVersion: String
    }

    let result: Result
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' -only-testing:SentinelCompanionAppTests/AgentServerTests`
Expected: the build fails with `cannot find 'AgentServer' in scope`.

- [ ] **Step 3: Write the server**

In `SentinelCompanion/Sources/MCP/AgentServer.swift`, replace the imports with:

```swift
import Combine
import Foundation
import MCP
@preconcurrency import Network
import SentinelCompanionKit
```

and add at the end of the file:

```swift
// MARK: - Server

/// Sentinel Companion's MCP server. It listens on 127.0.0.1 while sharing is on, checks each request's token
/// and hands it to the SDK transport of its session.
@MainActor
final class AgentServer {

    /// Tried in order, so another copy of the app, or another program, on the first port doesn't stop the server.
    static let defaultPorts: [UInt16] = Array(47654...47663)
    private static let sessionHeader = "Mcp-Session-Id"

    private let settings: AgentAccessSettings
    private let access: CompanionAgentAccess
    private let ports: [UInt16]
    private var listener: NWListener?
    private var portIndex = 0
    private var sessions: [String: AgentSession] = [:]
    private var connections: [ObjectIdentifier: AgentHTTPConnection] = [:]
    private var modeSubscription: AnyCancellable?

    init(
        settings: AgentAccessSettings,
        access: CompanionAgentAccess,
        ports: [UInt16] = AgentServer.defaultPorts
    ) {
        self.settings = settings
        self.access = access
        self.ports = ports
    }

    /// Starts and stops the server as the sharing mode changes, starting it now if sharing is on.
    func followSettings() {
        modeSubscription = settings.$mode
            .removeDuplicates()
            .sink { [weak self] mode in
                // The settings live on the main actor, so they publish there.
                MainActor.assumeIsolated {
                    self?.apply(mode)
                }
            }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for connection in Array(connections.values) {
            connection.close()
        }
        let ended = Array(sessions.values)
        sessions = [:]
        for session in ended {
            Task {
                await session.server.stop()
            }
        }
        settings.serverStatus = .stopped
    }
}

// MARK: - Listening

private extension AgentServer {

    func apply(_ mode: AgentAccessSettings.SharingMode) {
        if mode == .off {
            stop()
        } else if listener == nil {
            portIndex = 0
            settings.serverStatus = .starting
            listen()
        }
    }

    func listen() {
        let parameters = NWParameters.tcp
        parameters.acceptLocalOnly = true
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host.ipv4(IPv4Address.loopback),
            port: NWEndpoint.Port(rawValue: ports[portIndex]) ?? NWEndpoint.Port.any
        )
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            fail(error.localizedDescription)
            return
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            MainActor.assumeIsolated {
                guard let self, let listener else { return }
                self.listener(listener, changedTo: state)
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                self?.accept(connection)
            }
        }
        self.listener = listener
        listener.start(queue: DispatchQueue.main)
    }

    func listener(_ changed: NWListener, changedTo state: NWListener.State) {
        // Updates from a listener that was stopped or replaced don't matter any more.
        guard changed === listener else { return }
        switch state {
        case .ready:
            settings.serverStatus = .listening(port: changed.port?.rawValue ?? ports[portIndex])
        case .failed(let error), .waiting(let error):
            changed.cancel()
            listener = nil
            if case .posix(let code) = error, code == .EADDRINUSE {
                guard portIndex + 1 < ports.count else {
                    fail("Ports \(ports[0]) to \(ports[ports.count - 1]) are in use.")
                    return
                }
                portIndex += 1
                listen()
            } else {
                fail(error.localizedDescription)
            }
        default:
            break
        }
    }

    /// Switches sharing off, as nothing can reach the app, and says why.
    func fail(_ message: String) {
        stop()
        settings.mode = .off
        settings.serverStatus = .failed(message)
    }

    func accept(_ nwConnection: NWConnection) {
        let connection = AgentHTTPConnection(
            connection: nwConnection,
            respond: { [weak self] request in
                guard let self else { return AgentHTTP.plain(503, "The server has stopped.") }
                return await self.respond(to: request)
            },
            onClose: { [weak self] connection in
                self?.connections[ObjectIdentifier(connection)] = nil
            }
        )
        connections[ObjectIdentifier(connection)] = connection
        connection.start()
    }
}

// MARK: - Requests

extension AgentServer {

    func respond(to request: AgentHTTPRequest) async -> HTTPResponse {
        guard request.path == "/mcp" else {
            return AgentHTTP.plain(404, "Not found. The MCP endpoint is /mcp.")
        }
        guard AgentHTTP.isAuthorized(request.value(forHeader: "Authorization"), token: settings.token) else {
            return AgentHTTP.plain(
                401,
                "Missing or wrong token. Copy it from Sentinel Companion's Agent Access settings.",
                headers: ["WWW-Authenticate": "Bearer"]
            )
        }
        if let id = request.value(forHeader: Self.sessionHeader) {
            guard let session = sessions[id] else {
                return AgentHTTP.plain(404, "Unknown session. Start a new one.")
            }
            let response = await session.transport.handleRequest(request.mcpRequest)
            if request.method == "DELETE", (200..<300).contains(response.statusCode) {
                sessions[id] = nil
                await session.server.stop()
            }
            return response
        }
        guard request.method == "POST" else {
            return AgentHTTP.plain(400, "A request without an Mcp-Session-Id header must initialise a session.")
        }
        let session: AgentSession
        do {
            session = try await makeSession()
        } catch {
            return AgentHTTP.plain(500, "Couldn't start a session: \(error.localizedDescription)")
        }
        let response = await session.transport.handleRequest(request.mcpRequest)
        // The transport names the session only when the request was a valid initialize.
        if let id = Self.sessionID(in: response), listener != nil {
            sessions[id] = session
        } else {
            await session.server.stop()
        }
        return response
    }
}

private extension AgentServer {

    func makeSession() async throws -> AgentSession {
        let server = Server(
            name: "Sentinel Companion",
            version: Self.appVersion,
            instructions: AgentTools.instructions
        )
        await AgentTools.register(on: server, access: access)
        let transport = StatefulHTTPServerTransport()
        try await server.start(transport: transport)
        return AgentSession(server: server, transport: transport)
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    static func sessionID(in response: HTTPResponse) -> String? {
        response.headers.first { $0.key.caseInsensitiveCompare(sessionHeader) == .orderedSame }?.value
    }
}

/// One client's session: its own SDK server and transport, as a transport serves one session.
struct AgentSession: Sendable {
    let server: Server
    let transport: StatefulHTTPServerTransport
}

// MARK: - Connection

/// One connection: reads one request, writes the response, whole or streamed, and closes.
@MainActor
final class AgentHTTPConnection {

    private let connection: NWConnection
    private let respond: @MainActor (AgentHTTPRequest) async -> HTTPResponse
    private let onClose: @MainActor (AgentHTTPConnection) -> Void
    private var buffer = Data()
    private var responding: Task<Void, Never>?
    private var isClosed = false

    init(
        connection: NWConnection,
        respond: @escaping @MainActor (AgentHTTPRequest) async -> HTTPResponse,
        onClose: @escaping @MainActor (AgentHTTPConnection) -> Void
    ) {
        self.connection = connection
        self.respond = respond
        self.onClose = onClose
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed, .cancelled:
                    self?.close()
                default:
                    break
                }
            }
        }
        connection.start(queue: DispatchQueue.main)
        receive()
    }

    /// Stops reading and writing. A streamed response stops with it, which tells the SDK the client left.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        responding?.cancel()
        connection.cancel()
        onClose(self)
    }
}

private extension AgentHTTPConnection {

    func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                self?.received(
                    data,
                    isComplete: isComplete,
                    failed: error != nil
                )
            }
        }
    }

    func received(_ data: Data?, isComplete: Bool, failed: Bool) {
        guard !isClosed else { return }
        if let data {
            buffer.append(data)
        }
        switch AgentHTTPRequestParser.parse(buffer) {
        case .request(let request):
            let respond = respond
            responding = Task { [weak self] in
                let response = await respond(request)
                await self?.write(response)
            }
        case .failure(let response):
            responding = Task { [weak self] in
                await self?.write(response)
            }
        case .incomplete:
            if isComplete || failed {
                close()
            } else {
                receive()
            }
        }
    }

    func write(_ response: HTTPResponse) async {
        switch response.body {
        case .empty:
            await send(AgentHTTP.head(of: response, contentLength: 0))
        case .data(let data):
            await send(AgentHTTP.head(of: response, contentLength: data.count) + data)
        case .stream(let stream):
            guard await send(AgentHTTP.head(of: response, contentLength: nil)) else { break }
            do {
                for try await chunk in stream {
                    guard await send(chunk) else { break }
                }
            } catch {
                // The SDK ended the stream with an error; the client sees the connection close.
            }
        }
        finish()
    }

    @discardableResult
    func send(_ data: Data) async -> Bool {
        guard !isClosed else { return false }
        let connection = connection
        return await withCheckedContinuation { continuation in
            connection.send(
                content: data,
                completion: NWConnection.SendCompletion.contentProcessed { error in
                    continuation.resume(returning: error == nil)
                }
            )
        }
    }

    /// Closes the sending side after what was written, then the connection.
    func finish() {
        guard !isClosed else { return }
        connection.send(
            content: nil,
            contentContext: NWConnection.ContentContext.finalMessage,
            isComplete: true,
            completion: NWConnection.SendCompletion.contentProcessed { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.close()
                }
            }
        )
    }
}
```

`send(_:)` and `finish()` run on the main queue that the connection was started on, so `MainActor.assumeIsolated` holds in every handler. A response is written while the next request can't arrive, as each connection carries one request.

- [ ] **Step 4: Run the tests**

Run: `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' -only-testing:SentinelCompanionAppTests/AgentServerTests`
Expected: `** TEST SUCCEEDED **`, 4 tests.

If the tests hang until the 10-second timeout on the `initialize` POST, the SDK keeps a POST's event stream open after its response; record it in Notes and end the stream in `write(_:)` once a chunk holding a JSON-RPC response with the request's `id` has been sent. If `URLSession` refuses the plain-HTTP URL with error -1022 (App Transport Security), add `NSAppTransportSecurity` › `NSAllowsLocalNetworking` = `YES` to `SentinelCompanion/Info.plist` and record it. If the listener fails with `EINVAL` when given both `requiredLocalEndpoint` and port 0, build it with `NWListener(using: parameters, on: port)` and `parameters.requiredInterfaceType = .loopback` instead, and check with `lsof -nP -iTCP:47654 -sTCP:LISTEN` that it binds only to 127.0.0.1.

Run: `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS'`
Expected: `** TEST SUCCEEDED **`, 25 tests (1 + 10 + 10 + 4).

- [ ] **Step 5: Commit**

```bash
git add SentinelCompanion/Sources/MCP/AgentServer.swift SentinelCompanion/Tests/AgentServerTests.swift
git commit -m "Serve the agent tools over HTTP on localhost, behind the token, one SDK session per client"
```

---

## Task 12: Run the server in the app

**Files:**
- Modify: `SentinelCompanion/Sources/SentinelCompanionApp.swift`

- [ ] **Step 1: Start the server with the app**

Replace the `// MARK: - App delegate` section of `SentinelCompanion/Sources/SentinelCompanionApp.swift` with:

```swift
// MARK: - App delegate

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {

    /// What AI agents may see, shared by the window, the settings and the server.
    let agentSettings = AgentAccessSettings()
    private lazy var agentServer = AgentServer(
        settings: agentSettings,
        access: CompanionAgentAccess(settings: agentSettings)
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        // While the app hosts the unit tests, they run servers of their own.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        agentServer.followSettings()
    }

    /// Devices stay connected with the window closed; the Dock icon or the Window menu opens it again.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
```

The whole file now reads:

```swift
//
//  SentinelCompanionApp.swift
//  SentinelCompanion
//
//  Created by Nikola Simunko on 13.10.2026..
//

import SwiftUI
import SentinelCompanionKit

@main
struct SentinelCompanionApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // A single window, as the app shows one device at a time.
        Window("Sentinel Companion", id: "main") {
            SentinelCompanionView(agentSettings: appDelegate.agentSettings)
                .frame(minWidth: 860, minHeight: 520)
        }
        Settings {
            TabView {
                AgentAccessSettingsView(settings: appDelegate.agentSettings)
                    .tabItem {
                        Label("Agent Access", systemImage: "sparkles")
                    }
            }
        }
    }
}

// MARK: - App delegate

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {

    /// What AI agents may see, shared by the window, the settings and the server.
    let agentSettings = AgentAccessSettings()
    private lazy var agentServer = AgentServer(
        settings: agentSettings,
        access: CompanionAgentAccess(settings: agentSettings)
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        // While the app hosts the unit tests, they run servers of their own.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        agentServer.followSettings()
    }

    /// Devices stay connected with the window closed; the Dock icon or the Window menu opens it again.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
```

- [ ] **Step 2: Build, test and look**

Run: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

Run: `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS'`
Expected: `** TEST SUCCEEDED **`, 25 tests.

Run the Companion, choose *All* in the Agent menu: it says "Listening on 127.0.0.1:47654", and the settings pane shows the URL and the `claude mcp add` command. `curl -i -X POST http://127.0.0.1:47654/mcp` answers 401.

- [ ] **Step 3: Commit**

```bash
git add SentinelCompanion/Sources/SentinelCompanionApp.swift
git commit -m "Run the MCP server while Sentinel Companion shares with AI agents"
```

---

## Task 13: Check it by hand

**Files:** none, unless a check fails; fix the cause with a test where one can catch it, and commit the fix on its own.

- [ ] **Step 1: Everything builds and passes**

Run, in turn:
- `swift test` → 394 tests, 6 known issues.
- `xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,id=50505C5C-A130-4607-A225-E7E1D7F72D2F'` → passes.
- `xcodebuild -scheme Sentinel -destination 'generic/platform=iOS' build` → succeeds.
- `xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-iOS -destination 'generic/platform=iOS Simulator' build` → succeeds.
- `xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-MacOS -destination 'platform=macOS' build` → succeeds.
- `xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS'` → 25 tests pass.
- `git diff --exit-code master -- Package.swift Package.resolved` → no output.

- [ ] **Step 2: Connect Claude Code**

1. Run the Companion, and the iOS example app on the Simulator; connect it (Sentinel › Mac Connection) and open it in the Companion. Make a few requests and log a few messages from the example app's menu, including the login request (it sends a bearer token).
2. Choose *All* in the Agent menu. Open Settings › Agent Access, copy the command and run it in a terminal. `claude mcp list` shows `sentinel` as connected.
3. Ask Claude Code "Which requests failed in the app?" It calls `list_requests` with `errors_only`, and its answer matches the Network view.
4. Ask it to show the login request. Its `get_request` result has `Authorization: Bearer •••• (redacted, N characters)`; it calls `get_request_body` only if it says it needs the body, and the token in it is masked.
5. Ask it to mock the products request with a 500. A mock appears in the Mocks popover, switched on, and the next products request in the example app is answered by it (MOCK in the Network view). Ask it to delete the mock; it disappears.
6. Ask it to delete a mock defined in the example app's code; it says it can't.

- [ ] **Step 3: Selected mode**

1. Choose *Selected*. The Network and Logs views get a Share column; nothing is marked.
2. Ask Claude Code to list requests: none. Mark two requests with the checkbox and one with the context menu; it lists those three, newest first.
3. Filter the Network view to errors and use *Share All Visible*; the agent now sees those too.
4. Clear the Network view: the marks go, and the agent sees no requests. Logs work the same.
5. Switch to another device (or disconnect and reconnect the example app as a new session); the marks of the old one are gone.

- [ ] **Step 4: Off, the token and the port**

1. Choose *Off*. `curl -i -X POST http://127.0.0.1:47654/mcp` can't connect; Claude Code reports the server unreachable.
2. Choose *All* again, then Regenerate the token in Settings. Claude Code's next call fails with 401; re-adding it with the new command works.
3. `lsof -nP -iTCP -sTCP:LISTEN | grep SentinelC` shows the port on `127.0.0.1` only, not `*`.
4. Start a second copy of the Companion (`open -n` on the built app) with *All*: it listens on 47655. Quit it.
5. Settings › Redaction: remove `authorization` from the header names. The login request's header is shown to the agent in full. Reset to Defaults masks it again.

- [ ] **Step 5: Commit fixes, if any**

Commit each fix with its test, staging its exact paths, in a sentence saying what was wrong.

---

## Task 14: Docs

**Files:**
- Modify: `README.md`, `Sentinel/Documentation.docc/Articles/Setup.md`, `CHANGELOG.md`, `CLAUDE.md`

No public API of the `Sentinel`, `SentinelPulse` or `SentinelMacConnection` products changes. `SentinelCompanionKit` gains public API, but only the Companion app links it, so the docs describe the feature, not the types.

- [ ] **Step 1: README**

In `README.md`, under `#### MacConnectionTool`, insert after the paragraph that starts with "*Network* and *Logs* in the toolbar" and before "Finding Macs needs local network access":

````markdown
Sentinel Companion can also share what it shows with an AI agent such as Claude Code, through an [MCP](https://modelcontextprotocol.io) server on the Mac. The *Agent* menu in the toolbar chooses what the agent sees: *Off*, the default, where the server isn't running; *All Requests and Messages*; or *Selected Requests and Messages*, which adds a *Share* column to both views, and *Share with Agent*, *Stop Sharing* and *Share All Visible* to their context menus. The agent reads the open device's requests and log messages and creates, changes, switches and deletes its API mocks; mocks defined in the app's code can only be switched on or off. It gets lists first and asks for a body only when it needs one.

The server listens on `127.0.0.1` only, on port 47654 or the next free one, and every request needs the token from *Settings › Agent Access*, which also shows the command that adds the server to Claude Code:

```sh
claude mcp add --transport http sentinel http://127.0.0.1:47654/mcp --header "Authorization: Bearer <token>"
```

Before anything reaches the agent, values under sensitive header names (such as `Authorization` and `Cookie`) and keys (such as `password`, `token` and `api_key`) are replaced with `•••• (redacted, N characters)`, in URLs, headers, JSON bodies, log metadata and `key=value` text. The lists are edited in the same settings pane. Masking goes by name, so a secret under another name, or in free text, isn't caught; *Selected* shares only what you've looked at. Sentinel Companion needs macOS 15.
````

- [ ] **Step 2: The DocC Setup article**

In `Sentinel/Documentation.docc/Articles/Setup.md`, under `### MacConnectionTool`, add after the paragraph (before `## Creating your own tools`):

```markdown
Sentinel Companion can share the open device's requests, log messages and mocks with an AI agent such as Claude Code, through an MCP server that listens on `127.0.0.1` and needs the token shown in its *Agent Access* settings. The *Agent* menu in its toolbar switches sharing off, shares everything, or shares only the requests and messages marked in a *Share* column. Values under sensitive header names and keys are masked before they reach the agent, and bodies are sent only when the agent asks for one. Sentinel Companion needs macOS 15.
```

- [ ] **Step 3: CHANGELOG**

In `CHANGELOG.md`, under `## [Unreleased]` › `### Added`, add after the Logs entry:

```markdown
- Sentinel Companion runs an MCP server on localhost, off until it's switched on in the toolbar's Agent menu and protected by a token, through which AI agents such as Claude Code read the open device's requests and log messages and manage its API mocks. Sharing covers everything or only marked requests and messages, and secrets are masked by header name and key before they leave the Mac. Sentinel Companion now needs macOS 15; the package's platforms don't change.
```

- [ ] **Step 4: CLAUDE.md**

1. In `## Commands`, after the Sentinel Companion build command's block, add:

   ````markdown
   ```bash
   xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS'
   ```
   ````

2. In `## Tests`, change "There are three layers." to "There are three layers, plus the Companion app's own unit tests." and add after the UI tests item:

   ```markdown
   - **Companion app tests** (`SentinelCompanion/Tests`, target `SentinelCompanionAppTests` in `SentinelCompanion.xcodeproj`) cover the MCP server: the tools through the SDK's `InMemoryTransport`, HTTP parsing, and the server over real sockets on an ephemeral port. They run inside the app (`TEST_HOST`), which doesn't start its own server while hosting them, and reach a demo device through `@_spi(AgentTesting)` factories in `SentinelCompanionKit`, as `RemoteDevice` is internal.
   ```

3. In `## Sentinel Companion`, add a paragraph after the first one:

   ```markdown
   The app also runs an MCP server for AI agents (`SentinelCompanion/Sources/MCP`): `AgentServer` listens on 127.0.0.1 with `NWListener`, checks a bearer token, and hands each request to the [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk)'s `StatefulHTTPServerTransport`, one SDK `Server` per session; `AgentTools` defines the tools. The SDK is a dependency of `SentinelCompanion.xcodeproj` only, never of `Package.swift`: it needs macOS 15 and Swift tools 6.2 (Xcode 26.2 or later), which would raise the requirements of every app that adds the package. So the app is macOS 15 and Swift 6 while `SentinelCompanionKit` stays macOS 13 and Swift 5 mode. Everything that touches device data is in the kit: `CompanionAgentAccess` (`Agent/`) is the only way to it, applies the sharing mode (`AgentAccessSettings`, sharing marks on `RemoteDevice`) and masks secrets (`AgentRedactor`), returning `Sendable` snapshots; the tools only call it. A new tool goes in `AgentTools.all` and reads data only through `CompanionAgentAccess`.
   ```

- [ ] **Step 5: Check and commit**

Run: `xcodebuild docbuild -scheme Sentinel -destination 'generic/platform=iOS'`
Expected: `** BUILD SUCCEEDED **` with no new warnings about `Setup.md`.

```bash
git add README.md Sentinel/Documentation.docc/Articles/Setup.md CHANGELOG.md CLAUDE.md
git commit -m "Document sharing Sentinel Companion's requests, log messages and mocks with AI agents"
```

---

## Notes

### Departures from the design, and why

1. **Mock changes are checked on the Mac, and results describe what was sent.** The device applies every mock command and can't refuse one (`RemoteMockBridge.apply`), so there's no error to pass on. `CompanionAgentAccess` checks a mock with the editor's rules before sending it (a name, a valid URL pattern, a status from 100 to 599, a known method and network error, a delay up to an hour); that needs `URLPattern.validationError` to become `package`. What `create_mock`, `update_mock` and `set_mock_enabled` return is the mock as sent, not the device's reply, as the reply arrives later over the connection. The design's "the device refused the change" error doesn't exist.
2. **`get_device` has no build number or device model.** `RemoteDeviceInfo` has neither, and adding them would change the protocol (`RemoteHandshake.protocolVersion`), which this work avoids. It reports app name, version, bundle ID, device name and system version, the connection, counts, paused and mocking state, and dropped events.
3. **The share controls are a second table, not a column that comes and goes.** A SwiftUI `Table` on macOS 13 can't hold an optional column, so each table has a variant with the Share column, both built from one `@TableColumnBuilder` property. The context menu uses `contextMenu(forSelectionType:)`, which acts on the clicked row or the selection, as the tables select one row.
4. **The mark checkbox and the menu show only in Selected mode.** In All and Off they'd do nothing.
5. **Sessions are kept until DELETE or until the server stops, and don't expire** (but past 16, the least recently used one ends; see 29). A client that never ends its session leaves an SDK `Server` behind until sharing is switched off. Each holds no data of its own, so this costs little; expiry can come later.
6. **One request per connection, `Connection: close`, no chunked requests.** It keeps the HTTP code small: a response body ends with the connection, so no chunked encoding is written either. MCP clients open a connection per request or reuse one only when allowed. Requests with `Transfer-Encoding` get 501.
7. **The SDK's default request validators are kept** (localhost `Host`/`Origin`, `Accept`, `Content-Type`, protocol version, session), on top of the design's token check. They refuse a browser page's request from another origin (DNS rebinding) without code of the server's own.
8. **Test-only additions to the kit:** `@_spi(AgentTesting)` `CompanionAgentAccess.demo(settings:)` and `AgentAccessSettings.inMemory(mode:)`, because the app's tests can't make a `RemoteDevice`; `RemoteDevice.mockCommandSink` and `MockLoopback`, to play the device's part for mock commands; a module-internal setter on `RemoteDeviceServer.devices`; and `LiveBuffer.add`/`setPaused` returning the IDs they trimmed, so marks go with their entries.
9. **JSON keys are camelCase** (`statusCode`, `isCutOff`), the snapshots' property names. `convertToSnakeCase` would also rewrite dictionary keys, which are header names and metadata keys, so it isn't used. Tool arguments stay snake_case, as MCP tools usually are.
10. **A JSON body is re-serialised after masking** (pretty-printed, sorted keys), so it doesn't come back byte for byte. Searches (`search`, `path_contains`) match the masked text, so a secret can't be found by searching for it.
11. **`limit` above 200 is clamped to 200; below 1 it's an error.** The design didn't say.
12. **Sharing Off is an error result** ("Sharing with agents is off in Sentinel Companion."), not an empty answer, so the agent says why it sees nothing. The server is off then anyway; the case is a request already in flight, or a test.
13. **A mock from a request whose response body was over 1 MB, or not text, gets an empty body**, as *Mock This Response* does; the agent can set one with `update_mock`.
14. **The test target is `SentinelCompanionAppTests`**, as the package already has `SentinelCompanionTests`.
15. **"The next free port" is bounded to 47654–47663.** Past those, the server fails with "Ports 47654 to 47663 are in use." and the mode goes back to Off, as the design says for no free port.
16. **The mask says "1 character" for a single character**, "N characters" otherwise.
17. **`AgentMenu` opens Settings with `SettingsLink` on macOS 14 and `showSettingsWindow:` on 13**, as the kit still supports macOS 13; the app itself is macOS 15, so only the first runs in practice.
18. **`AgentHTTPRequest.mcpRequest` uses `HTTPRequest(method:headerFields:body:path:)`**, not a dictionary the server merges itself. The SDK recommends it for adapters: it merges names case-insensitively and keeps the lines, so its validators can refuse a repeated single-valued header such as `MCP-Protocol-Version`. The plan's own merge kept `content-type` and `Content-Type` apart and hid repeats.
19. **The request parser is stricter than Task 10's code**, as it faces anything that can reach localhost, browsers included:
    - only origin-form targets (`/mcp`); an absolute-form or `*` target is 400;
    - the version is exactly `HTTP/1.1` or `HTTP/1.0`, the method and header names are tokens (so obs-fold lines and `Content-Length : 2` are 400), and header values may hold no control character but a tab;
    - a head ended by bare LFs is 400 rather than waiting for a CRLF that never comes;
    - `Host`, `Authorization` or `Mcp-Session-Id` sent twice is 400, as is HTTP/1.1 without `Host`;
    - `Content-Length` is digits only, and repeated lengths must agree (RFC 9112 §6.3); `Transfer-Encoding` is 501 even with a `Content-Length`;
    - the 431 fires only once the head can no longer fit in 32 KB, not up to 3 bytes early.
20. **The response head is sanitised and the token check hashes.** `AgentHTTP.head(of:contentLength:)` leaves out a header whose name isn't a token or whose value has a control character, and gives no `Content-Length` for 1xx, 204 and 304. `isAuthorized` refuses an empty token and compares SHA-256 digests (CryptoKit) in constant time, so the token's length doesn't show in the timing either.

21. **`Host` and `Origin` are held to the bound port.** Each session's transport gets `OriginValidator.localhost(port:)` with the port the listener bound, followed by the rest of `StatefulHTTPServerTransport.defaultValidators` (everything but its `OriginValidator`, so a validator a later SDK adds is kept). Plain `localhost()` allows any port, so a page served by another local web server could call in. A wrong-port `Origin` gets 403, a `Host` that isn't loopback, or names another port, 421.
22. **Connections are bounded in time and number.** A connection has 10 seconds from being accepted to send its whole request (head and body), else it's closed; the timer stops once the request is read, so a long stream isn't cut. Past 32 open connections, a new one is answered 503 without being read and closed. Both are `AgentServer.init` parameters (`readTimeout:`, `maximumConnections:`) so the tests can use small values.
23. **One request per connection, and the server notices the client leaving.** Once a request is read, the buffer is dropped and nothing more is parsed; a read stays pending only to see the client close or reset, which closes the connection and cancels the response task. Cancelling the task that iterates a `.stream` body cancels the SDK's `AsyncThrowingStream`, whose `onTermination` unregisters the stream in the transport. A client that sent its end of the connection together with the request isn't watched, as its EOF would otherwise cancel its own answer; a client whose FIN arrives in a later read than its request is treated as having left, and its answer is cancelled. No MCP client half-closes, so this costs nothing in practice.
24. **A new token ends every session and closes every connection**, open GET streams included, while the server keeps listening. The plan only refused the old token from the next request, which would have left a stream opened with the old token receiving. A session whose `initialize` was in flight across the change (or across a stop) is stopped rather than kept, through a generation counter.
25. **Refusals reveal nothing.** The path must be exactly `/mcp` (`/mcp/` is 404). The 401 is one fixed response (`WWW-Authenticate: Bearer`, fixed text) for a missing, malformed or wrong `Authorization`, and the token is checked before the SDK sees the request. A failed session start no longer puts the error's description in the 500. `AgentHTTP.head(of:contentLength:)` also drops any `Access-Control-*` header, so no response ever carries CORS headers whatever the SDK returns; an `OPTIONS` gets 401 without the token and the SDK's 405 with it.
26. **The listener binds as planned.** `requiredLocalEndpoint` with `127.0.0.1` and port 0 works (no `EINVAL`), and `lsof` showed the listener on `127.0.0.1:<port>` only. `URLSession` reached `http://127.0.0.1` without an App Transport Security exception, so `Info.plist` is unchanged. A port in use is reported as `EADDRINUSE`, and the server moves on to the next one; a test starts a second server on `[taken, 0]` to check it.
27. **`import Network`, not `@preconcurrency`**: `NWListener` and `NWConnection` are `Sendable` in the macOS 26 SDK, and the file builds without warnings in Swift 6.
28. **The server's tests go further than Task 11's four**: seventeen, adding (with 29–33) the next free port, identical 401s, foreign `Origin`/`Host`, no CORS, a new token ending sessions, a client leaving a stream, the read timeout and the connection limit. The requests `URLSession` won't send as written (a forged `Host`, `OPTIONS`, a half-sent head) go over a raw `NWConnection`. The `initialize` helper reads the first `data:` line holding JSON, as the SDK may send an empty priming event first.

29. **Sessions are bounded.** `AgentServer.init` takes `maximumSessions` (16). Each session keeps when it was last used (a counter bumped by every request to it); a new session past the limit ends the least recently used one, which is removed and its `Server` stopped, so its client gets 404 and starts again. Each transport keeps a smaller replay store than the SDK's default (`eventStoreCapacity: 100`, `eventStoreByteCapacity: 1 << 20`, instead of 1000 and 16 MiB).
30. **The port stays put across restarts.** The listener sets `allowLocalEndpointReuse`, so the port can be bound again while connections the server closed wait in TIME_WAIT, and on `EADDRINUSE` the first port is tried 3 times, 200 ms apart, before the next one, so a quick Off→On or a restart doesn't move agents' URL to 47655. Another socket listening on the port still keeps it (the next-port test checks that the flag doesn't let two servers share one). On this Mac the restart test also passes without either change, so it guards against a regression rather than proving the need. With every port in use the server still fails and sets the mode back to Off (tested).
31. **The path and the token are checked on the head.** `AgentHTTPRequestParser.head(in:)` returns the request once its head reads, and the connection answers a wrong path (404) or a missing or wrong token (401) then, without waiting for the body, so a client without the token can't make the server hold up to 4 MB per connection. `respond(to:)` checks again. The method checks compare `uppercased()`, so a lowercase `delete` also forgets its session.
32. **Refusals drain instead of resetting.** A refusal (the early 404/401, a parser failure such as 413, a 503 past the connection limit) is written with the connection's sending side closed after it, then what the client still sends is read and dropped until it closes, within the connection's read timeout (a second for a 503, which isn't tracked), as closing with bytes unread sends a reset that can lose the answer.
33. **The server cleans up after itself.** An `isolated deinit` cancels the listener, a pending port retry and every connection, and stops every session's `Server`.

### What was checked in the SDK

Read at tag `1.0.0` on raw.githubusercontent.com, through summaries of the files rather than the files themselves: `Package.swift` (tools 6.2.3, macOS 15), `Server.swift` (`Server(name:version:instructions:...)` with capabilities derived from registrations when left `nil`, `start(transport:)`, `stop()`, `addTool(_:handler:)` with a `@Sendable ([String: Value], HandlerContext) async throws -> CallTool.Result` handler; an `MCPError` thrown by a handler becomes a JSON-RPC error, any other error an error result), `Tool` and `CallTool.Result` (`.text`, `.error`, `content`, `isError`), `Value` and its accessors, `MCPError.invalidParams`, `InMemoryTransport.makePair()`, `Client` (`connect`, `listTools`, `callTool(name:arguments:)`, `disconnect`), `HTTPRequest`/`HTTPResponse` and `HTTPResponse.Body` (`.empty`, `.data`, `.stream`), and `StatefulHTTPServerTransport` (one session per transport, `handleRequest(_:) async -> HTTPResponse`, default validators, SSE for POST, 202 for notifications, DELETE ends the session).

Read in the checked-out sources during Task 10: `HTTPRequest` and `HTTPResponse` (and `HTTPResponse.Body`) are `Sendable`; `HTTPRequest` has `init(method:headers:body:path:)` and `init(method:headerFields:body:path:)`, and `value(forHeader:)`/`values(forHeader:)` match names case-insensitively; `StatefulHTTPServerTransport.defaultValidators` are `OriginValidator.localhost()` (421 for a non-loopback `Host`, 403 for a non-loopback `Origin`, a missing header passes, any port), `AcceptHeaderValidator(mode: .requiresEventStream)`, `ContentTypeValidator()`, `ProtocolVersionValidator()` and `SessionValidator()`.

Read in the checked-out sources during Task 11: a POST's SSE stream **does end**: `routeResponse` finishes the request's continuation once the response with its id has been yielded, so no special ending is needed in `write(_:)`. A POST may first get a priming event (an `id:` with empty `data:`) when the negotiated version allows it. The GET stream stays open until the client leaves, the session ends or a second GET replaces it (only one per session; another gets 409 while it's registered); open GET and POST streams get a `: keep-alive` comment every 15 seconds. A session lives until DELETE (`terminate()`) or `Server.stop()` (`transport.disconnect()`); the SDK never expires one. The transport's responses carry `Connection: keep-alive`, which `head(of:)` replaces. `defaultValidators` is exactly `[OriginValidator.localhost(), AcceptHeaderValidator(mode: .requiresEventStream), ContentTypeValidator(), ProtocolVersionValidator(), SessionValidator()]`, and `OriginValidator.localhost(port:)` allows `127.0.0.1`, `localhost` and `[::1]` on that port only. No default validator adds CORS headers (only `ServerCardResponder` does, which isn't used).

Not verified: the exact text of these files (the fetch tool won't reproduce whole files), `HTTPRequest`'s and `HTTPResponse`'s `Sendable` conformance, the `annotations:` array-literal form of `Tool`, and `Tool.Annotations` hint names `.readOnly` and `.destructive`. Each task that uses them says what to try if they don't compile or behave, under the SDK rule at the top.

### Risks

- **The SDK's behaviour over a socket.** The SDK is tested with its own HTTP hosts; this server frames responses itself. If a POST's SSE stream stays open after the response, `URLSession` and real clients would hang; Task 11 Step 4 says how to end it. The GET stream an MCP client opens for server notifications stays open by design and is kept alive by the SDK's pings; it ends when the client leaves or the server stops.
- **`NWListener` with `requiredLocalEndpoint`.** Binding to 127.0.0.1 this way, especially with port 0 in the tests, is the documented route but not one this repository has used; Task 11 gives the fallback and the `lsof` check.
- **App Transport Security** may refuse `URLSession`'s plain-HTTP requests to 127.0.0.1 in the tests; the fix (`NSAllowsLocalNetworking`) is in Task 11.
- **The test bundle in a hardened, sandboxed app.** Loading `SentinelCompanionAppTests` into the app may need hardened runtime off in Debug, and `import MCP` in the tests may need the product linked to the test target; Task 8 gives both fallbacks.
- **Swift 6 and Network.framework.** Callbacks run on the main queue and use `MainActor.assumeIsolated`; `@preconcurrency import Network` covers types not yet marked `Sendable`. If the compiler still objects, prefer a `nonisolated` hop over `@unchecked Sendable`.
- **`some TableColumnContent<Row, Never>`** needs the protocol's primary associated types; Task 6 says to inline the columns if it doesn't compile.
- **Regex masking cost.** A search over 5,000 log messages masks each one's text and metadata. That's two regular expressions per field, run only when an agent asks, so it should take milliseconds; if not, cache masked text per message ID.
- **Masking by name only.** A secret under an unlisted name, or in free text, reaches the agent. The settings pane says so, and Selected mode is the answer for sensitive sessions.

### Expected test counts

- `swift test`: 336 before, **394** after (6 known issues throughout): +12 redactor, +8 settings, +8 sharing (1 in `LiveBufferTests`), +18 facade reads, +12 mocks.
- `swift test` after the review fixes of Tasks 1–10: **423** (6 known issues).
- `SentinelCompanionAppTests`: **53** (1 SDK smoke, 17 tools, 18 HTTP, 17 server).
