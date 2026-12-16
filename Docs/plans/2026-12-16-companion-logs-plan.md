# Sentinel Companion: App Logs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show the messages an app stores in Pulse live in a Logs view in Sentinel Companion, next to the Network view, with a level filter, search and a detail pane.
**Architecture:** Log messages take the path requests already take: `PulseForwarder` turns Pulse's `messageStored` events into `RemoteLogMessage`s on the event feed, the device's `RemoteEventRecorder` keeps requests and messages in one list and forwards them as droppable `RemoteMessage`s, and the Mac's `RemoteDevice` keeps them in a second `LiveBuffer`. `SessionView` becomes a switcher between `NetworkView` (today's timeline, inspector and mock panel) and a new `LogsView`; the logic (`RemoteLogMessage`, `LiveBuffer`, `LogFilter`, the recorder) is plain Swift with Swift Testing tests.
**Tech Stack:** Swift 5.9 tools, SwiftPM, SwiftUI for macOS 13, Network.framework, Pulse 4/5 (iOS), Swift Testing.
---

**Design:** `Docs/plans/2026-12-16-companion-logs-design.md`. Read it first; where this plan differs, the "Notes" section at the end says why.

## Rules for whoever runs this

- **Indentation:** 4 spaces in Swift, as the rest of the repository (`CLAUDE.md` › Conventions).
- **No type-inferred `.init(...)`**: always write the type name (`RemoteLogMessage.Level(level)`, not `.init(level)`). Enum cases and static members (`.info`, `.shared`) are fine.
- **More than two arguments** in a call or a declaration: one per line, closing parenthesis on its own line. Two or fewer may stay on one line.
- **Comments** only where they explain something the code doesn't: a constraint, a workaround, a non-obvious decision. Doc comments (`///`) on types and on anything non-obvious. `// MARK: -` sections as in the surrounding files.
- **New Swift files** start with the Xcode header the other files use, line 3 being the module (target) name:
  ```swift
  //
  //  FileName.swift
  //  TargetName
  //
  //  Created by Nikola Simunko on 16.12.2026..
  //
  ```
  Renamed files keep their original "Created by" line.
- **APIs:** macOS 13 and iOS 15 only. Types shared across targets are `package`, not `public`.
- **Renames** go through `git mv`, so history follows the file.
- **Commits:** a short capitalised sentence like the history (`Follow new requests by scrolling the table itself, which ScrollViewReader can't reach`), no prefix such as `feat:`, no `Co-Authored-By` or any other AI attribution. Stage the exact paths each task lists, never `git add -A`. Never push.
- **Test commands** (from the repository root):
  - macOS unit tests: `swift test`. Baseline before Task 1: **309 tests pass, with 6 known issues**.
  - one suite: `swift test --filter <SuiteTypeName>` (only for suites that compile on macOS).
  - iOS unit tests (the `SentinelPulseTests` target and `DeviceSessionTests`, which are behind `#if os(iOS)`): `xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,id=50505C5C-A130-4607-A225-E7E1D7F72D2F'`, narrowed with `-only-testing:SentinelPulseTests` or `-only-testing:SentinelCompanionTests/DeviceSessionTests`.
  - Companion: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
  - iOS example: `xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-iOS -destination 'generic/platform=iOS Simulator' build`
  - macOS example: `xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-MacOS -destination 'platform=macOS' build`
- Which tests run where: `CompanionDeviceTests` is macOS-only (`RemoteDevice` is). `RemoteNetworkTests`, `LiveBufferTests`, `LogFilterTests` and `RemoteLogMessageTests` run on both. `PulseForwarderTests` and `DeviceSessionTests` are iOS-only.

## File map

**Created**

| Path | Responsibility |
|---|---|
| `Sentinel/Classes/Core/Internal/RemoteLogMessage.swift` | A logged message as the Companion shows it: level, label, text cut off at 64 KB, metadata, source location |
| `Tests/SentinelTests/Core/RemoteLogMessageTests.swift` | Cutting off the text, the file name, level order, coding |
| `SentinelCompanionKit/Logs/LogFilter.swift` | The Logs view's search and level threshold |
| `SentinelCompanionKit/Logs/LogTable.swift` | The messages table and the level tag |
| `SentinelCompanionKit/Logs/LogDetail.swift` | The selected message's detail pane |
| `SentinelCompanionKit/Logs/LogsView.swift` | Table and detail pane side by side, following the newest message |
| `SentinelCompanionKit/Session/NetworkView.swift` | Timeline, inspector and mock panel, moved out of `SessionView` |
| `SentinelCompanionKit/Session/NewestRowScroller.swift` | The table scroller, moved out of `TimelineTable.swift` so both tables use it |
| `Tests/SentinelCompanionTests/LogFilterTests.swift` | Level thresholds and search |

**Renamed (`git mv`)**

| From | To | Responsibility |
|---|---|---|
| `SentinelPulse/PulseNetworkForwarder.swift` | `SentinelPulse/PulseForwarder.swift` | Pulse requests and messages to the event feed |
| `Tests/SentinelPulseTests/PulseNetworkForwarderTests.swift` | `Tests/SentinelPulseTests/PulseForwarderTests.swift` | Its tests |
| `SentinelMacConnection/Internal/RemoteNetworkRecorder.swift` | `SentinelMacConnection/Internal/RemoteEventRecorder.swift` | The device's list of requests and messages (byte budget, plus at most 5,000 messages), forwarded to a connected Mac |
| `SentinelCompanionKit/Timeline/TimelineBuffer.swift` | `SentinelCompanionKit/Internal/LiveBuffer.swift` | Generic list with replacement in place, a cap and a pause queue |
| `Tests/SentinelCompanionTests/TimelineBufferTests.swift` | `Tests/SentinelCompanionTests/LiveBufferTests.swift` | Its tests |

**Modified**

| Path | Change |
|---|---|
| `Sentinel/Classes/Core/Internal/SentinelEventFeed.swift` | `SentinelEvent.logMessage` |
| `SentinelPulse/PulseTool.swift` | Calls `PulseForwarder`; doc comment mentions messages |
| `SentinelRemote/RemoteMessage.swift` | `logMessage`, `droppedNetworkEntries` → `droppedEvents`, `RemoteMessage(_ event: SentinelEvent)` |
| `SentinelRemote/RemoteBacklog.swift` | Sends `droppedEvents` |
| `SentinelRemote/RemoteHandshake.swift` | `protocolVersion` 1 → 2 |
| `SentinelMacConnection/Internal/DeviceSession.swift` | Uses `RemoteEventRecorder`, forwards any event |
| `SentinelCompanionKit/Internal/RemoteDevice.swift` | `LiveBuffer`s for timeline and logs, `droppedEventCount`, `clearLogs()`, `isPaused`, pause both |
| `SentinelCompanionKit/Timeline/TimelineItem.swift` | Doc comment no longer promises a log case |
| `SentinelCompanionKit/Session/SessionView.swift` | Network / Logs switcher, per-view state, toolbar per view |
| `SentinelCompanionKit/Session/TimelineTable.swift` | Scroller moved out |
| `SentinelCompanionKit/Presentation/Presentation.swift` | Level title and colour, message summary and source, time with milliseconds |
| `Tests/SentinelCompanionTests/CompanionTestSupport.swift` | `RemoteLogMessage.sample(...)` |
| `Tests/SentinelCompanionTests/RemoteTestSupport.swift` | Test helper `RemoteEventRecorder` → `ConnectionEventLog` (name clash) |
| `Tests/SentinelCompanionTests/RemoteConnectionTests.swift` | Same helper rename |
| `Tests/SentinelCompanionTests/RemoteNetworkTests.swift` | Recorder and connection tests for events |
| `Tests/SentinelCompanionTests/CompanionDeviceTests.swift` | Helper rename, `droppedEventCount`, cap constant, log tests |
| `Tests/SentinelCompanionTests/DeviceSessionTests.swift` | `RemoteEventRecorder`, `recordedEvents` |
| `Example/iOSExample/SwiftUI/MenuView.swift` | "Pulse logs" section with buttons that store messages |
| `README.md`, `Sentinel/Documentation.docc/Articles/Setup.md`, `CHANGELOG.md`, `CLAUDE.md` | Docs |

**Deleted:** nothing. The `SentinelCompanionKit/Timeline/` folder keeps `TimelineItem.swift` and `TimelineFilter.swift`.

---

## Task 1: The log message and the feed event

**Files:**
- Create: `Sentinel/Classes/Core/Internal/RemoteLogMessage.swift`
- Create: `Tests/SentinelTests/Core/RemoteLogMessageTests.swift`
- Modify: `Sentinel/Classes/Core/Internal/SentinelEventFeed.swift`, `SentinelMacConnection/Internal/RemoteNetworkRecorder.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/SentinelTests/Core/RemoteLogMessageTests.swift`:

```swift
//
//  RemoteLogMessageTests.swift
//  SentinelTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import Testing
@testable import Sentinel

@Suite("Log message")
struct RemoteLogMessageTests {

    @Test("A short text is kept whole")
    func shortText() {
        let message = message(text: "Signed in")

        #expect(message.text == "Signed in")
        #expect(!message.isTruncated)
    }

    @Test("A long text is cut off at a character boundary within the limit")
    func longText() {
        let filler = String(repeating: "a", count: RemoteLogMessage.maximumTextLength - 1)

        // "é" takes two bytes, so it would end one byte past the limit.
        let message = message(text: filler + "\u{E9}" + "tail")

        #expect(message.text == filler)
        #expect(message.isTruncated)
    }

    @Test("A character made of several scalars isn't split")
    func characterOfSeveralScalars() {
        let filler = String(repeating: "a", count: RemoteLogMessage.maximumTextLength - 4)

        // 👍🏽 is two scalars of four bytes each; the first alone would fit exactly.
        let message = message(text: filler + "👍🏽")

        #expect(message.text == filler)
        #expect(message.isTruncated)
    }

    @Test("The file is kept as its name, without its folders")
    func fileName() {
        let message = RemoteLogMessage(
            createdAt: Date(timeIntervalSinceReferenceDate: 100),
            level: RemoteLogMessage.Level.info,
            label: "auth",
            text: "Signed in",
            file: "/Users/someone/App/Sources/LoginViewModel.swift",
            function: "signIn()",
            line: 42
        )

        #expect(message.file == "LoginViewModel.swift")
    }

    @Test("Levels go from trace to critical")
    func levelOrder() {
        #expect(RemoteLogMessage.Level.allCases.sorted() == RemoteLogMessage.Level.allCases)
        #expect(RemoteLogMessage.Level.trace < RemoteLogMessage.Level.debug)
        #expect(RemoteLogMessage.Level.error < RemoteLogMessage.Level.critical)
    }

    @Test("A message comes through encoding and decoding unchanged")
    func coding() throws {
        let original = message(
            text: "Token expires soon",
            metadata: ["user": "42"]
        )

        let data = try JSONEncoder().encode(original)

        #expect(try JSONDecoder().decode(RemoteLogMessage.self, from: data) == original)
    }

    private func message(text: String, metadata: [String: String] = [:]) -> RemoteLogMessage {
        RemoteLogMessage(
            createdAt: Date(timeIntervalSinceReferenceDate: 100),
            level: RemoteLogMessage.Level.info,
            label: "auth",
            text: text,
            metadata: metadata,
            file: "Session.swift",
            function: "signIn()",
            line: 42
        )
    }
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `swift test --filter RemoteLogMessageTests`
Expected: the build fails with `cannot find 'RemoteLogMessage' in scope`.

- [ ] **Step 3: Add the message**

`Sentinel/Classes/Core/Internal/RemoteLogMessage.swift`:

```swift
//
//  RemoteLogMessage.swift
//  Sentinel
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation

/// A message the app logged, as Sentinel Companion shows it.
///
/// It doesn't depend on where it was logged, so sources other than Pulse can produce it too.
package struct RemoteLogMessage: Codable, Equatable, Identifiable, Sendable {

    /// Pulse's levels, which are SwiftLog's, from the least severe.
    package enum Level: String, CaseIterable, Codable, Comparable, Sendable {
        case trace
        case debug
        case info
        case notice
        case warning
        case error
        case critical

        package static func < (lhs: Level, rhs: Level) -> Bool {
            lhs.severity < rhs.severity
        }

        private var severity: Int {
            Level.allCases.firstIndex(of: self) ?? 0
        }
    }

    /// Longer texts are cut off, so one huge message doesn't hold up everything else on the connection.
    package static let maximumTextLength = 64 * 1024

    package var id: UUID
    package var createdAt: Date
    package var level: Level
    package var label: String
    /// The text, cut off at ``maximumTextLength`` bytes of UTF-8.
    package var text: String
    package var isTruncated: Bool
    package var metadata: [String: String]
    /// The name of the file the message was logged in, without its folders.
    package var file: String
    package var function: String
    package var line: Int

    /// Cuts `text` off at ``maximumTextLength`` bytes and `file` down to its name.
    package init(
        id: UUID = UUID(),
        createdAt: Date,
        level: Level,
        label: String,
        text: String,
        metadata: [String: String] = [:],
        file: String,
        function: String,
        line: Int
    ) {
        self.id = id
        self.createdAt = createdAt
        self.level = level
        self.label = label
        if text.utf8.count > Self.maximumTextLength {
            self.text = Self.prefix(of: text, maximumUTF8Count: Self.maximumTextLength)
            isTruncated = true
        } else {
            self.text = text
            isTruncated = false
        }
        self.metadata = metadata
        self.file = (file as NSString).lastPathComponent
        self.function = function
        self.line = line
    }

    /// Roughly the bytes the message takes, to keep the buffered events within a budget.
    package var approximateSize: Int {
        let metadataSize = metadata.reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }
        return text.utf8.count + label.utf8.count + metadataSize + file.utf8.count + function.utf8.count
    }
}

// MARK: - Cutting off

private extension RemoteLogMessage {

    /// The longest run of whole characters from the start of `text` that fits in `maximumUTF8Count` bytes.
    static func prefix(of text: String, maximumUTF8Count: Int) -> String {
        var text = text
        // A bridged string may be stored as UTF-16; in native UTF-8 storage, UTF-8 and character indices
        // compare by byte offset.
        text.makeContiguousUTF8()
        let limit = text.utf8.index(text.utf8.startIndex, offsetBy: maximumUTF8Count)
        var end = text.startIndex
        while end < text.endIndex {
            let next = text.index(after: end)
            guard next <= limit else { break }
            end = next
        }
        return String(text[..<end])
    }
}
```

- [ ] **Step 4: Let the feed carry it**

In `Sentinel/Classes/Core/Internal/SentinelEventFeed.swift`, replace:

```swift
package enum SentinelEvent: Equatable, Sendable {
    case networkEntry(RemoteNetworkEntry)
}
```

with:

```swift
package enum SentinelEvent: Equatable, Sendable {
    case networkEntry(RemoteNetworkEntry)
    case logMessage(RemoteLogMessage)
}
```

The device's recorder switches over `SentinelEvent` exhaustively, so it stops compiling. Until Task 4 makes it record messages, it ignores them. In `SentinelMacConnection/Internal/RemoteNetworkRecorder.swift`, replace:

```swift
            feed.setListener { [weak self] event in
                switch event {
                case .networkEntry(let entry):
                    self?.record(entry)
                }
            }
```

with:

```swift
            feed.setListener { [weak self] event in
                if case .networkEntry(let entry) = event {
                    self?.record(entry)
                }
            }
```

- [ ] **Step 5: Run the tests**

Run: `swift test --filter RemoteLogMessageTests`
Expected: 6 tests pass.

Run: `swift test`
Expected: all pass (315 tests, 6 known issues).

- [ ] **Step 6: Commit**

```bash
git add Sentinel/Classes/Core/Internal/RemoteLogMessage.swift Sentinel/Classes/Core/Internal/SentinelEventFeed.swift SentinelMacConnection/Internal/RemoteNetworkRecorder.swift Tests/SentinelTests/Core/RemoteLogMessageTests.swift
git commit -m "Describe a logged message for Sentinel Companion and let the event feed carry it"
```

---

## Task 2: Pulse forwards its messages

**Files:**
- Rename: `SentinelPulse/PulseNetworkForwarder.swift` → `SentinelPulse/PulseForwarder.swift`
- Rename: `Tests/SentinelPulseTests/PulseNetworkForwarderTests.swift` → `Tests/SentinelPulseTests/PulseForwarderTests.swift`
- Modify: `SentinelPulse/PulseTool.swift`

Every file that names `PulseNetworkForwarder`: `SentinelPulse/PulseNetworkForwarder.swift`, `SentinelPulse/PulseTool.swift`, `Tests/SentinelPulseTests/PulseNetworkForwarderTests.swift`. (The older plans in `Docs/plans/` mention it too; they're history and stay as they are.)

- [ ] **Step 1: Rename the files**

```bash
git mv SentinelPulse/PulseNetworkForwarder.swift SentinelPulse/PulseForwarder.swift
git mv Tests/SentinelPulseTests/PulseNetworkForwarderTests.swift Tests/SentinelPulseTests/PulseForwarderTests.swift
```

- [ ] **Step 2: Write the failing tests**

Replace the whole of `Tests/SentinelPulseTests/PulseForwarderTests.swift` with:

```swift
//
//  PulseForwarderTests.swift
//  SentinelPulseTests
//
//  Created by Nikola Simunko on 13.10.2026..
//

#if os(iOS)
import Foundation
import Pulse
import Sentinel
import Testing
@testable import SentinelPulse

@Suite("Pulse events for Sentinel Companion")
struct PulseForwarderTests {

    private let taskID = UUID()
    private let createdAt = Date(timeIntervalSinceReferenceDate: 100)

    // MARK: - Requests

    @Test("A started request becomes an entry still in flight")
    func created() throws {
        let event = LoggerStore.Event.networkTaskCreated(
            LoggerStore.Event.NetworkTaskCreated(
                taskId: taskID,
                taskType: .dataTask,
                createdAt: createdAt,
                originalRequest: request(headers: ["Accept": "application/json"]),
                currentRequest: nil,
                label: nil,
                taskDescription: nil
            )
        )

        let entry = try #require(RemoteNetworkEntry(event: event))

        #expect(entry.id == taskID)
        #expect(entry.method == "POST")
        #expect(entry.url == "https://example.com/products")
        #expect(entry.requestHeaders == ["Accept": "application/json"])
        #expect(!entry.isCompleted)
        #expect(!entry.isMocked)
    }

    @Test("A finished request carries its response, bodies and duration")
    func completed() throws {
        let entry = try #require(RemoteNetworkEntry(event: completedEvent(requestHeaders: [:], responseBody: Data("[]".utf8))))

        #expect(entry.statusCode == 200)
        #expect(entry.responseHeaders == ["Content-Type": "application/json"])
        #expect(entry.requestBody?.data == Data("{}".utf8))
        #expect(entry.responseBody?.data == Data("[]".utf8))
        #expect(entry.isCompleted)
    }

    @Test("A request an API mock answered is marked mocked")
    func mocked() throws {
        let event = completedEvent(requestHeaders: ["X-PulseRequestMocked": "true"], responseBody: nil)

        #expect(try #require(RemoteNetworkEntry(event: event)).isMocked)
    }

    @Test("A large response body is cut off")
    func truncated() throws {
        let event = completedEvent(requestHeaders: [:], responseBody: Data(count: RemoteNetworkEntry.maximumBodySize * 2))

        let body = try #require(RemoteNetworkEntry(event: event)?.responseBody)

        #expect(body.isTruncated)
        #expect(body.size == RemoteNetworkEntry.maximumBodySize * 2)
    }

    @Test("Progress updates aren't forwarded")
    func progress() {
        let progress = LoggerStore.Event.networkTaskProgressUpdated(
            LoggerStore.Event.NetworkTaskProgressUpdated(
                taskId: taskID,
                url: nil,
                completedUnitCount: 1,
                totalUnitCount: 2
            )
        )

        #expect(RemoteNetworkEntry(event: progress) == nil)
        #expect(SentinelEvent(event: progress) == nil)
    }

    @Test("A finished request becomes a request event, not a message")
    func requestEvent() throws {
        let event = try #require(SentinelEvent(event: completedEvent(requestHeaders: [:], responseBody: nil)))

        #expect(event.request?.id == taskID)
        #expect(event.message == nil)
    }

    // MARK: - Messages

    @Test("A stored message keeps its time, level, label, text, metadata and where it was logged")
    func message() throws {
        let message = try #require(SentinelEvent(event: messageEvent())?.message)

        #expect(message.createdAt == createdAt)
        #expect(message.level == RemoteLogMessage.Level.warning)
        #expect(message.label == "auth")
        #expect(message.text == "Token expires soon")
        #expect(message.metadata == ["user": "42"])
        #expect(message.file == "Session.swift")
        #expect(message.function == "refresh()")
        #expect(message.line == 42)
        #expect(!message.isTruncated)
    }

    @Test("A message without metadata has none")
    func noMetadata() throws {
        let message = try #require(SentinelEvent(event: messageEvent(metadata: nil))?.message)

        #expect(message.metadata.isEmpty)
    }

    @Test("A long message is cut off at a character boundary")
    func longMessage() throws {
        let filler = String(repeating: "a", count: RemoteLogMessage.maximumTextLength - 1)

        let message = try #require(SentinelEvent(event: messageEvent(text: filler + "\u{E9}"))?.message)

        #expect(message.text == filler)
        #expect(message.isTruncated)
    }

    @Test("Each of Pulse's levels keeps its name")
    func levels() {
        let levels = LoggerStore.Level.allCases.map { RemoteLogMessage.Level($0) }

        #expect(levels.map(\.rawValue) == LoggerStore.Level.allCases.map(\.name))
    }

    // MARK: - Forwarding

    @Test("A store is forwarded once, however many tools show it")
    func forwardedOnce() throws {
        try withStore { store in
            let feed = SentinelEventFeed()
            var forwardedCount = 0
            feed.setListener { _ in forwardedCount += 1 }

            PulseForwarder.start(for: store, to: feed)
            PulseForwarder.start(for: store, to: feed)
            store.events.send(completedEvent(requestHeaders: [:], responseBody: nil))

            #expect(forwardedCount == 1)
        }
    }

    @Test("Nothing is forwarded while nobody listens")
    func notListening() throws {
        try withStore { store in
            let feed = SentinelEventFeed()
            var forwarded: [SentinelEvent] = []
            PulseForwarder.start(for: store, to: feed)

            store.storeMessage(
                label: "app",
                level: .info,
                message: "Nobody listens"
            )
            feed.setListener { forwarded.append($0) }

            #expect(forwarded.isEmpty)
        }
    }

    @Test("While someone listens, the store's messages and requests are forwarded in order")
    func forwards() throws {
        try withStore { store in
            let feed = SentinelEventFeed()
            var forwarded: [SentinelEvent] = []
            feed.setListener { forwarded.append($0) }
            PulseForwarder.start(for: store, to: feed)

            store.storeMessage(
                label: "auth",
                level: .notice,
                message: "Signed in"
            )
            store.events.send(completedEvent(requestHeaders: [:], responseBody: nil))

            #expect(forwarded.count == 2)
            #expect(forwarded.first?.message?.text == "Signed in")
            #expect(forwarded.first?.message?.level == RemoteLogMessage.Level.notice)
            #expect(forwarded.last?.request?.id == taskID)
        }
    }

    // MARK: - Helpers

    private func request(headers: [String: String]) -> NetworkLogger.Request {
        var urlRequest = URLRequest(url: URL(string: "https://example.com/products")!)
        urlRequest.httpMethod = "POST"
        headers.forEach { urlRequest.setValue($0.value, forHTTPHeaderField: $0.key) }
        return NetworkLogger.Request(urlRequest)
    }

    private func completedEvent(requestHeaders: [String: String], responseBody: Data?) -> LoggerStore.Event {
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com/products")!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return LoggerStore.Event.networkTaskCompleted(
            LoggerStore.Event.NetworkTaskCompleted(
                taskId: taskID,
                taskType: .dataTask,
                createdAt: createdAt,
                originalRequest: request(headers: requestHeaders),
                currentRequest: nil,
                response: NetworkLogger.Response(response),
                error: nil,
                requestBody: Data("{}".utf8),
                responseBody: responseBody,
                metrics: nil,
                label: nil,
                taskDescription: nil
            )
        )
    }

    private func messageEvent(
        text: String = "Token expires soon",
        metadata: [String: String]? = ["user": "42"]
    ) -> LoggerStore.Event {
        LoggerStore.Event.messageStored(
            LoggerStore.Event.MessageCreated(
                createdAt: createdAt,
                label: "auth",
                level: LoggerStore.Level.warning,
                message: text,
                metadata: metadata,
                file: "/Users/someone/App/Sources/Session.swift",
                function: "refresh()",
                line: 42
            )
        )
    }

    /// Runs `body` with a store of its own in a folder that's removed afterwards.
    private func withStore(_ body: (LoggerStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SentinelPulseTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LoggerStore(storeURL: directory.appendingPathComponent("logs.pulse"), options: [.create])
        try body(store)
    }
}

private extension SentinelEvent {

    var message: RemoteLogMessage? {
        if case .logMessage(let message) = self { return message }
        return nil
    }

    var request: RemoteNetworkEntry? {
        if case .networkEntry(let entry) = self { return entry }
        return nil
    }
}
#endif
```

- [ ] **Step 3: Run them to see them fail**

Run: `xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,id=50505C5C-A130-4607-A225-E7E1D7F72D2F' -only-testing:SentinelPulseTests`
Expected: the build fails with `cannot find 'PulseForwarder' in scope` and `no exact matches in call to initializer` for `SentinelEvent(event:)`.

- [ ] **Step 4: Forward messages**

Replace the whole of `SentinelPulse/PulseForwarder.swift` with:

```swift
//
//  PulseForwarder.swift
//  SentinelPulse
//
//  Created by Nikola Simunko on 13.10.2026..
//

#if os(iOS)

import Combine
import Foundation
import Pulse
import Sentinel

/// Hands the requests and messages Pulse stores to the event feed. It builds nothing while nobody listens,
/// which is whenever the app's Mac connection is switched off.
final class PulseForwarder {

    private static let lock = NSLock()
    private static var forwarders: [ObjectIdentifier: PulseForwarder] = [:]

    private let subscription: AnyCancellable

    /// Starts forwarding the store's requests and messages. A store is forwarded once, however many tools
    /// show it.
    static func start(for store: LoggerStore, to feed: SentinelEventFeed = .shared) {
        lock.lock()
        defer { lock.unlock() }
        let id = ObjectIdentifier(store)
        guard forwarders[id] == nil else { return }
        forwarders[id] = PulseForwarder(store: store, feed: feed)
    }

    private init(store: LoggerStore, feed: SentinelEventFeed) {
        // Pulse sends events on the thread that logged them; the feed takes them from any thread.
        subscription = store.events.sink { event in
            // Building an event copies bodies and texts, so skip it when nobody listens.
            guard feed.isListening, let event = SentinelEvent(event: event) else { return }
            feed.send(event)
        }
    }
}

// MARK: - Pulse events

extension SentinelEvent {

    /// The event for a stored message or for a request that started or finished, or `nil` for a progress
    /// update, which the Mac has nothing to show for. Only `storeMessage` sends `messageStored`; Pulse's
    /// network logging sends its own events, so requests don't come through as messages too.
    init?(event: LoggerStore.Event) {
        switch event {
        case .messageStored(let message):
            self = SentinelEvent.logMessage(RemoteLogMessage(message: message))
        case .networkTaskCreated, .networkTaskCompleted:
            guard let entry = RemoteNetworkEntry(event: event) else { return nil }
            self = SentinelEvent.networkEntry(entry)
        case .networkTaskProgressUpdated:
            return nil
        }
    }
}

extension RemoteLogMessage {

    init(message: LoggerStore.Event.MessageCreated) {
        self.init(
            createdAt: message.createdAt,
            level: RemoteLogMessage.Level(message.level),
            label: message.label,
            text: message.message,
            metadata: message.metadata ?? [:],
            file: message.file,
            function: message.function,
            line: Int(message.line)
        )
    }
}

extension RemoteLogMessage.Level {

    init(_ level: LoggerStore.Level) {
        switch level {
        case .trace: self = .trace
        case .debug: self = .debug
        case .info: self = .info
        case .notice: self = .notice
        case .warning: self = .warning
        case .error: self = .error
        case .critical: self = .critical
        }
    }
}

extension RemoteNetworkEntry {

    /// The entry for a request that started or finished, or `nil` for any other event. Progress updates are
    /// left out: the Mac has nothing to show for them.
    init?(event: LoggerStore.Event) {
        switch event {
        case .networkTaskCreated(let task):
            let request = task.currentRequest ?? task.originalRequest
            let requestHeaders = request.headers ?? [:]
            self.init(
                id: task.taskId,
                createdAt: task.createdAt,
                method: request.httpMethod ?? "GET",
                url: request.url?.absoluteString ?? "",
                requestHeaders: requestHeaders,
                isMocked: RemoteNetworkEntry.isMocked(requestHeaders: requestHeaders, responseHeaders: [:])
            )
        case .networkTaskCompleted(let task):
            let request = task.currentRequest ?? task.originalRequest
            let requestHeaders = request.headers ?? [:]
            let responseHeaders = task.response?.headers ?? [:]
            self.init(
                id: task.taskId,
                createdAt: task.createdAt,
                method: request.httpMethod ?? "GET",
                url: request.url?.absoluteString ?? "",
                requestHeaders: requestHeaders,
                requestBody: task.requestBody.map(Body.init(data:)),
                statusCode: task.response?.statusCode,
                responseHeaders: responseHeaders,
                responseBody: task.responseBody.map(Body.init(data:)),
                errorDescription: task.error.map { error in
                    error.error?.localizedDescription ?? error.debugDescription
                },
                duration: task.metrics?.taskInterval.duration ?? Date().timeIntervalSince(task.createdAt),
                isMocked: RemoteNetworkEntry.isMocked(requestHeaders: requestHeaders, responseHeaders: responseHeaders)
            )
        case .messageStored, .networkTaskProgressUpdated:
            return nil
        @unknown default:
            return nil
        }
    }
}

#endif
```

(`RemoteNetworkEntry(event:)` is unchanged.)

- [ ] **Step 5: Point the tool at the renamed forwarder**

In `SentinelPulse/PulseTool.swift`, replace:

```swift
/// While the app is connected to Sentinel Companion through `MacConnectionTool`, the requests Pulse logs
/// also show up live on the Mac.
```

with:

```swift
/// While the app is connected to Sentinel Companion through `MacConnectionTool`, the requests and messages
/// Pulse stores also show up live on the Mac.
```

and replace `PulseNetworkForwarder.start(for: store)` with `PulseForwarder.start(for: store)`.

Check nothing names the old type: `grep -rn "PulseNetworkForwarder" --include=*.swift SentinelPulse Tests Sentinel SentinelRemote SentinelMacConnection SentinelCompanionKit Example`
Expected: no output.

- [ ] **Step 6: Run the tests**

Run: `xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,id=50505C5C-A130-4607-A225-E7E1D7F72D2F' -only-testing:SentinelPulseTests`
Expected: `** TEST SUCCEEDED **`, 13 tests in "Pulse events for Sentinel Companion" and 3 in "Pulse tool".

Run: `swift test`
Expected: all pass (SentinelPulse's sources are iOS-only, so macOS is unchanged).

- [ ] **Step 7: Commit**

```bash
git add SentinelPulse/PulseForwarder.swift SentinelPulse/PulseNetworkForwarder.swift SentinelPulse/PulseTool.swift Tests/SentinelPulseTests/PulseForwarderTests.swift Tests/SentinelPulseTests/PulseNetworkForwarderTests.swift
git commit -m "Forward the messages Pulse stores to the event feed"
```

---

## Task 3: Log messages on the connection

**Files:**
- Modify: `SentinelRemote/RemoteMessage.swift`, `SentinelRemote/RemoteBacklog.swift`, `SentinelRemote/RemoteHandshake.swift`
- Modify: `SentinelCompanionKit/Internal/RemoteDevice.swift`, `SentinelCompanionKit/Session/SessionView.swift`
- Modify: `Tests/SentinelCompanionTests/CompanionTestSupport.swift`, `Tests/SentinelCompanionTests/RemoteNetworkTests.swift`, `Tests/SentinelCompanionTests/CompanionDeviceTests.swift`

Every use of `droppedNetworkEntries`: `SentinelRemote/RemoteMessage.swift`, `SentinelRemote/RemoteBacklog.swift`, `SentinelCompanionKit/Internal/RemoteDevice.swift`, `Tests/SentinelCompanionTests/RemoteNetworkTests.swift` (1), `Tests/SentinelCompanionTests/CompanionDeviceTests.swift` (2).
Every use of `droppedNetworkEntryCount` (renamed `droppedEventCount`): `SentinelCompanionKit/Internal/RemoteDevice.swift` (3), `SentinelCompanionKit/Session/SessionView.swift` (2), `Tests/SentinelCompanionTests/CompanionDeviceTests.swift` (2).

- [ ] **Step 1: Add a sample message to the test support**

Append to `Tests/SentinelCompanionTests/CompanionTestSupport.swift`:

```swift

extension RemoteLogMessage {

    /// An `info` message from the `app` label, unless told otherwise.
    static func sample(
        createdAt: Date = Date(),
        level: RemoteLogMessage.Level = RemoteLogMessage.Level.info,
        label: String = "app",
        text: String = "Signed in",
        metadata: [String: String] = [:]
    ) -> RemoteLogMessage {
        RemoteLogMessage(
            createdAt: createdAt,
            level: level,
            label: label,
            text: text,
            metadata: metadata,
            file: "Session.swift",
            function: "signIn()",
            line: 42
        )
    }
}
```

- [ ] **Step 2: Write the failing tests**

In `Tests/SentinelCompanionTests/RemoteNetworkTests.swift`:

1. In `overLimit()`, replace

   ```swift
           #expect(backlog.messages(for: .networkEntry(second), isDroppable: true) == [.droppedNetworkEntries(1), .networkEntry(second)])
   ```

   with

   ```swift
           #expect(backlog.messages(for: .networkEntry(second), isDroppable: true) == [.droppedEvents(1), .networkEntry(second)])
   ```

2. After `overLimit()`, add:

   ```swift

       @Test("Left-out requests and messages are counted together")
       func droppedBothKinds() {
           var backlog = RemoteBacklog(limit: 100)
           let next = RemoteLogMessage.sample()
           backlog.add(100)

           #expect(backlog.messages(for: .networkEntry(entry()), isDroppable: true).isEmpty)
           #expect(backlog.messages(for: .logMessage(RemoteLogMessage.sample()), isDroppable: true).isEmpty)

           backlog.remove(100)

           #expect(backlog.messages(for: .logMessage(next), isDroppable: true) == [.droppedEvents(2), .logMessage(next)])
       }

       // MARK: - Messages

       @Test("Each event the app records goes to the Mac as its own message")
       func eventMessages() {
           let request = entry()
           let message = RemoteLogMessage.sample()

           #expect(RemoteMessage(SentinelEvent.networkEntry(request)) == .networkEntry(request))
           #expect(RemoteMessage(SentinelEvent.logMessage(message)) == .logMessage(message))
       }
   ```

3. After `overConnection()`, add:

   ```swift

       @Test("Log messages reach the Mac over the connection")
       func logMessageOverConnection() async throws {
           let loopback = try RemoteLoopback()
           try await loopback.start()
           try await loopback.pair()
           let message = RemoteLogMessage.sample(createdAt: Date(timeIntervalSinceReferenceDate: 0))

           loopback.deviceConnection?.send(.logMessage(message), isDroppable: true)

           #expect(try await loopback.macEvents.next() == .message(.logMessage(message)))
       }
   ```

In `Tests/SentinelCompanionTests/CompanionDeviceTests.swift`, in `droppedAndCleared()`, replace:

```swift
        device.handle(.droppedNetworkEntries(2))
        device.handle(.droppedNetworkEntries(3))

        #expect(device.droppedNetworkEntryCount == 5)
```

with:

```swift
        device.handle(.droppedEvents(2))
        device.handle(.droppedEvents(3))

        #expect(device.droppedEventCount == 5)
```

and `#expect(device.droppedNetworkEntryCount == 0)` with `#expect(device.droppedEventCount == 0)`.

- [ ] **Step 3: Run them to see them fail**

Run: `swift test --filter RemoteNetworkTests`
Expected: the build fails with `type 'RemoteMessage' has no member 'droppedEvents'` and `type 'RemoteMessage' has no member 'logMessage'`.

- [ ] **Step 4: Add the messages**

In `SentinelRemote/RemoteMessage.swift`, replace:

```swift
    case networkEntry(RemoteNetworkEntry)
    /// Network entries left out because the connection fell behind.
    case droppedNetworkEntries(Int)
```

with:

```swift
    case networkEntry(RemoteNetworkEntry)
    case logMessage(RemoteLogMessage)
    /// Requests and messages left out because the connection fell behind.
    case droppedEvents(Int)
```

and append to the end of the file:

```swift

// MARK: - Events

package extension RemoteMessage {

    /// The message that carries what the app did to the Mac.
    init(_ event: SentinelEvent) {
        switch event {
        case .networkEntry(let entry):
            self = RemoteMessage.networkEntry(entry)
        case .logMessage(let message):
            self = RemoteMessage.logMessage(message)
        }
    }
}
```

In `SentinelRemote/RemoteBacklog.swift`, replace:

```swift
        return droppedCount > 0 ? [RemoteMessage.droppedNetworkEntries(droppedCount), message] : [message]
```

with:

```swift
        return droppedCount > 0 ? [RemoteMessage.droppedEvents(droppedCount), message] : [message]
```

In `SentinelRemote/RemoteHandshake.swift`, replace `static let protocolVersion = 1` with `static let protocolVersion = 2`. (Version 2 adds `logMessage` and renames `droppedNetworkEntries`; a Companion and a device on different versions say one needs updating, through the existing `unsupportedVersion` path.)

- [ ] **Step 5: Count left-out events on the Mac**

In `SentinelCompanionKit/Internal/RemoteDevice.swift`, replace:

```swift
    /// Requests the device left out because the connection fell behind.
    @Published private(set) var droppedNetworkEntryCount = 0
```

with:

```swift
    /// Requests and messages the device left out because the connection fell behind.
    @Published private(set) var droppedEventCount = 0
```

replace:

```swift
        case .droppedNetworkEntries(let count):
            droppedNetworkEntryCount += count
```

with:

```swift
        case .droppedEvents(let count):
            droppedEventCount += count
```

and in `clearTimeline()` replace `droppedNetworkEntryCount = 0` with `droppedEventCount = 0`.

In `SentinelCompanionKit/Session/SessionView.swift`, replace:

```swift
        if device.droppedNetworkEntryCount > 0 {
            banner("\(device.droppedNetworkEntryCount) requests were left out because the connection fell behind.")
        }
```

with:

```swift
        if device.droppedEventCount > 0 {
            banner("\(device.droppedEventCount) requests and messages were left out because the connection fell behind.")
        }
```

Check: `grep -rn "droppedNetworkEntr" --include=*.swift Sentinel SentinelRemote SentinelMacConnection SentinelCompanionKit Tests`
Expected: no output.

- [ ] **Step 6: Run the tests**

Run: `swift test --filter RemoteNetworkTests`
Expected: all pass, including the three new ones.

Run: `swift test`
Expected: all pass (318 tests, 6 known issues).

- [ ] **Step 7: Commit**

```bash
git add SentinelRemote/RemoteMessage.swift SentinelRemote/RemoteBacklog.swift SentinelRemote/RemoteHandshake.swift SentinelCompanionKit/Internal/RemoteDevice.swift SentinelCompanionKit/Session/SessionView.swift Tests/SentinelCompanionTests/CompanionTestSupport.swift Tests/SentinelCompanionTests/RemoteNetworkTests.swift Tests/SentinelCompanionTests/CompanionDeviceTests.swift
git commit -m "Send log messages to the Mac and count what's left out as events"
```

---

## Task 4: The device records requests and messages in one list

**Files:**
- Modify: `Tests/SentinelCompanionTests/RemoteTestSupport.swift`, `Tests/SentinelCompanionTests/CompanionDeviceTests.swift`, `Tests/SentinelCompanionTests/RemoteConnectionTests.swift` (test helper rename)
- Rename: `SentinelMacConnection/Internal/RemoteNetworkRecorder.swift` → `SentinelMacConnection/Internal/RemoteEventRecorder.swift`
- Modify: `SentinelMacConnection/Internal/DeviceSession.swift`
- Modify: `Tests/SentinelCompanionTests/RemoteNetworkTests.swift`, `Tests/SentinelCompanionTests/DeviceSessionTests.swift`

Every file that names `RemoteNetworkRecorder`: `SentinelMacConnection/Internal/RemoteNetworkRecorder.swift`, `SentinelMacConnection/Internal/DeviceSession.swift` (2), `Tests/SentinelCompanionTests/RemoteNetworkTests.swift` (7), `Tests/SentinelCompanionTests/DeviceSessionTests.swift` (1). Every use of `recordedEntries` (renamed `recordedEvents`): `RemoteNetworkTests.swift` (5), `DeviceSessionTests.swift` (2).

Besides the byte budget, the recorder keeps at most `RemoteEventRecorder.maximumLogMessageCount` (5,000) log messages, dropping the oldest message first; requests keep only the byte budget. It counts messages as they're recorded and removed, so a new message doesn't search the list.

The test target already has a class named `RemoteEventRecorder` (in `RemoteTestSupport.swift`, collecting a connection's events). A type in the test module shadows the one it imports, so it would hide the recorder. It's renamed first, to `ConnectionEventLog`. Its users: `RemoteTestSupport.swift` (4), `CompanionDeviceTests.swift` (5), `RemoteConnectionTests.swift` (1).

- [ ] **Step 1: Rename the test helper**

```bash
sed -i '' 's/RemoteEventRecorder/ConnectionEventLog/g' Tests/SentinelCompanionTests/RemoteTestSupport.swift Tests/SentinelCompanionTests/CompanionDeviceTests.swift Tests/SentinelCompanionTests/RemoteConnectionTests.swift
```

Run: `grep -rn "RemoteEventRecorder" Tests`
Expected: no output.

Run: `swift test`
Expected: all pass, as before.

- [ ] **Step 2: Rename the recorder's file**

```bash
git mv SentinelMacConnection/Internal/RemoteNetworkRecorder.swift SentinelMacConnection/Internal/RemoteEventRecorder.swift
```

- [ ] **Step 3: Write the failing tests**

Replace the whole of `Tests/SentinelCompanionTests/RemoteNetworkTests.swift` with:

```swift
//
//  RemoteNetworkTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 13.10.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit
@testable import SentinelMacConnection
@testable import SentinelRemote

@Suite("Remote network log")
struct RemoteNetworkTests {

    // MARK: - Entries

    @Test("A body over the limit is cut off and remembers its full size")
    func truncatedBody() {
        let body = RemoteNetworkEntry.Body(data: Data(count: RemoteNetworkEntry.maximumBodySize + 10))

        #expect(body.data.count == RemoteNetworkEntry.maximumBodySize)
        #expect(body.size == RemoteNetworkEntry.maximumBodySize + 10)
        #expect(body.isTruncated)
    }

    @Test("A body within the limit is kept whole")
    func wholeBody() {
        let body = RemoteNetworkEntry.Body(data: Data("{}".utf8))

        #expect(body.data == Data("{}".utf8))
        #expect(!body.isTruncated)
    }

    @Test("A request is marked mocked by Pulse's request header or the mock's response header, in any case")
    func mocked() {
        #expect(RemoteNetworkEntry.isMocked(requestHeaders: ["x-pulserequestmocked": "true"], responseHeaders: [:]))
        #expect(RemoteNetworkEntry.isMocked(requestHeaders: [:], responseHeaders: ["X-Sentinel-Mock": "products"]))
        #expect(!RemoteNetworkEntry.isMocked(requestHeaders: ["Accept": "*/*"], responseHeaders: ["Content-Type": "application/json"]))
    }

    // MARK: - Backlog

    @Test("Messages go out while the backlog is under its limit")
    func underLimit() {
        var backlog = RemoteBacklog(limit: 100)
        backlog.add(99)

        #expect(backlog.messages(for: .networkEntry(entry()), isDroppable: true).count == 1)
    }

    @Test("Droppable messages are left out over the limit, and counted when the backlog clears")
    func overLimit() {
        var backlog = RemoteBacklog(limit: 100)
        let first = entry()
        let second = entry()
        backlog.add(100)

        #expect(backlog.messages(for: .networkEntry(first), isDroppable: true).isEmpty)
        #expect(backlog.messages(for: .ping, isDroppable: false) == [.ping])

        backlog.remove(100)

        #expect(backlog.messages(for: .networkEntry(second), isDroppable: true) == [.droppedEvents(1), .networkEntry(second)])
        #expect(backlog.messages(for: .networkEntry(first), isDroppable: true) == [.networkEntry(first)])
    }

    @Test("Left-out requests and messages are counted together")
    func droppedBothKinds() {
        var backlog = RemoteBacklog(limit: 100)
        let next = RemoteLogMessage.sample()
        backlog.add(100)

        #expect(backlog.messages(for: .networkEntry(entry()), isDroppable: true).isEmpty)
        #expect(backlog.messages(for: .logMessage(RemoteLogMessage.sample()), isDroppable: true).isEmpty)

        backlog.remove(100)

        #expect(backlog.messages(for: .logMessage(next), isDroppable: true) == [.droppedEvents(2), .logMessage(next)])
    }

    // MARK: - Messages

    @Test("Each event the app records goes to the Mac as its own message")
    func eventMessages() {
        let request = entry()
        let message = RemoteLogMessage.sample()

        #expect(RemoteMessage(SentinelEvent.networkEntry(request)) == .networkEntry(request))
        #expect(RemoteMessage(SentinelEvent.logMessage(message)) == .logMessage(message))
    }

    // MARK: - Recorder

    @Test("While recording, the recorder keeps what the event feed sends, and stops listening when switched off")
    func recordsFromFeed() {
        let feed = SentinelEventFeed()
        let recorder = RemoteEventRecorder(feed: feed)
        let first = SentinelEvent.networkEntry(entry())
        let message = SentinelEvent.logMessage(RemoteLogMessage.sample())

        recorder.setRecording(true)
        feed.send(first)
        feed.send(message)

        #expect(recorder.recordedEvents == [first, message])

        recorder.setRecording(false)

        #expect(!feed.isListening)
    }

    @Test("Nothing is recorded while the Mac connection is off")
    func offRecordsNothing() {
        let recorder = RemoteEventRecorder()

        recorder.record(SentinelEvent.networkEntry(entry()))
        recorder.record(SentinelEvent.logMessage(RemoteLogMessage.sample()))

        #expect(recorder.recordedEvents.isEmpty)
    }

    @Test("A finished request replaces its started entry and moves to the end")
    func replacesEntry() {
        let recorder = RemoteEventRecorder()
        recorder.setRecording(true)
        var started = entry()
        let other = entry()
        recorder.record(SentinelEvent.networkEntry(started))
        recorder.record(SentinelEvent.networkEntry(other))

        started.duration = 0.2
        recorder.record(SentinelEvent.networkEntry(started))

        #expect(recorder.recordedEvents == [SentinelEvent.networkEntry(other), SentinelEvent.networkEntry(started)])
    }

    @Test("Requests and messages are kept in one list, in the order they were recorded")
    func oneList() {
        let recorder = RemoteEventRecorder()
        recorder.setRecording(true)
        let first = SentinelEvent.logMessage(RemoteLogMessage.sample(text: "First"))
        let request = SentinelEvent.networkEntry(entry())
        let second = SentinelEvent.logMessage(RemoteLogMessage.sample(text: "Second"))

        recorder.record(first)
        recorder.record(request)
        recorder.record(second)

        #expect(recorder.recordedEvents == [first, request, second])
    }

    @Test("The oldest requests go once the kept ones exceed the budget")
    func budget() {
        let first = entry(bodySize: 60)
        let second = entry(bodySize: 60)
        let recorder = RemoteEventRecorder(maximumSize: first.approximateSize + 10)
        recorder.setRecording(true)

        recorder.record(SentinelEvent.networkEntry(first))
        recorder.record(SentinelEvent.networkEntry(second))

        #expect(recorder.recordedEvents == [SentinelEvent.networkEntry(second)])
    }

    @Test("Messages count toward the same budget as requests")
    func messageBudget() {
        let old = RemoteLogMessage.sample(text: String(repeating: "a", count: 100))
        let new = RemoteLogMessage.sample(text: String(repeating: "b", count: 100))
        let recorder = RemoteEventRecorder(maximumSize: old.approximateSize + 10)
        recorder.setRecording(true)

        recorder.record(SentinelEvent.logMessage(old))
        recorder.record(SentinelEvent.logMessage(new))

        #expect(recorder.recordedEvents == [SentinelEvent.logMessage(new)])
    }

    @Test("At most 5,000 messages are kept, the oldest going first, while the requests between them stay")
    func messageCountCap() {
        let recorder = RemoteEventRecorder()
        recorder.setRecording(true)
        let first = SentinelEvent.logMessage(RemoteLogMessage.sample(text: "First"))
        var requests: [SentinelEvent] = []
        recorder.record(first)

        for index in 0..<RemoteEventRecorder.maximumLogMessageCount {
            if index % 1_000 == 0 {
                let request = SentinelEvent.networkEntry(entry())
                requests.append(request)
                recorder.record(request)
            }
            recorder.record(SentinelEvent.logMessage(RemoteLogMessage.sample()))
        }

        let events = recorder.recordedEvents
        let messageCount = events.filter { event in
            if case .logMessage = event { return true }
            return false
        }.count
        #expect(messageCount == RemoteEventRecorder.maximumLogMessageCount)
        #expect(!events.contains(first))
        #expect(requests.allSatisfy(events.contains))
    }

    @Test("A connected Mac gets the kept events first, then each new one")
    func forwarding() {
        let recorder = RemoteEventRecorder()
        recorder.setRecording(true)
        let kept = SentinelEvent.networkEntry(entry())
        let new = SentinelEvent.logMessage(RemoteLogMessage.sample())
        recorder.record(kept)
        var forwarded: [SentinelEvent] = []

        recorder.startForwarding { forwarded.append($0) }
        recorder.record(new)
        recorder.stopForwarding()
        recorder.record(SentinelEvent.networkEntry(entry()))

        #expect(forwarded == [kept, new])
    }

    @Test("Switching the connection off forgets the kept events")
    func switchingOff() {
        let recorder = RemoteEventRecorder()
        recorder.setRecording(true)
        recorder.record(SentinelEvent.networkEntry(entry()))
        recorder.record(SentinelEvent.logMessage(RemoteLogMessage.sample()))

        recorder.setRecording(false)

        #expect(recorder.recordedEvents.isEmpty)
    }

    // MARK: - Over the connection

    @Test("Requests reach the Mac over the connection")
    func overConnection() async throws {
        let loopback = try RemoteLoopback()
        try await loopback.start()
        try await loopback.pair()
        let request = entry(bodySize: 2_000)

        loopback.deviceConnection?.send(.networkEntry(request), isDroppable: true)

        #expect(try await loopback.macEvents.next() == .message(.networkEntry(request)))
    }

    @Test("Log messages reach the Mac over the connection")
    func logMessageOverConnection() async throws {
        let loopback = try RemoteLoopback()
        try await loopback.start()
        try await loopback.pair()
        let message = RemoteLogMessage.sample(createdAt: Date(timeIntervalSinceReferenceDate: 0))

        loopback.deviceConnection?.send(.logMessage(message), isDroppable: true)

        #expect(try await loopback.macEvents.next() == .message(.logMessage(message)))
    }

    @Test("A message the app logs goes from the feed through the recorder to the Mac")
    func messageFullTrip() async throws {
        let loopback = try RemoteLoopback()
        try await loopback.start()
        try await loopback.pair()
        let feed = SentinelEventFeed()
        let recorder = RemoteEventRecorder(feed: feed)
        let message = RemoteLogMessage.sample(createdAt: Date(timeIntervalSinceReferenceDate: 0))
        recorder.setRecording(true)
        recorder.startForwarding { [loopback] event in
            loopback.deviceConnection?.send(RemoteMessage(event), isDroppable: true)
        }

        feed.send(SentinelEvent.logMessage(message))

        #expect(try await loopback.macEvents.next() == .message(.logMessage(message)))
        recorder.setRecording(false)
    }

    // MARK: - Helpers

    private func entry(bodySize: Int = 0) -> RemoteNetworkEntry {
        RemoteNetworkEntry(
            id: UUID(),
            createdAt: Date(timeIntervalSinceReferenceDate: 0),
            method: "GET",
            url: "https://example.com/products",
            requestHeaders: [:],
            responseBody: bodySize > 0 ? RemoteNetworkEntry.Body(data: Data(count: bodySize)) : nil,
            isMocked: false
        )
    }
}
```

In `Tests/SentinelCompanionTests/DeviceSessionTests.swift` (iOS-only):

1. Replace `private let recorder = RemoteNetworkRecorder(feed: SentinelEventFeed())` with `private let recorder = RemoteEventRecorder(feed: SentinelEventFeed())`.
2. Replace each `recorder.record(entry())` (3 places) with `recorder.record(SentinelEvent.networkEntry(entry()))`.
3. Replace `#expect(recorder.recordedEntries.count == 1)` with `#expect(recorder.recordedEvents.count == 1)`, and `#expect(recorder.recordedEntries.isEmpty)` with `#expect(recorder.recordedEvents.isEmpty)`.
4. Rename the tests' descriptions: `"Switching on searches, starts recording requests and is remembered"` → `"Switching on searches, starts recording and is remembered"`, and `"Switching off stops searching and forgets the recorded requests"` → `"Switching off stops searching and forgets what was recorded"`.

- [ ] **Step 4: Run them to see them fail**

Run: `swift test --filter RemoteNetworkTests`
Expected: the build fails with `cannot find 'RemoteEventRecorder' in scope` (and `type 'RemoteEventRecorder' has no member 'maximumLogMessageCount'`).

- [ ] **Step 5: Record events**

Replace the whole of `SentinelMacConnection/Internal/RemoteEventRecorder.swift` with:

```swift
//
//  RemoteEventRecorder.swift
//  SentinelMacConnection
//
//  Created by Nikola Simunko on 13.10.2026..
//

import Foundation
import Sentinel
import SentinelRemote

/// Collects what the app does for Sentinel Companion from the event feed: requests and log messages, in one
/// list in the order they were recorded. It keeps the latest, so a Mac that connects sees what happened just
/// before, and forwards each new event while a Mac is connected.
///
/// Events are recorded from whichever thread logs them, so everything happens behind a lock.
final class RemoteEventRecorder: @unchecked Sendable {

    static let shared = RemoteEventRecorder()

    /// The most log messages kept, on top of the byte budget, the oldest going first. It matches the number
    /// the Mac keeps (`RemoteDevice.maximumLogCount`, which this target can't see), so a Mac that connects
    /// late isn't sent messages it would drop. Small messages would otherwise fill the byte budget by the
    /// tens of thousands.
    static let maximumLogMessageCount = 5000

    /// The budget for the kept events, in bytes. The oldest go first.
    private let maximumSize: Int
    private let feed: SentinelEventFeed
    private let lock = NSLock()
    private var isRecording = false
    private var events: [SentinelEvent] = []
    private var size = 0
    /// The log messages in `events`, counted as they come and go rather than by searching the list.
    private var messageCount = 0
    private var forward: ((SentinelEvent) -> Void)?

    init(maximumSize: Int = 8 * 1024 * 1024, feed: SentinelEventFeed = .shared) {
        self.maximumSize = maximumSize
        self.feed = feed
    }

    /// Keeps the event, a request replacing its earlier entry, and forwards it to a connected Mac.
    /// Does nothing while the Mac connection is switched off.
    func record(_ event: SentinelEvent) {
        lock.locked {
            guard isRecording else { return }
            if let id = event.requestID, let index = events.firstIndex(where: { $0.requestID == id }) {
                size -= events[index].approximateSize
                events.remove(at: index)
            }
            events.append(event)
            size += event.approximateSize
            if event.isLogMessage {
                messageCount += 1
            }
            // Requests sit only between the messages that came before them, so the search stops early.
            if messageCount > Self.maximumLogMessageCount, let index = events.firstIndex(where: \.isLogMessage) {
                size -= events.remove(at: index).approximateSize
                messageCount -= 1
            }
            while size > maximumSize, events.count > 1 {
                let removed = events.removeFirst()
                size -= removed.approximateSize
                if removed.isLogMessage {
                    messageCount -= 1
                }
            }
            // Forwarded under the lock, so events reach the Mac in the order they were recorded.
            forward?(event)
        }
    }

    var recordedEvents: [SentinelEvent] {
        lock.locked { events }
    }
}

// MARK: - Device session

extension RemoteEventRecorder {

    func setRecording(_ isRecording: Bool) {
        lock.locked {
            self.isRecording = isRecording
            if !isRecording {
                events = []
                size = 0
                messageCount = 0
                forward = nil
            }
        }
        // Outside the lock: the feed calls `record`, which takes it.
        if isRecording {
            feed.setListener { [weak self] event in
                self?.record(event)
            }
        } else {
            feed.setListener(nil)
        }
    }

    /// Hands every kept event to `forward`, then each new one until ``stopForwarding()``. `forward` is
    /// called under the lock, so it must not block.
    func startForwarding(to forward: @escaping (SentinelEvent) -> Void) {
        lock.locked {
            self.forward = forward
            events.forEach(forward)
        }
    }

    func stopForwarding() {
        lock.locked {
            forward = nil
        }
    }
}

// MARK: - Events

private extension SentinelEvent {

    /// The request the event is about. A request is recorded when it starts and again when it finishes, and
    /// the later entry replaces the earlier one.
    var requestID: UUID? {
        if case .networkEntry(let entry) = self {
            return entry.id
        }
        return nil
    }

    var isLogMessage: Bool {
        if case .logMessage = self {
            return true
        }
        return false
    }

    var approximateSize: Int {
        switch self {
        case .networkEntry(let entry):
            return entry.approximateSize
        case .logMessage(let message):
            return message.approximateSize
        }
    }
}
```

- [ ] **Step 6: Forward any event from the device session**

In `SentinelMacConnection/Internal/DeviceSession.swift`:

1. Replace `private let recorder: RemoteNetworkRecorder` with `private let recorder: RemoteEventRecorder`.
2. Replace `init(store: MacConnectionStore, recorder: RemoteNetworkRecorder = .shared) {` with `init(store: MacConnectionStore, recorder: RemoteEventRecorder = .shared) {`.
3. Replace:

   ```swift
               recorder.startForwarding { [weak connection] entry in
                   connection?.send(RemoteMessage.networkEntry(entry), isDroppable: true)
               }
   ```

   with:

   ```swift
               recorder.startForwarding { [weak connection] event in
                   connection?.send(RemoteMessage(event), isDroppable: true)
               }
   ```

Check: `grep -rn "RemoteNetworkRecorder\|recordedEntries" --include=*.swift SentinelMacConnection SentinelCompanionKit Tests`
Expected: no output.

- [ ] **Step 7: Run the tests**

Run: `swift test --filter RemoteNetworkTests`
Expected: all pass.

Run: `swift test`
Expected: all pass (322 tests, 6 known issues).

Run: `xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,id=50505C5C-A130-4607-A225-E7E1D7F72D2F' -only-testing:SentinelCompanionTests/DeviceSessionTests`
Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 8: Commit**

```bash
git add SentinelMacConnection/Internal/RemoteEventRecorder.swift SentinelMacConnection/Internal/RemoteNetworkRecorder.swift SentinelMacConnection/Internal/DeviceSession.swift Tests/SentinelCompanionTests/RemoteTestSupport.swift Tests/SentinelCompanionTests/CompanionDeviceTests.swift Tests/SentinelCompanionTests/RemoteConnectionTests.swift Tests/SentinelCompanionTests/RemoteNetworkTests.swift Tests/SentinelCompanionTests/DeviceSessionTests.swift
git commit -m "Record requests and log messages in one list on the device"
```

---

## Task 5: A generic live buffer

**Files:**
- Rename: `SentinelCompanionKit/Timeline/TimelineBuffer.swift` → `SentinelCompanionKit/Internal/LiveBuffer.swift`
- Rename: `Tests/SentinelCompanionTests/TimelineBufferTests.swift` → `Tests/SentinelCompanionTests/LiveBufferTests.swift`
- Modify: `SentinelCompanionKit/Internal/RemoteDevice.swift`, `Tests/SentinelCompanionTests/CompanionDeviceTests.swift`

Every file that names `TimelineBuffer`: `SentinelCompanionKit/Timeline/TimelineBuffer.swift`, `SentinelCompanionKit/Internal/RemoteDevice.swift` (1), `Tests/SentinelCompanionTests/TimelineBufferTests.swift`, `Tests/SentinelCompanionTests/CompanionDeviceTests.swift` (2, `TimelineBuffer.defaultMaximumCount`).

A generic type can't have a static stored property, so `defaultMaximumCount` can't stay on the buffer. The caps move to `RemoteDevice` (`maximumTimelineCount`, and `maximumLogCount` in Task 7), and `LiveBuffer` takes its cap in `init`.

- [ ] **Step 1: Rename the files**

```bash
git mv SentinelCompanionKit/Timeline/TimelineBuffer.swift SentinelCompanionKit/Internal/LiveBuffer.swift
git mv Tests/SentinelCompanionTests/TimelineBufferTests.swift Tests/SentinelCompanionTests/LiveBufferTests.swift
```

- [ ] **Step 2: Write the failing tests**

Replace the whole of `Tests/SentinelCompanionTests/LiveBufferTests.swift` with:

```swift
//
//  LiveBufferTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Live buffer")
struct LiveBufferTests {

    @Test("New items go at the end")
    func appends() {
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 10)
        let first = TimelineItem.request(RemoteNetworkEntry.sample())
        let second = TimelineItem.request(RemoteNetworkEntry.sample())

        buffer.add(first)
        buffer.add(second)

        #expect(buffer.items == [first, second])
    }

    @Test("A finished request replaces the one that started, in place")
    func replaces() {
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 10)
        var started = RemoteNetworkEntry.sample(isCompleted: false)
        let other = TimelineItem.request(RemoteNetworkEntry.sample())
        buffer.add(TimelineItem.request(started))
        buffer.add(other)

        started.statusCode = 201
        started.duration = 0.3
        buffer.add(TimelineItem.request(started))

        #expect(buffer.items == [TimelineItem.request(started), other])
    }

    @Test("Only the latest items are kept")
    func cap() {
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 3)
        let first = TimelineItem.request(RemoteNetworkEntry.sample())
        buffer.add(first)

        for _ in 0..<3 {
            buffer.add(TimelineItem.request(RemoteNetworkEntry.sample()))
        }

        #expect(buffer.items.count == 3)
        #expect(!buffer.items.contains(first))
    }

    @Test("While paused, new items wait and existing ones still finish; resuming adds the waiting ones")
    func paused() {
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 10)
        var started = RemoteNetworkEntry.sample(isCompleted: false)
        buffer.add(TimelineItem.request(started))
        buffer.setPaused(true)
        let waiting = TimelineItem.request(RemoteNetworkEntry.sample())

        buffer.add(waiting)
        started.duration = 0.3
        buffer.add(TimelineItem.request(started))

        #expect(buffer.items == [TimelineItem.request(started)])
        #expect(buffer.pendingItems == [waiting])

        buffer.setPaused(false)

        #expect(buffer.items == [TimelineItem.request(started), waiting])
        #expect(buffer.pendingItems.isEmpty)
    }

    @Test("Clearing forgets the shown and the waiting items")
    func clear() {
        var buffer = LiveBuffer<TimelineItem>(maximumCount: 10)
        buffer.add(TimelineItem.request(RemoteNetworkEntry.sample()))
        buffer.setPaused(true)
        buffer.add(TimelineItem.request(RemoteNetworkEntry.sample()))

        buffer.clear()

        #expect(buffer.items.isEmpty)
        #expect(buffer.pendingItems.isEmpty)
        #expect(buffer.isPaused)
    }

    @Test("Log messages are kept in order, the latest within the cap")
    func messages() {
        var buffer = LiveBuffer<RemoteLogMessage>(maximumCount: 2)
        let first = RemoteLogMessage.sample(text: "First")
        let second = RemoteLogMessage.sample(text: "Second")
        let third = RemoteLogMessage.sample(text: "Third")

        buffer.add(first)
        buffer.add(second)
        buffer.add(third)

        #expect(buffer.items == [second, third])
    }

    @Test("An item that was trimmed off comes back as a new one")
    func trimmedComesBack() {
        var buffer = LiveBuffer<RemoteLogMessage>(maximumCount: 2)
        let first = RemoteLogMessage.sample(text: "First")
        let second = RemoteLogMessage.sample(text: "Second")
        let third = RemoteLogMessage.sample(text: "Third")
        buffer.add(first)
        buffer.add(second)
        buffer.add(third)

        buffer.add(first)

        #expect(buffer.items == [third, first])
    }
}
```

- [ ] **Step 3: Run them to see them fail**

Run: `swift test --filter LiveBufferTests`
Expected: the build fails with `cannot find type 'LiveBuffer' in scope`.

- [ ] **Step 4: Make the buffer generic**

Replace the whole of `SentinelCompanionKit/Internal/LiveBuffer.swift` with:

```swift
//
//  LiveBuffer.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation

/// What a device sent for one of the session's views, oldest first: the timeline's requests or the log
/// messages.
///
/// An item that's already there is replaced in place: a request that started and has now finished, or one a
/// reconnecting device sends again. While paused, new items wait in ``pendingItems`` so the list holds still,
/// but items already shown still update. Only the latest ``maximumCount`` items are kept.
struct LiveBuffer<Item: Identifiable & Equatable>: Equatable {

    let maximumCount: Int
    private(set) var items: [Item] = []
    private(set) var pendingItems: [Item] = []
    private(set) var isPaused = false
    /// The IDs in `items` and `pendingItems`. Log messages are always new, so this spares searching both
    /// lists for each one.
    private var ids: Set<Item.ID> = []

    init(maximumCount: Int) {
        self.maximumCount = maximumCount
    }

    mutating func add(_ item: Item) {
        if ids.contains(item.id) {
            if let index = items.lastIndex(where: { $0.id == item.id }) {
                items[index] = item
            } else if let index = pendingItems.lastIndex(where: { $0.id == item.id }) {
                pendingItems[index] = item
            }
        } else if isPaused {
            ids.insert(item.id)
            pendingItems.append(item)
            for id in Self.trim(&pendingItems, to: maximumCount) {
                ids.remove(id)
            }
        } else {
            ids.insert(item.id)
            items.append(item)
            for id in Self.trim(&items, to: maximumCount) {
                ids.remove(id)
            }
        }
    }

    mutating func setPaused(_ isPaused: Bool) {
        self.isPaused = isPaused
        guard !isPaused else { return }
        items.append(contentsOf: pendingItems)
        pendingItems = []
        for id in Self.trim(&items, to: maximumCount) {
            ids.remove(id)
        }
    }

    mutating func clear() {
        items = []
        pendingItems = []
        ids = []
    }

    /// Drops the oldest of `list` beyond `count`, and returns their IDs.
    private static func trim(_ list: inout [Item], to count: Int) -> [Item.ID] {
        guard list.count > count else { return [] }
        let removed = list.prefix(list.count - count).map(\.id)
        list.removeFirst(removed.count)
        return removed
    }
}
```

- [ ] **Step 5: Use it for the timeline**

In `SentinelCompanionKit/Internal/RemoteDevice.swift`, replace:

```swift
    let id: String
```

with:

```swift
    /// The Mac keeps this many requests per device, dropping the oldest.
    static let maximumTimelineCount = 2000

    let id: String
```

and replace:

```swift
    /// What the app did, oldest first.
    @Published private(set) var timeline = TimelineBuffer()
```

with:

```swift
    /// The requests the app made, oldest first.
    @Published private(set) var timeline = LiveBuffer<TimelineItem>(maximumCount: RemoteDevice.maximumTimelineCount)
```

In `Tests/SentinelCompanionTests/CompanionDeviceTests.swift`, in `cap()`, replace both `TimelineBuffer.defaultMaximumCount` with `RemoteDevice.maximumTimelineCount`.

Check: `grep -rn "TimelineBuffer" --include=*.swift SentinelCompanionKit Tests`
Expected: no output.

- [ ] **Step 6: Run the tests**

Run: `swift test --filter LiveBufferTests`
Expected: 7 tests pass.

Run: `swift test`
Expected: all pass (324 tests, 6 known issues).

- [ ] **Step 7: Commit**

```bash
git add SentinelCompanionKit/Internal/LiveBuffer.swift SentinelCompanionKit/Timeline/TimelineBuffer.swift SentinelCompanionKit/Internal/RemoteDevice.swift Tests/SentinelCompanionTests/LiveBufferTests.swift Tests/SentinelCompanionTests/TimelineBufferTests.swift Tests/SentinelCompanionTests/CompanionDeviceTests.swift
git commit -m "Make the timeline's buffer generic, for the logs to use too"
```

---

## Task 6: The log filter

**Files:**
- Create: `SentinelCompanionKit/Logs/LogFilter.swift`
- Create: `Tests/SentinelCompanionTests/LogFilterTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/SentinelCompanionTests/LogFilterTests.swift`:

```swift
//
//  LogFilterTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Log filter")
struct LogFilterTests {

    private let signedIn = RemoteLogMessage.sample(
        level: RemoteLogMessage.Level.info,
        label: "auth",
        text: "Signed in as Ana"
    )
    private let evicted = RemoteLogMessage.sample(
        level: RemoteLogMessage.Level.debug,
        label: "cache",
        text: "Evicted 3 images"
    )
    private let failed = RemoteLogMessage.sample(
        level: RemoteLogMessage.Level.error,
        label: "auth",
        text: "Sign in failed"
    )

    @Test("An empty filter lets everything through and isn't active")
    func empty() {
        let filter = LogFilter()

        #expect(RemoteLogMessage.Level.allCases.map(message(at:)).allSatisfy(filter.matches))
        #expect(!filter.isActive)
    }

    @Test("Each threshold lets through its level and the more severe ones")
    func thresholds() {
        var filter = LogFilter()

        filter.threshold = LogFilter.Threshold.debug
        #expect(levels(through: filter) == [.debug, .info, .notice, .warning, .error, .critical])

        filter.threshold = LogFilter.Threshold.info
        #expect(levels(through: filter) == [.info, .notice, .warning, .error, .critical])

        filter.threshold = LogFilter.Threshold.warning
        #expect(levels(through: filter) == [.warning, .error, .critical])

        filter.threshold = LogFilter.Threshold.error
        #expect(levels(through: filter) == [.error, .critical])
        #expect(filter.isActive)
    }

    @Test("Search looks at the text and the label, ignoring case and surrounding spaces")
    func search() {
        var filter = LogFilter()

        filter.searchText = "SIGNED"
        #expect(filter.matches(signedIn))
        #expect(!filter.matches(evicted))

        filter.searchText = " cache "
        #expect(filter.matches(evicted))
        #expect(!filter.matches(signedIn))
        #expect(filter.isActive)
    }

    @Test("Search and the level threshold combine")
    func combined() {
        var filter = LogFilter()
        filter.searchText = "auth"
        filter.threshold = LogFilter.Threshold.error

        #expect(filter.matches(failed))
        #expect(!filter.matches(signedIn))
        #expect(!filter.matches(evicted))
    }

    private func message(at level: RemoteLogMessage.Level) -> RemoteLogMessage {
        RemoteLogMessage.sample(level: level)
    }

    private func levels(through filter: LogFilter) -> [RemoteLogMessage.Level] {
        RemoteLogMessage.Level.allCases.filter { filter.matches(message(at: $0)) }
    }
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `swift test --filter LogFilterTests`
Expected: the build fails with `cannot find 'LogFilter' in scope`.

- [ ] **Step 3: Add the filter**

`SentinelCompanionKit/Logs/LogFilter.swift`:

```swift
//
//  LogFilter.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import Sentinel

/// What the Logs view's search field and level menu let through. The two combine.
struct LogFilter: Equatable {

    /// The level menu's choices.
    enum Threshold: CaseIterable, Hashable {
        case all
        case debug
        case info
        case warning
        case error

        var title: String {
            switch self {
            case .all: return "All Levels"
            case .debug: return "Debug and Up"
            case .info: return "Info and Up"
            case .warning: return "Warning and Up"
            case .error: return "Error and Up"
            }
        }

        /// The least severe level let through, or `nil` for every level.
        var minimumLevel: RemoteLogMessage.Level? {
            switch self {
            case .all: return nil
            case .debug: return RemoteLogMessage.Level.debug
            case .info: return RemoteLogMessage.Level.info
            case .warning: return RemoteLogMessage.Level.warning
            case .error: return RemoteLogMessage.Level.error
            }
        }
    }

    var searchText = ""
    var threshold = Threshold.all

    var isActive: Bool {
        !query.isEmpty || threshold != Threshold.all
    }

    func matches(_ message: RemoteLogMessage) -> Bool {
        if let minimumLevel = threshold.minimumLevel, message.level < minimumLevel {
            return false
        }
        guard !query.isEmpty else { return true }
        // `range(of:options:)` rather than lowercasing, so a 64 KB text isn't copied on every redraw.
        return message.label.range(of: query, options: .caseInsensitive) != nil
            || message.text.range(of: query, options: .caseInsensitive) != nil
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespaces)
    }
}
```

- [ ] **Step 4: Run the tests**

Run: `swift test --filter LogFilterTests`
Expected: 4 tests pass.

Run: `swift test`
Expected: all pass (328 tests, 6 known issues).

- [ ] **Step 5: Commit**

```bash
git add SentinelCompanionKit/Logs/LogFilter.swift Tests/SentinelCompanionTests/LogFilterTests.swift
git commit -m "Filter log messages by level and text"
```

---

## Task 7: The device keeps its log messages

**Files:**
- Modify: `SentinelCompanionKit/Internal/RemoteDevice.swift`, `SentinelCompanionKit/Timeline/TimelineItem.swift`
- Modify: `Tests/SentinelCompanionTests/CompanionDeviceTests.swift`

- [ ] **Step 1: Write the failing tests**

In `Tests/SentinelCompanionTests/CompanionDeviceTests.swift`, after `droppedAndCleared()` (and before `editableWhileConnected()`), add:

```swift

    // MARK: - Logs

    @Test("Log messages are kept in the order they arrive, apart from the requests")
    func recordsMessages() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteLogMessage.sample(text: "First")
        let second = RemoteLogMessage.sample(text: "Second")

        device.handle(.logMessage(first))
        device.handle(.networkEntry(entry()))
        device.handle(.logMessage(second))

        #expect(device.logs.items == [first, second])
        #expect(device.timeline.items.count == 1)
    }

    @Test("A message a reconnecting device sends again isn't listed twice")
    func messageSentAgain() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let message = RemoteLogMessage.sample()

        device.handle(.logMessage(message))
        device.handle(.logMessage(message))

        #expect(device.logs.items == [message])
    }

    @Test("Only the latest messages are kept")
    func logCap() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteLogMessage.sample()
        device.handle(.logMessage(first))

        for _ in 0..<RemoteDevice.maximumLogCount {
            device.handle(.logMessage(RemoteLogMessage.sample()))
        }

        #expect(device.logs.items.count == RemoteDevice.maximumLogCount)
        #expect(!device.logs.items.contains(first))
    }

    @Test("Clearing the logs leaves the requests, and clearing the timeline leaves the messages")
    func clearing() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let message = RemoteLogMessage.sample()
        device.handle(.networkEntry(entry()))
        device.handle(.logMessage(RemoteLogMessage.sample()))
        device.handle(.droppedEvents(4))

        device.clearLogs()

        #expect(device.logs.items.isEmpty)
        #expect(device.timeline.items.count == 1)
        #expect(device.droppedEventCount == 0)

        device.handle(.logMessage(message))
        device.clearTimeline()

        #expect(device.timeline.items.isEmpty)
        #expect(device.logs.items == [message])
    }

    @Test("Pausing holds back new requests and new messages alike")
    func pausesBoth() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let message = RemoteLogMessage.sample()

        device.setPaused(true)
        device.handle(.networkEntry(entry()))
        device.handle(.logMessage(message))

        #expect(device.isPaused)
        #expect(device.timeline.items.isEmpty)
        #expect(device.timeline.pendingItems.count == 1)
        #expect(device.logs.items.isEmpty)
        #expect(device.logs.pendingItems == [message])

        device.setPaused(false)

        #expect(!device.isPaused)
        #expect(device.timeline.items.count == 1)
        #expect(device.logs.items == [message])
    }
```

- [ ] **Step 2: Run them to see them fail**

Run: `swift test --filter CompanionDeviceTests`
Expected: the build fails with `value of type 'RemoteDevice' has no member 'logs'` (and `clearLogs`, `isPaused`, `maximumLogCount`).

- [ ] **Step 3: Keep the messages**

Replace the whole of `SentinelCompanionKit/Internal/RemoteDevice.swift` with:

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
    private(set) lazy var mockStore = RemoteAPIMockStore { [weak self] command in
        self?.connection?.send(RemoteMessage.mockCommand(command))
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
            logs.add(message)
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
    }

    /// Empties the Logs view, and the left-out count like ``clearTimeline()``.
    func clearLogs() {
        logs.clear()
        droppedEventCount = 0
    }

    var isPaused: Bool {
        timeline.isPaused
    }

    /// Pauses both views, as the device keeps sending to both.
    func setPaused(_ isPaused: Bool) {
        timeline.setPaused(isPaused)
        logs.setPaused(isPaused)
    }
}

// MARK: - Network entries

private extension RemoteDevice {

    /// A device that reconnects sends its kept requests again; the buffer replaces them rather than listing
    /// them twice.
    func record(_ entry: RemoteNetworkEntry) {
        timeline.add(TimelineItem.request(entry))
        if let host = URLComponents(string: entry.url)?.host?.lowercased(), !hosts.contains(host) {
            hosts.insert(host)
        }
    }
}

#endif
```

In `SentinelCompanionKit/Timeline/TimelineItem.swift`, replace:

```swift
/// One row of a device's timeline. The logs plan adds a case for log messages.
```

with:

```swift
/// One row of a device's timeline. Log messages have a view of their own, so they aren't rows here.
```

- [ ] **Step 4: Run the tests**

Run: `swift test --filter CompanionDeviceTests`
Expected: all pass, including the five new ones.

Run: `swift test`
Expected: all pass (333 tests, 6 known issues).

- [ ] **Step 5: Commit**

```bash
git add SentinelCompanionKit/Internal/RemoteDevice.swift SentinelCompanionKit/Timeline/TimelineItem.swift Tests/SentinelCompanionTests/CompanionDeviceTests.swift
git commit -m "Keep a device's log messages beside its timeline"
```

---

## Task 8: The Logs table and detail pane

This task and the next swap the design's steps 4 and 5: the Logs view is built first, so `SessionView` is rewritten once, in Task 9, with both views to switch between.

**Files:**
- Create: `SentinelCompanionKit/Session/NewestRowScroller.swift`
- Modify: `SentinelCompanionKit/Session/TimelineTable.swift`
- Modify: `SentinelCompanionKit/Presentation/Presentation.swift`
- Create: `SentinelCompanionKit/Logs/LogTable.swift`, `SentinelCompanionKit/Logs/LogDetail.swift`, `SentinelCompanionKit/Logs/LogsView.swift`

- [ ] **Step 1: Share the table scroller**

`SentinelCompanionKit/Session/NewestRowScroller.swift`:

```swift
//
//  NewestRowScroller.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import AppKit
import SwiftUI

/// Scrolls the table it's the background of to its last row. `ScrollViewReader` can't: a `Table` is an
/// `NSTableView`, which `scrollTo` doesn't reach, so this finds that table view and scrolls it.
struct NewestRowScroller: NSViewRepresentable {

    /// The last row's ID. A new one is a new row to scroll to.
    let newestID: UUID?
    let isEnabled: Bool

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard isEnabled, newestID != nil else { return }
        // In the same update that adds the row, the table doesn't have it yet.
        DispatchQueue.main.async {
            guard let tableView = view.nearestTableView, tableView.numberOfRows > 0 else { return }
            tableView.scrollRowToVisible(tableView.numberOfRows - 1)
        }
    }
}

// MARK: - Finding the table

private extension NSView {

    /// The table view closest to this view: the first one under the nearest ancestor that has one.
    var nearestTableView: NSTableView? {
        var ancestor = superview
        while let view = ancestor {
            if let tableView = view.firstDescendant(of: NSTableView.self) {
                return tableView
            }
            ancestor = view.superview
        }
        return nil
    }

    func firstDescendant<View: NSView>(of type: View.Type) -> View? {
        for subview in subviews {
            if let match = subview as? View ?? subview.firstDescendant(of: type) {
                return match
            }
        }
        return nil
    }
}

#endif
```

In `SentinelCompanionKit/Session/TimelineTable.swift`, delete everything from `// MARK: - Following` down to (not including) the final `#endif`: the private `NewestRowScroller` and the private `NSView` extension. The `.background(NewestRowScroller(newestID: items.last?.id, isEnabled: followsNewest))` in `TimelineTable.body` stays and now uses the shared type.

- [ ] **Step 2: Present levels and messages**

Append to `SentinelCompanionKit/Presentation/Presentation.swift`:

```swift

// MARK: - Log messages

extension RemoteLogMessage.Level {

    var title: String {
        rawValue.uppercased()
    }

    /// Grey for the chatty levels, blue for information, orange for warnings, red for errors.
    var color: Color {
        switch self {
        case .trace, .debug: return .gray
        case .info, .notice: return .blue
        case .warning: return .orange
        case .error, .critical: return .red
        }
    }
}

extension RemoteLogMessage {

    /// The start of the text on one line, for the table. A row shows one line, so there's no need to lay out
    /// 64 KB for it.
    var summary: String {
        String(text.prefix(300)).replacingOccurrences(of: "\n", with: " ")
    }

    /// Where the message was logged: `file:line in function`.
    var sourceText: String {
        "\(file):\(line) in \(function)"
    }
}

extension Date.FormatStyle {

    /// The time to the millisecond, as messages often come several a second.
    static var logTime: Date.FormatStyle {
        Date.FormatStyle().hour().minute().second().secondFraction(.fractional(3))
    }
}
```

- [ ] **Step 3: The table**

`SentinelCompanionKit/Logs/LogTable.swift`:

```swift
//
//  LogTable.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The log messages, oldest first. It follows the newest message while `followsNewest` is on.
struct LogTable: View {

    let messages: [RemoteLogMessage]
    @Binding var selection: RemoteLogMessage.ID?
    let followsNewest: Bool

    var body: some View {
        Table(messages, selection: $selection) {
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
        .background(
            NewestRowScroller(
                newestID: messages.last?.id,
                isEnabled: followsNewest
            )
        )
    }
}

// MARK: - Level tag

/// A message's level as a small coloured capsule.
struct LogLevelTag: View {

    let level: RemoteLogMessage.Level

    var body: some View {
        Text(level.title)
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(level.color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(level.color.opacity(0.18)))
    }
}

#endif
```

- [ ] **Step 4: The detail pane**

`SentinelCompanionKit/Logs/LogDetail.swift`:

```swift
//
//  LogDetail.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import AppKit
import Sentinel
import SwiftUI

/// The selected log message: where it came from, its whole text and its metadata.
struct LogDetail: View {

    let message: RemoteLogMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            ReadOnlyTextView(text: message.text)
            if message.isTruncated {
                Text("Only the first \(RemoteLogMessage.maximumTextLength / 1024) KB of the message reached the Mac.")
                    .font(.caption1Regular)
                    .foregroundColor(.secondary)
            }
            if !message.metadata.isEmpty {
                metadata
            }
            HStack {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(message.text, forType: .string)
                }
                Spacer()
            }
        }
        .padding(12)
    }
}

// MARK: - Parts

private extension LogDetail {

    var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                LogLevelTag(level: message.level)
                Text(message.label)
                    .font(.headline)
                    .textSelection(.enabled)
                Spacer()
                Text(message.createdAt, format: Date.FormatStyle.logTime)
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            Text(message.sourceText)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)
        }
    }

    var metadata: some View {
        Form {
            ForEach(metadataKeys, id: \.self) { key in
                LabeledContent(key) {
                    Text(message.metadata[key] ?? "")
                        .textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxHeight: 180)
    }

    var metadataKeys: [String] {
        message.metadata.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}

#endif
```

- [ ] **Step 5: The Logs view**

`SentinelCompanionKit/Logs/LogsView.swift`:

```swift
//
//  LogsView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The device's log messages beside the selected one's detail pane. The session view owns the filter, the
/// selection and the divider, so they're where they were after a trip to the Network view.
struct LogsView: View {

    @ObservedObject var device: RemoteDevice
    let filter: LogFilter
    @Binding var selectedID: RemoteLogMessage.ID?
    @Binding var fraction: CGFloat

    var body: some View {
        let visibleMessages = device.logs.items.filter(filter.matches)
        ResizableSplit(
            fraction: $fraction,
            minLeadingWidth: 320,
            minTrailingWidth: 280
        ) {
            LogTable(
                messages: visibleMessages,
                selection: $selectedID,
                // A selection the filters hide isn't being read, so it doesn't hold the table still.
                followsNewest: !device.logs.isPaused && !visibleMessages.contains { $0.id == selectedID }
            )
            .overlay {
                if filter.isActive, visibleMessages.isEmpty, !device.logs.items.isEmpty {
                    Text("No messages match the filters.")
                        .foregroundColor(.secondary)
                }
            }
            .padding(.bottom, 12)
        } trailing: {
            detail
        }
        .onChange(of: selectedMessage == nil) { isGone in
            // The selected message was trimmed off or cleared.
            if isGone, selectedID != nil {
                selectedID = nil
            }
        }
    }
}

// MARK: - Parts

private extension LogsView {

    @ViewBuilder
    var detail: some View {
        if let message = selectedMessage {
            LogDetail(message: message)
        } else {
            Text(device.logs.items.isEmpty ? "Messages the app logs show up here." : "Select a message.")
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    var selectedMessage: RemoteLogMessage? {
        guard let selectedID else { return nil }
        return device.logs.items.first { $0.id == selectedID }
    }
}

#endif
```

- [ ] **Step 6: Build**

Run: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`. (`LogsView` isn't shown yet; Task 9 does that.)

Run: `swift test`
Expected: all pass, as after Task 7.

- [ ] **Step 7: Commit**

```bash
git add SentinelCompanionKit/Session/NewestRowScroller.swift SentinelCompanionKit/Session/TimelineTable.swift SentinelCompanionKit/Presentation/Presentation.swift SentinelCompanionKit/Logs/LogTable.swift SentinelCompanionKit/Logs/LogDetail.swift SentinelCompanionKit/Logs/LogsView.swift
git commit -m "Show log messages in a table with a detail pane"
```

---

## Task 9: Switch between the Network and Logs views

**Files:**
- Create: `SentinelCompanionKit/Session/NetworkView.swift`
- Modify: `SentinelCompanionKit/Session/SessionView.swift`

- [ ] **Step 1: Move the Network view out of the session view**

`SentinelCompanionKit/Session/NetworkView.swift`:

```swift
//
//  NetworkView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The device's timeline beside the selected request's inspector, and the mock panel while a mock is being
/// edited. The session view owns the filter, the selection, the divider and the editor, so they're where they
/// were after a trip to the Logs view.
struct NetworkView: View {

    @ObservedObject var device: RemoteDevice
    @ObservedObject var mockStore: RemoteAPIMockStore
    let filter: TimelineFilter
    @Binding var selectedID: TimelineItem.ID?
    @Binding var fraction: CGFloat
    @Binding var editor: APIMockEditorRoute?

    var body: some View {
        let visibleItems = device.timeline.items.filter(filter.matches)
        HStack(spacing: 0) {
            ResizableSplit(
                fraction: $fraction,
                minLeadingWidth: 320,
                minTrailingWidth: 280
            ) {
                TimelineTable(
                    items: visibleItems,
                    selection: $selectedID,
                    // A selection the filters hide isn't being read, so it doesn't hold the timeline still.
                    followsNewest: !device.timeline.isPaused && !visibleItems.contains { $0.id == selectedID }
                )
                .overlay {
                    if filter.isActive, visibleItems.isEmpty, !device.timeline.items.isEmpty {
                        Text("No requests match the filters.")
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.bottom, 12)
            } trailing: {
                inspector
            }
            if let editor {
                Divider()
                MockSidePanel(route: editor, store: mockStore) {
                    self.editor = nil
                }
                .transition(.move(edge: .trailing))
            }
        }
        .animation(.default, value: editor?.id)
        .onChange(of: selectedItem == nil) { isGone in
            // The selected request was trimmed off or cleared.
            if isGone, selectedID != nil {
                selectedID = nil
            }
        }
    }
}

// MARK: - Parts

private extension NetworkView {

    @ViewBuilder
    var inspector: some View {
        if let item = selectedItem {
            switch item {
            case .request(let entry):
                RequestInspector(
                    entry: entry,
                    canMock: mockStore.isEditable,
                    mockResponse: {
                        editor = APIMockEditorRoute(
                            mode: APIMockEditorRoute.Mode.create,
                            draft: APIMockDraft(response: entry)
                        )
                    }
                )
            }
        } else {
            Text(device.timeline.items.isEmpty ? "Requests the app makes show up here." : "Select a request.")
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    var selectedItem: TimelineItem? {
        guard let selectedID else { return nil }
        return device.timeline.items.first { $0.id == selectedID }
    }
}

#endif
```

- [ ] **Step 2: Make the session view a switcher**

Replace the whole of `SentinelCompanionKit/Session/SessionView.swift` with:

```swift
//
//  SessionView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SentinelRemote
import SwiftUI

/// One device's session: the Network or the Logs view, and the toolbar that switches and filters them.
///
/// Each view's search, filters, selection and divider live here, so switching views doesn't reset them.
struct SessionView: View {

    enum Tab: Hashable {
        case network
        case logs
    }

    @ObservedObject var device: RemoteDevice
    @ObservedObject var mockStore: RemoteAPIMockStore
    let waitingDeviceCount: Int
    let switchDevice: () -> Void

    @State private var tab = Tab.network
    @State private var networkFilter = TimelineFilter()
    @State private var selectedRequestID: TimelineItem.ID?
    @State private var networkFraction: CGFloat = 0.5
    @State private var logFilter = LogFilter()
    @State private var selectedMessageID: RemoteLogMessage.ID?
    @State private var logsFraction: CGFloat = 0.5
    @State private var editor: APIMockEditorRoute?
    @State private var isShowingMocks = false

    var body: some View {
        VStack(spacing: 0) {
            banners
            switch tab {
            case .network:
                NetworkView(
                    device: device,
                    mockStore: mockStore,
                    filter: networkFilter,
                    selectedID: $selectedRequestID,
                    fraction: $networkFraction,
                    editor: $editor
                )
            case .logs:
                LogsView(
                    device: device,
                    filter: logFilter,
                    selectedID: $selectedMessageID,
                    fraction: $logsFraction
                )
            }
        }
        .background(tabShortcuts)
        .navigationTitle(device.info.appName)
        .searchable(
            text: searchText,
            placement: .toolbar,
            prompt: searchPrompt
        )
        .toolbar {
            ToolbarItem(placement: .navigation) {
                DeviceMenu(
                    device: device,
                    waitingDeviceCount: waitingDeviceCount,
                    switchDevice: switchDevice
                )
            }
            ToolbarItem(placement: .principal) {
                tabPicker
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Toggle(isOn: pausedBinding) {
                    if device.isPaused {
                        Label("Resume", systemImage: "play.fill")
                    } else {
                        Label("Pause", systemImage: "pause.fill")
                    }
                }
                .help("Stop both views from moving while you read them.")
                switch tab {
                case .network:
                    Toggle("Errors", isOn: $networkFilter.showsErrorsOnly)
                        .toggleStyle(.button)
                    Toggle("Mocked", isOn: $networkFilter.showsMockedOnly)
                        .toggleStyle(.button)
                    hostPicker
                case .logs:
                    levelPicker
                }
                Button {
                    clearShownView()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .disabled(isShownViewEmpty)
                Button {
                    isShowingMocks.toggle()
                } label: {
                    Label(mocksTitle, systemImage: "theatermasks")
                        .labelStyle(.titleAndIcon)
                }
                .popover(isPresented: $isShowingMocks, arrowEdge: .bottom) {
                    MocksPopover(store: mockStore) { route in
                        isShowingMocks = false
                        // The mock panel is part of the Network view.
                        tab = .network
                        editor = route
                    }
                }
            }
        }
    }
}

// MARK: - Parts

private extension SessionView {

    @ViewBuilder
    var banners: some View {
        switch device.state {
        case .disconnected(let message, let canReconnect):
            banner(canReconnect ? "\(message) Waiting for it to come back." : message)
        case .pairing(let code):
            banner("Waiting for \(device.info.deviceName) to confirm the code \(code.formattedPairingCode).")
        case .connected:
            EmptyView()
        }
        if device.droppedEventCount > 0 {
            banner("\(device.droppedEventCount) requests and messages were left out because the connection fell behind.")
        }
        if device.isPaused, pendingCount > 0 {
            HStack {
                Text("↓ \(pendingCount) new")
                Spacer()
                Button("Resume") {
                    device.setPaused(false)
                }
            }
            .font(.caption1Regular)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.12))
        }
    }

    var tabPicker: some View {
        Picker("View", selection: $tab) {
            Text("Network").tag(Tab.network)
            Text("Logs").tag(Tab.logs)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .help("Network (⌘1) or Logs (⌘2)")
    }

    /// ⌘1 and ⌘2. A segmented picker can't take keyboard shortcuts, so these buttons, which can't be seen or
    /// clicked, do.
    var tabShortcuts: some View {
        ZStack {
            Button("Network") {
                tab = .network
            }
            .keyboardShortcut("1", modifiers: .command)
            Button("Logs") {
                tab = .logs
            }
            .keyboardShortcut("2", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    var mocksTitle: String {
        let count = mockStore.activeMocks.count
        return count > 0 ? "Mocks (\(count))" : "Mocks"
    }

    var hostPicker: some View {
        Picker("Host", selection: $networkFilter.host) {
            Text("All Hosts").tag(String?.none)
            ForEach(device.hosts.sorted(), id: \.self) { host in
                Text(host).tag(String?.some(host))
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: 200)
    }

    var levelPicker: some View {
        Picker("Level", selection: $logFilter.threshold) {
            ForEach(LogFilter.Threshold.allCases, id: \.self) { threshold in
                Text(threshold.title).tag(threshold)
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: 160)
    }

    func banner(_ message: String) -> some View {
        Text(message)
            .font(.caption1Regular)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.orange.opacity(0.15))
    }
}

// MARK: - Shown view

private extension SessionView {

    var searchText: Binding<String> {
        switch tab {
        case .network:
            return $networkFilter.searchText
        case .logs:
            return $logFilter.searchText
        }
    }

    var searchPrompt: String {
        switch tab {
        case .network:
            return "URL, method or status"
        case .logs:
            return "Message or label"
        }
    }

    /// What the shown view has waiting while paused.
    var pendingCount: Int {
        switch tab {
        case .network:
            return device.timeline.pendingItems.count
        case .logs:
            return device.logs.pendingItems.count
        }
    }

    var isShownViewEmpty: Bool {
        switch tab {
        case .network:
            return device.timeline.items.isEmpty && device.timeline.pendingItems.isEmpty
        case .logs:
            return device.logs.items.isEmpty && device.logs.pendingItems.isEmpty
        }
    }

    func clearShownView() {
        switch tab {
        case .network:
            selectedRequestID = nil
            networkFilter.host = nil
            device.clearTimeline()
        case .logs:
            selectedMessageID = nil
            device.clearLogs()
        }
    }

    var pausedBinding: Binding<Bool> {
        Binding(
            get: { device.isPaused },
            set: { device.setPaused($0) }
        )
    }
}

#endif
```

- [ ] **Step 3: Build**

Run: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

Run: `swift test`
Expected: all pass, as after Task 7.

- [ ] **Step 4: Commit**

```bash
git add SentinelCompanionKit/Session/NetworkView.swift SentinelCompanionKit/Session/SessionView.swift
git commit -m "Switch between the Network and Logs views from the Companion's toolbar"
```

---

## Task 10: Log from the example app

The example app stores two messages at launch, before the Mac connection can be on, so the Companion never sees them on a first run. A button stores more on demand. It goes in the menu, not next to "Open Sentinel": the menu is where the example's other demo actions live (sample crashes, fetching the repository for the API mocks), and the main screen's buttons depend on `-uiTesting`.

**Files:**
- Modify: `Example/iOSExample/SwiftUI/MenuView.swift`

- [ ] **Step 1: Add the section**

In `Example/iOSExample/SwiftUI/MenuView.swift`:

1. Replace `import SwiftUI` with:

   ```swift
   import Pulse
   import SwiftUI
   ```

2. Replace the type's doc comment:

   ```swift
   /// Demonstrates `ClearAppDataTool`: save the current state, clear the app data from Sentinel, then
   /// relaunch — both values should read as empty again. Also seeds sample crashes for `CrashDetectionTool`.
   ///
   /// Also demonstrates `APIMockingTool`: switch on a repository mock in Sentinel, then fetch the repository.
   ```

   with:

   ```swift
   /// Demonstrates `ClearAppDataTool`: save the current state, clear the app data from Sentinel, then
   /// relaunch — both values should read as empty again. Also seeds sample crashes for `CrashDetectionTool`.
   ///
   /// Also demonstrates `APIMockingTool`: switch on a repository mock in Sentinel, then fetch the repository.
   /// And it stores Pulse messages, for `PulseTool` and Sentinel Companion's Logs view.
   ```

3. After the `API mocking` section (after its closing `}` and before the `List`'s closing `}`), add:

   ```swift

               Section(
                   header: Text("Pulse logs"),
                   footer: Text("Stores messages in Pulse. With Sentinel Companion connected, they show up in its Logs view.")
               ) {
                   Button("Log a message at each level") {
                       logMessageAtEachLevel()
                   }
                   Button("Log a message over 64 KB") {
                       logLongMessage()
                   }
               }
   ```

4. At the end of the `private extension MenuView`, after `fetchRepository()`, add:

   ```swift

       /// From warning up, the messages carry metadata, so the Companion's detail pane has some to show.
       func logMessageAtEachLevel() {
           for level in LoggerStore.Level.allCases {
               LoggerStore.shared.storeMessage(
                   label: "example",
                   level: level,
                   message: "A \(level.name) message from the example app's menu",
                   metadata: level >= .warning ? ["screen": .string("Menu"), "level": .string(level.name)] : nil
               )
           }
       }

       /// Sentinel Companion cuts messages off at 64 KB; this one is about 86 KB.
       func logLongMessage() {
           LoggerStore.shared.storeMessage(
               label: "example",
               level: .debug,
               message: String(repeating: "Sentinel Companion cuts off long messages. ", count: 2_000)
           )
       }
   ```

- [ ] **Step 2: Build**

Run: `xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-iOS -destination 'generic/platform=iOS Simulator' build`
Expected: `** BUILD SUCCEEDED **`.

Run: `xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-MacOS -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **` (unchanged, but it builds the package's macOS side).

- [ ] **Step 3: Commit**

```bash
git add Example/iOSExample/SwiftUI/MenuView.swift
git commit -m "Log Pulse messages from the example app's menu"
```

---

## Task 11: Check it by hand

No code changes unless something's wrong. Fix what you find in a commit of its own, then come back here.

- [ ] **Step 1: Run the Companion**

```bash
xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' -derivedDataPath /tmp/companion-dd build
open /tmp/companion-dd/Build/Products/Debug/SentinelCompanion.app
```

Expected: the connect view, saying it waits for devices.

- [ ] **Step 2: Run the example app and connect**

Build and run the `Example-iOS` scheme on the iPhone 17 Pro simulator (`50505C5C-A130-4607-A225-E7E1D7F72D2F`). In the app: open Sentinel, go to Tools › Connect to Mac, switch it on and pick *This Mac*. Pair if asked. If the connection was already on from an earlier run, the two messages the app logs at launch are in Logs already.

Check, in order:

1. The toolbar shows **Network | Logs**, with Network chosen; the Network view behaves as before (requests, inspector, Errors, Mocked, host picker, search).
2. ⌘2 shows Logs, ⌘1 Network. Logs says "Messages the app logs show up here." while there are none.
3. In the app's menu, **Log a message at each level**: seven rows appear at the bottom, TRACE to CRITICAL, with the time to the millisecond and the label `example`. The tags are grey (trace, debug), blue (info, notice), orange (warning) and red (error, critical). The table follows them.
4. Select a row: the table stops following new messages. The detail pane shows the tag, `example`, the time with milliseconds and `MenuView.swift:<line> in logMessageAtEachLevel()`; the text, in which ⌘F finds; for warning and up, the metadata `level` then `screen`; for the others, no metadata list. **Copy** puts the text on the clipboard.
5. **Log a message over 64 KB**: the row shows one line cut off at the end; the detail says only the first 64 KB reached the Mac.
6. The level menu: each threshold hides the levels below it; the search field (prompt "Message or label") narrows by text and by label; with everything hidden, "No messages match the filters."
7. Set a search and a level in Logs, select a message, drag the divider; switch to Network, set another search, select a request; switch back and forth: each view keeps its own search, filters, selection and divider.
8. **Pause**, then log messages and make a request: Logs shows "↓ 8 new" (seven plus any launch-time ones the app logs); Network shows its own count, or no bar when nothing waits. **Resume** adds them to both.
9. **Clear** in Logs empties only the logs; Network keeps its requests. **Clear** in Network empties only the requests.
10. From Logs, **Mocks** › edit a mock: the view switches to Network with the mock panel open.
11. The Pulse console in Sentinel on the device lists the same messages, and no request shows up as a message in Logs.
12. Switch the connection off on the device and on again: the Logs view carries on without listing a message twice.

If ⌘1 and ⌘2 don't switch views (an invisible button's shortcut not firing on this macOS), replace `.opacity(0)` in `SessionView.tabShortcuts` with `.frame(width: 0, height: 0).clipped()` and try again; if they still don't, add a `CommandMenu("View")` in `SentinelCompanion/Sources/SentinelCompanionApp.swift` that sets the tab through a `FocusedValue`, and record it in the design's "Switching views" section.

- [ ] **Step 3: Run every suite once more**

```bash
swift test
xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,id=50505C5C-A130-4607-A225-E7E1D7F72D2F'
xcodebuild test -project Example/Sentinel.xcodeproj -scheme Example-iOS -destination 'platform=iOS Simulator,id=50505C5C-A130-4607-A225-E7E1D7F72D2F'
```

Expected: all succeed; `swift test` reports 333 tests with 6 known issues (309 before, plus 6 in Task 1, 3 in Task 3, 4 in Task 4, 2 in Task 5, 4 in Task 6 and 5 in Task 7). If the count differs, check that no suite was dropped by a rename.

---

## Task 12: Docs

**Files:** `README.md`, `Sentinel/Documentation.docc/Articles/Setup.md`, `CHANGELOG.md`, `CLAUDE.md`

- [ ] **Step 1: README**

In `#### MacConnectionTool` (around line 470):

1. Replace

   > *MacConnectionTool* connects the app to *Sentinel Companion*, a Mac app that shows the app's network requests live and controls its API mocks.

   with

   > *MacConnectionTool* connects the app to *Sentinel Companion*, a Mac app that shows the app's network requests and log messages live and controls its API mocks.

2. After the paragraph that starts "Sentinel Companion opens the first device that connects.", add:

   > *Network* and *Logs* in the toolbar, also on ⌘1 and ⌘2, switch between the timeline and the app's log messages. *Logs* lists the messages the app stores in Pulse, for example with `LoggerStore.shared.storeMessage(label:level:message:)`, as they're stored, with the time, level and label of each. The selected message shows its whole text, its metadata and the file, line and function it was logged from. The toolbar filters the messages by level and searches their text and label. *Pause* holds both views still, and *Clear* empties the one shown. Messages written with `print`, `NSLog` or Apple's `Logger` don't show up. Messages over 64 KB are cut off.

- [ ] **Step 2: DocC**

In `Sentinel/Documentation.docc/Articles/Setup.md` › MacConnectionTool (line 253), replace

> which shows the requests the app logs through Pulse live as a timeline and controls its API mocks.

with

> which shows the requests and messages the app logs through Pulse live, the requests as a timeline and the messages in a Logs view, and controls its API mocks.

- [ ] **Step 3: CHANGELOG**

Under `## [Unreleased]` › `### Added`, after the `MacConnectionTool` entry, add:

```markdown
- Sentinel Companion shows the messages the app stores in Pulse live in a Logs view next to the requests, with a level filter, search, and each message's metadata and where it was logged.
```

- [ ] **Step 4: CLAUDE.md**

In **Sentinel Companion**:

1. Replace

   > `SentinelCompanion/` is a Mac app that shows a device's requests live and controls its API mocks.

   with

   > `SentinelCompanion/` is a Mac app that shows a device's requests and log messages live and controls its API mocks.

2. Replace

   > Producers such as `SentinelPulse` don't know about the connection: they send to `SentinelEventFeed`, a `package` type in `Sentinel` that does nothing until the connection listens.

   with

   > Producers don't know about the connection: they send to `SentinelEventFeed`, a `package` type in `Sentinel` that does nothing until the connection listens. `PulseForwarder` in `SentinelPulse` sends both the requests and the messages Pulse stores, and on the device `RemoteEventRecorder` keeps them in one list for a Mac that connects later. A change to what the two sides send raises `RemoteHandshake.protocolVersion`.

- [ ] **Step 5: Commit**

```bash
git add README.md Sentinel/Documentation.docc/Articles/Setup.md CHANGELOG.md CLAUDE.md
git commit -m "Document the Companion's Logs view"
```

---

## Notes

### Deviations from the design

- **Caps live on `RemoteDevice`, not on `LiveBuffer`.** Swift doesn't allow static stored properties in a generic type, so `TimelineBuffer.defaultMaximumCount` can't become `LiveBuffer.defaultMaximumCount`. `LiveBuffer.init(maximumCount:)` takes the cap, and `RemoteDevice.maximumTimelineCount` (2,000) and `RemoteDevice.maximumLogCount` (5,000) hold the numbers.
- **`LiveBuffer` moves to `SentinelCompanionKit/Internal/`**, since it no longer belongs to the timeline alone.
- **`LiveBuffer` keeps a set of IDs.** The design says the buffer replaces an item in place; for log messages, which are always new, that meant scanning both lists on every message. The set makes the common case one lookup.
- **The test helper `RemoteEventRecorder` becomes `ConnectionEventLog`.** `Tests/SentinelCompanionTests/RemoteTestSupport.swift` already had a class with the name the design gives the device's recorder, and a type in the test module shadows the imported one.
- **`RemoteDevice.droppedEventCount`** replaces `droppedNetworkEntryCount` (the design names only the message case). **Either Clear resets it**: the design says Clear empties the shown view but not what happens to the left-out count, which covers both views.
- **`RemoteDevice.isPaused`** is added, so the toolbar doesn't read one buffer's flag for both.
- **Picking a mock to edit from the Logs view switches to Network**, as the mock panel is part of `NetworkView`. The design doesn't say.
- **`SentinelEvent.init?(event: LoggerStore.Event)`** in `SentinelPulse` does the conversion, and `RemoteMessage.init(_: SentinelEvent)` in `SentinelRemote` wraps an event for the connection. The design names neither.
- **Order:** Tasks 8 and 9 swap the design's steps 4 and 5, so `SessionView` is rewritten once, with both views ready.
- **The example app's buttons go in the menu**, not next to "Open Sentinel", and there are two: one message per level, and one over 64 KB to check the cut-off.
- **Cutting off at a character boundary** means a grapheme cluster (`Character`), not a Unicode scalar.
- **The device keeps at most 5,000 log messages** (`RemoteEventRecorder.maximumLogMessageCount`) on top of its 8 MB byte budget, the oldest message going first; requests keep only the byte budget. The number matches `RemoteDevice.maximumLogCount` on the Mac, which `SentinelMacConnection` can't import, so the two are kept in step by hand. Without it, small messages could fill the budget by the tens of thousands, and a Mac connecting late would be sent all of them at once under the recorder's lock, pushing past the connection's 4 MB backlog and showing the "left out" banner although nothing went wrong live; and the Mac would keep only the last 5,000 anyway. A running count keeps the check constant; dropping the oldest message searches only past the requests in front of it.

### Pulse 4

`LoggerStore.Event.MessageCreated` has the same fields and types in every tag from `4.0.0-beta.1` through `4.2.7` and `5.2.3` (checked with `git -C .build/checkouts/Pulse show <tag>:Sources/Pulse/LoggerStore/LoggerStore+Event.swift`): `createdAt: Date`, `label: String`, `level: LoggerStore.Level`, `message: String`, `metadata: [String: String]?`, `file: String`, `function: String`, `line: UInt`, plus the deprecated `session`. `LoggerStore.Level` has the same seven cases (`trace` = 1 to `critical` = 7) and `name` in `4.0.0`, and `storeMessage(createdAt:label:level:message:metadata:file:function:line:)` has the same signature. Both versions send the event synchronously on the logging thread (`handle(_:)` calls `events.send` after queuing the save), and `Event` is `@frozen` with the same four cases, so the exhaustive switch in `SentinelEvent.init?(event:)` compiles against both. Nothing in `SentinelPulse` needs a version check. The tests run against the resolved 5.2.3 only.

### Risks

- **High log rates.** Every message is a `@Published` change on `RemoteDevice`, which redraws `SessionView`, as requests already do. An app logging hundreds of messages a second could make the window sluggish; batching (left out of this design) would be the fix.
- **Replay on connect** is bounded by the 5,000-message cap (see above), but up to 8 MB of requests and messages can still be sent at once; large request bodies can still go past the 4 MB backlog and show the "left out" banner, as they could before this change. `events.removeFirst()` and `remove(at:)` are linear in the list, which the cap keeps to a few thousand entries.
- **⌘1/⌘2 through invisible buttons** is a SwiftUI trick that may not fire; Task 11 checks it and gives the fallback.
- **Protocol version 2** means a Companion built from this branch refuses devices built from an earlier commit of it and vice versa, with the "update" message. Nothing has been released with version 1, so no user is affected.
- **A Logs view cleared on the Mac fills up again when the device reconnects**, as the device resends what it kept; requests already behave this way.
