# Sentinel Companion: package split and new UI (implementation plan)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move the Companion out of the `Sentinel` target into opt-in products, and replace the Companion's window with a connect view and a session view built around a timeline.

**Architecture:** A `package` event feed in `Sentinel` decouples producers (Pulse) from the Mac connection. The connection code splits into `SentinelRemote` (shared protocol, internal target), `SentinelMacConnection` (device side, product) and `SentinelCompanionKit` (Mac side, product). The new UI lives in `SentinelCompanionKit`; its logic (`TimelineBuffer`, `TimelineFilter`, `CurlCommand`, `JSONNode`, the mock draft from a response) is plain Swift with Swift Testing tests.

**Tech stack:** Swift 5.9 tools, SwiftPM, SwiftUI for macOS 13, Network.framework, Swift Testing.

**Design:** `Docs/plans/2026-12-15-companion-ui-design.md`. Read it first.

---

## Rules for whoever runs this

- **Indentation:** 4 spaces in Swift, as the rest of the repository (`CLAUDE.md` › Conventions).
- **No type-inferred `.init(...)`**: always write the type name. More than two arguments: one per line, closing parenthesis on its own line.
- **New Swift files** start with the Xcode header the other files use:
  ```swift
  //
  //  FileName.swift
  //  TargetName
  //
  //  Created by Nikola Simunko on 15.12.2026..
  //
  ```
- **Commits:** imperative sentence, like the history (`Show an app's requests live in Sentinel for Mac`). No `Co-Authored-By` or other AI attribution. Never push.
- **Test commands** (from the repository root):
  - macOS unit tests: `swift test`
  - one suite: `swift test --filter <SuiteTypeName>`
  - iOS unit tests: `xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`
  - builds: the four commands in `CLAUDE.md` › Commands (Example-iOS, Example-MacOS, SentinelCompanion, Sentinel for iOS). After the split, build the iOS package with `-scheme Sentinel-Package` so every product is compiled.

## File map

**Created**

| Path | Responsibility |
|---|---|
| `Sentinel/Classes/Core/Internal/SentinelEventFeed.swift` | `SentinelEvent`, `SentinelEventFeed`: where producers send what the app did |
| `SentinelRemote/*.swift` | Protocol both sides speak (moved files) |
| `SentinelMacConnection/**/*.swift` | Device side (moved files) |
| `SentinelCompanionKit/Internal/*.swift` | Mac-side connection (moved files) and `RemoteKeychainKeyStore` (split out) |
| `SentinelCompanionKit/Timeline/TimelineItem.swift` | One row of the timeline |
| `SentinelCompanionKit/Timeline/TimelineBuffer.swift` | The rows, replacement in place, the cap, the pause queue |
| `SentinelCompanionKit/Timeline/TimelineFilter.swift` | Search and quick filters |
| `SentinelCompanionKit/Inspector/CurlCommand.swift` | A request as a `curl` command |
| `SentinelCompanionKit/Inspector/JSONNode.swift` | A JSON body as a tree |
| `SentinelCompanionKit/Inspector/APIMockDraft+Response.swift` | A mock draft from a request's response |
| `SentinelCompanionKit/Presentation/Presentation.swift` | Status text and colours, body text, `ReadOnlyTextView` |
| `SentinelCompanionKit/SentinelCompanionView.swift` | Public root view; switches between connect and session (rewritten) |
| `SentinelCompanionKit/Connect/ConnectView.swift`, `ConnectDeviceRow.swift` | The connect view |
| `SentinelCompanionKit/Session/SessionView.swift`, `DeviceMenu.swift`, `TimelineTable.swift` | The session view |
| `SentinelCompanionKit/Inspector/RequestInspector.swift`, `JSONTreeView.swift` | The inspector |
| `SentinelCompanionKit/Mocks/MocksPopover.swift`, `MockSidePanel.swift` | Mock checklist and editor panel |
| `Tests/SentinelTests/Core/SentinelEventFeedTests.swift` | Feed tests |
| `Tests/SentinelCompanionTests/*.swift` | Moved MacConnection tests, plus `TimelineBufferTests`, `TimelineFilterTests`, `CurlCommandTests`, `JSONNodeTests`, `MockDraftFromResponseTests`, `CompanionTestSupport` |

**Deleted at the end:** `SentinelCompanionKit/RemoteDeviceView.swift`, `SentinelCompanionKit/RemoteNetworkView.swift`, the empty `Sentinel/Classes/MacConnection/` and `Tests/SentinelTests/MacConnection/`.

**Modified:** `Package.swift`, `SentinelPulse/PulseNetworkForwarder.swift`, `Tests/SentinelPulseTests/PulseNetworkForwarderTests.swift`, several files in `Sentinel/Classes/Core/Internal` and `Sentinel/Classes/APIMocking` (access becomes `package`), `SentinelCompanion/Sources/SentinelCompanionApp.swift`, both `project.pbxproj` files, `Example/iOSExample/AppDelegate.swift`, `README.md`, `Sentinel/Documentation.docc`, `CHANGELOG.md`, `CLAUDE.md`.

---

## Task 1: The event feed

**Files:**
- Create: `Sentinel/Classes/Core/Internal/SentinelEventFeed.swift`
- Move: `Sentinel/Classes/MacConnection/Internal/RemoteNetworkEntry.swift` → `Sentinel/Classes/Core/Internal/RemoteNetworkEntry.swift`
- Test: `Tests/SentinelTests/Core/SentinelEventFeedTests.swift`

- [ ] **Step 1: Move the entry into core**

```bash
git mv Sentinel/Classes/MacConnection/Internal/RemoteNetworkEntry.swift Sentinel/Classes/Core/Internal/RemoteNetworkEntry.swift
```

In that file, make `approximateSize` visible to other targets (the recorder moves out in Task 3):

```swift
    /// Roughly the bytes the entry takes, to keep the buffered entries within a budget.
    package var approximateSize: Int {
```

- [ ] **Step 2: Write the failing test**

`Tests/SentinelTests/Core/SentinelEventFeedTests.swift`:

```swift
//
//  SentinelEventFeedTests.swift
//  SentinelTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel

@Suite("Event feed")
struct SentinelEventFeedTests {

    @Test("Nothing listens until a listener is set")
    func notListening() {
        let feed = SentinelEventFeed()

        #expect(!feed.isListening)
    }

    @Test("The listener gets what's sent while it's set, and nothing after it's removed")
    func listener() {
        let feed = SentinelEventFeed()
        var received: [SentinelEvent] = []
        feed.setListener { received.append($0) }
        let first = SentinelEvent.networkEntry(entry())

        feed.send(first)
        feed.setListener(nil)
        feed.send(SentinelEvent.networkEntry(entry()))

        #expect(received == [first])
        #expect(!feed.isListening)
    }

    private func entry() -> RemoteNetworkEntry {
        RemoteNetworkEntry(
            id: UUID(),
            createdAt: Date(),
            method: "GET",
            url: "https://example.com",
            requestHeaders: [:],
            isMocked: false
        )
    }
}
```

- [ ] **Step 3: Run it to see it fail**

Run: `swift test --filter SentinelEventFeedTests`
Expected: build error, `cannot find 'SentinelEventFeed' in scope`.

- [ ] **Step 4: Write the feed**

`Sentinel/Classes/Core/Internal/SentinelEventFeed.swift`:

```swift
//
//  SentinelEventFeed.swift
//  Sentinel
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation

/// Something the app did that Sentinel Companion shows.
package enum SentinelEvent: Equatable, Sendable {
    case networkEntry(RemoteNetworkEntry)
}

/// Where the parts of Sentinel that see what the app does send it, for the Mac connection to pick up.
///
/// It keeps nothing and starts with no listener, so an app without the Mac connection pays one check per
/// event: producers check ``isListening`` before they build an event. Events come from any thread.
package final class SentinelEventFeed: @unchecked Sendable {

    package static let shared = SentinelEventFeed()

    private let lock = NSLock()
    private var listener: ((SentinelEvent) -> Void)?

    package init() {}

    package var isListening: Bool {
        lock.locked { listener != nil }
    }

    /// Replaces the listener; `nil` stops listening.
    package func setListener(_ listener: ((SentinelEvent) -> Void)?) {
        lock.locked { self.listener = listener }
    }

    /// Hands the event to the listener on the calling thread, outside the lock, so the listener can take
    /// locks of its own.
    package func send(_ event: SentinelEvent) {
        let listener = lock.locked { self.listener }
        listener?(event)
    }
}
```

- [ ] **Step 5: Run the tests**

Run: `swift test --filter SentinelEventFeedTests`
Expected: 2 tests pass.

Run: `swift test`
Expected: everything passes (the move changed no behaviour).

- [ ] **Step 6: Commit**

```bash
git add Sentinel/Classes/Core/Internal Tests/SentinelTests/Core/SentinelEventFeedTests.swift Sentinel/Classes/MacConnection
git commit -m "Add an event feed for what Sentinel Companion shows"
```

---

## Task 2: Pulse sends to the feed, the recorder listens to it

**Files:**
- Modify: `Sentinel/Classes/MacConnection/Internal/RemoteNetworkRecorder.swift`
- Modify: `SentinelPulse/PulseNetworkForwarder.swift`
- Modify: `Tests/SentinelTests/MacConnection/RemoteNetworkTests.swift`
- Modify: `Tests/SentinelPulseTests/PulseNetworkForwarderTests.swift`

- [ ] **Step 1: Write the failing recorder test**

Add to `RemoteNetworkTests` in `Tests/SentinelTests/MacConnection/RemoteNetworkTests.swift`, under a new `// MARK: - Recorder` (the suite already has a private `entry()` helper):

```swift
    // MARK: - Recorder

    @Test("While recording, the recorder keeps what the event feed sends, and stops listening when switched off")
    func recordsFromFeed() {
        let feed = SentinelEventFeed()
        let recorder = RemoteNetworkRecorder(feed: feed)
        let first = entry()

        recorder.setRecording(true)
        feed.send(SentinelEvent.networkEntry(first))

        #expect(recorder.recordedEntries == [first])

        recorder.setRecording(false)

        #expect(!feed.isListening)
    }
```

- [ ] **Step 2: Run it to see it fail**

Run: `swift test --filter RemoteNetworkTests`
Expected: build error, `extra argument 'feed' in call`.

- [ ] **Step 3: Make the recorder listen to the feed**

In `RemoteNetworkRecorder.swift`:

1. The class and `record` stop being `package` (nothing outside the Mac connection calls them any more): `final class RemoteNetworkRecorder: @unchecked Sendable`, `static let shared`, `init`, `func record`, `var recordedEntries` all become internal. The `extension` below loses its `package` too.
2. Replace the stored properties and `init` with:

```swift
    /// The budget for the kept requests, in bytes. The oldest go first.
    private let maximumSize: Int
    private let feed: SentinelEventFeed
    private let lock = NSLock()
    private var isRecording = false
    private var entries: [RemoteNetworkEntry] = []
    private var size = 0
    private var forward: ((RemoteNetworkEntry) -> Void)?

    init(maximumSize: Int = 8 * 1024 * 1024, feed: SentinelEventFeed = .shared) {
        self.maximumSize = maximumSize
        self.feed = feed
    }
```

3. Replace `setRecording(_:)` with:

```swift
    func setRecording(_ isRecording: Bool) {
        lock.locked {
            self.isRecording = isRecording
            if !isRecording {
                entries = []
                size = 0
                forward = nil
            }
        }
        // Outside the lock: the feed calls `record`, which takes it.
        if isRecording {
            feed.setListener { [weak self] event in
                switch event {
                case .networkEntry(let entry):
                    self?.record(entry)
                }
            }
        } else {
            feed.setListener(nil)
        }
    }
```

4. Update the class comment's first line to: `/// Collects the app's requests for Sentinel Companion from the event feed. It keeps the latest ones, so a Mac`.

- [ ] **Step 4: Point the Pulse forwarder at the feed**

Replace the body of `PulseNetworkForwarder` (keep the `#if os(iOS)` and imports) up to `// MARK: - Pulse events` with:

```swift
/// Hands the requests Pulse logs to the event feed. It builds nothing while nobody listens, which is whenever
/// the app's Mac connection is switched off.
final class PulseNetworkForwarder {

    private static let lock = NSLock()
    private static var forwarders: [ObjectIdentifier: PulseNetworkForwarder] = [:]

    private let subscription: AnyCancellable

    /// Starts forwarding the store's requests. A store is forwarded once, however many tools show it.
    static func start(for store: LoggerStore, to feed: SentinelEventFeed = .shared) {
        lock.lock()
        defer { lock.unlock() }
        let id = ObjectIdentifier(store)
        guard forwarders[id] == nil else { return }
        forwarders[id] = PulseNetworkForwarder(store: store, feed: feed)
    }

    private init(store: LoggerStore, feed: SentinelEventFeed) {
        // Pulse sends events on the thread that logged them; the feed takes them from any thread.
        subscription = store.events.sink { event in
            // Building an entry copies the bodies, so skip it when nobody listens.
            guard feed.isListening, let entry = RemoteNetworkEntry(event: event) else { return }
            feed.send(SentinelEvent.networkEntry(entry))
        }
    }
}
```

- [ ] **Step 5: Update the forwarder test**

In `Tests/SentinelPulseTests/PulseNetworkForwarderTests.swift`, `forwardedOnce()`, replace the recorder lines with a feed:

```swift
        let feed = SentinelEventFeed()
        var forwardedCount = 0
        feed.setListener { _ in forwardedCount += 1 }

        PulseNetworkForwarder.start(for: store, to: feed)
        PulseNetworkForwarder.start(for: store, to: feed)
        store.events.send(completedEvent(requestHeaders: [:], responseBody: nil))

        #expect(forwardedCount == 1)
```

- [ ] **Step 6: Run the tests**

Run: `swift test`
Expected: all pass on macOS (the Pulse tests are iOS-only and skipped here).

Run: `xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`
Expected: `** TEST SUCCEEDED **`, including `PulseNetworkForwarderTests` and `DeviceSessionTests`.

- [ ] **Step 7: Commit**

```bash
git add Sentinel/Classes/MacConnection SentinelPulse Tests
git commit -m "Send Pulse's requests through the event feed"
```

---

## Task 3: Split the targets, no behaviour change

This task moves files and changes access only. Every test that passed before still passes after.

**Files:** see the moves below; `Package.swift`; `Sentinel/Classes/**` (access); both `project.pbxproj`; `SentinelCompanion/Sources/SentinelCompanionApp.swift`; `Example/iOSExample/AppDelegate.swift`.

- [ ] **Step 1: Move the source files**

```bash
mkdir -p SentinelRemote SentinelMacConnection/Internal SentinelCompanionKit/Internal Tests/SentinelCompanionTests
cd Sentinel/Classes/MacConnection
for f in RemoteConnection RemoteCrypto RemoteFrame RemoteMessage RemoteMock RemoteBacklog RemoteService RemoteHandshake RemotePairingKeyStore; do git mv Internal/$f.swift ../../../SentinelRemote/$f.swift; done
git mv MacConnectionTool.swift MacConnectionView.swift ../../../SentinelMacConnection/
for f in DeviceSession MacConnectionStore RemoteMockBridge RemoteNetworkRecorder; do git mv Internal/$f.swift ../../../SentinelMacConnection/Internal/$f.swift; done
git mv SentinelCompanionView.swift RemoteDeviceView.swift RemoteNetworkView.swift ../../../SentinelCompanionKit/
for f in RemoteDevice RemoteDeviceServer RemoteAPIMockStore; do git mv Internal/$f.swift ../../../SentinelCompanionKit/Internal/$f.swift; done
cd ../../..
git mv Tests/SentinelTests/MacConnection/SentinelCompanionTests.swift Tests/SentinelCompanionTests/CompanionDeviceTests.swift
for f in Tests/SentinelTests/MacConnection/*.swift; do git mv "$f" Tests/SentinelCompanionTests/; done
ls Sentinel/Classes/MacConnection Tests/SentinelTests/MacConnection 2>/dev/null
```

Expected: the last `ls` prints nothing (both folders are gone or empty; remove them if empty).

- [ ] **Step 2: Split the Keychain store out of `RemotePairingKeyStore.swift`**

`SentinelRemote/RemotePairingKeyStore.swift` keeps only the header, imports and the `RemotePairingKeyStore` protocol. Cut everything from `#if os(macOS)` to the final `#endif` into a new file `SentinelCompanionKit/Internal/RemoteKeychainKeyStore.swift` with the header (`//  SentinelCompanionKit`), `import CryptoKit`, `import Foundation`, `import Security`, `import SentinelRemote`, and that block unchanged.

- [ ] **Step 3: Rewrite `Package.swift`**

```swift
// swift-tools-version:5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Sentinel",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "Sentinel",
            targets: ["Sentinel"]
        ),
        .library(
            name: "SentinelPulse",
            targets: ["SentinelPulse"]
        ),
        .library(
            name: "SentinelMacConnection",
            targets: ["SentinelMacConnection"]
        ),
        // Only the Sentinel Companion app links it.
        .library(
            name: "SentinelCompanionKit",
            targets: ["SentinelCompanionKit"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/kean/Pulse.git", "4.0.0"..<"6.0.0")
    ],
    targets: [
        .target(
            name: "Sentinel",
            dependencies: [],
            path: "Sentinel",
            resources: [
                .process("Assets"),
                .copy("SupportingFiles/PrivacyInfo.xcprivacy")
            ]
        ),
        .target(
            name: "SentinelPulse",
            dependencies: [
                "Sentinel",
                // Pulse has no embeddable console on macOS, so the tool is iOS-only.
                .product(name: "Pulse", package: "Pulse", condition: .when(platforms: [.iOS])),
                .product(name: "PulseUI", package: "Pulse", condition: .when(platforms: [.iOS]))
            ],
            path: "SentinelPulse"
        ),
        // What the device and the Mac both speak. Not a product: it reaches apps through the two below.
        .target(
            name: "SentinelRemote",
            dependencies: ["Sentinel"],
            path: "SentinelRemote"
        ),
        .target(
            name: "SentinelMacConnection",
            dependencies: ["Sentinel", "SentinelRemote"],
            path: "SentinelMacConnection"
        ),
        .target(
            name: "SentinelCompanionKit",
            dependencies: ["Sentinel", "SentinelRemote"],
            path: "SentinelCompanionKit"
        ),
        .testTarget(
            name: "SentinelTests",
            dependencies: ["Sentinel"],
            path: "Tests/SentinelTests"
        ),
        .testTarget(
            name: "SentinelPulseTests",
            dependencies: ["SentinelPulse"],
            path: "Tests/SentinelPulseTests"
        ),
        // One target for both sides, as several suites run a device and a Mac against each other.
        .testTarget(
            name: "SentinelCompanionTests",
            dependencies: ["SentinelRemote", "SentinelMacConnection", "SentinelCompanionKit"],
            path: "Tests/SentinelCompanionTests"
        )
    ]
)
```

- [ ] **Step 4: Fix the imports**

- Every file in `SentinelRemote/`: add `import Sentinel` after the existing imports.
- Every file in `SentinelMacConnection/` and `SentinelCompanionKit/`: add `import Sentinel` and `import SentinelRemote`.
- `SentinelCompanionKit/SentinelCompanionView.swift`: `@_spi(SentinelCompanion) public struct SentinelCompanionView` becomes `public struct SentinelCompanionView`, and the doc comment's paragraph about `@_spi` goes.
- Every file in `Tests/SentinelCompanionTests/`: replace `@testable import Sentinel` with:

```swift
@testable import Sentinel
@testable import SentinelCompanionKit
@testable import SentinelMacConnection
@testable import SentinelRemote
```

- [ ] **Step 5: Make the cross-target API `package`**

Build for both platforms and fix each "inaccessible due to 'internal' protection level" / "cannot find in scope" by marking the declaration and the members named in the error `package` (not `public`):

Run: `swift build 2>&1 | grep -E 'error' | sort -u`
Run: `xcodebuild build -scheme Sentinel-Package -destination 'generic/platform=iOS' 2>&1 | grep -E 'error:' | sort -u`

The declarations that need it, found while writing this plan (expect these, and maybe a few members more):

| File | Declarations |
|---|---|
| `Sentinel/Classes/Core/Internal/NSLock+Locked.swift` | `locked(_:)` |
| `Sentinel/Classes/Core/Internal/Color+HTTPStatus.swift` | `httpStatus(_:)` |
| `Sentinel/Classes/Core/Internal/Font+Size.swift` | `title1Bold`, `subtitle1Bold`, `body1Bold`, `body1Regular`, `caption1Regular` |
| `Sentinel/Classes/Core/Internal/AccessibilityIdentifier.swift` | the type and the cases `MacConnectionView` uses |
| `SentinelListView` (in `Sentinel/Classes/Core`) | the type and its initializer |
| `Sentinel/Classes/APIMocking/Internal/JSONFormatter.swift` | `JSONFormatter`, `prettyPrinted(_:)`, `isValid(_:)`, `repairingQuotes(in:)` |
| `Sentinel/Classes/APIMocking/Internal/APIMockStoring.swift` | the protocol, all its requirements, `activeMocks`, `isEnabled(_:)` |
| `APIMockStore` | the type, `shared`, and the members `RemoteMockBridge` uses |
| `APIMockPersistence` | `defaultFileURL` |
| `Sentinel/Classes/APIMocking/Internal/APIMock+Helpers.swift` | `URLPattern.Kind`, `URLPattern.init(kind:pattern:)`, `kind`, `pattern`, `matches(_:)`, `validationError`, `groupName(from:)` |
| `Sentinel/Classes/APIMocking/APIMockingView.swift` | `APIMockingView` and its memberwise initializer (write it out as `package init(title:store:requestToasts:)`) |
| `Sentinel/Classes/APIMocking/APIMockEditorView.swift` | `APIMockEditorRoute` with `Mode` and an explicit `package init(mode: Mode, draft: APIMockDraft)`; `APIMockEditorView` and its `init` |
| `Sentinel/Classes/APIMocking/Internal/APIMockDraft.swift` | the type, `ResponseKind`, `init()`, `init(mock:)`, and the vars `name`, `method`, `matchKind`, `pattern`, `responseKind`, `statusCode`, `body`, `headers` |
| `Sentinel/Classes/APIMocking/Internal/APIMockingURLProtocol.swift` (or where it's declared) | `mockHeaderName` |
| `SentinelRemote/*` | every type and member the other two targets use: `RemoteConnection` (with `Role`, `Peer`, `Event`, `CloseReason`, `onEvent`, `init`, `start()`, `cancel()`, `send(_:isDroppable:)`, `confirmPairing()`, `rejectPairing()`), `RemoteMessage`, `RemoteMock` (with `makeAPIMock()`, `init(mock:isLocal:)`, `warning`, `isLocal`, `name`), `RemoteMockSwitches`, `RemoteMockCommand`, `RemoteService`, `RemoteDeviceInfo` (with `current(id:)`), `RemotePairingKeyStore`, `formattedPairingCode` |

Within `SentinelCompanionKit`, `RemoteKeychainKeyStore` stays internal.

- [ ] **Step 6: Point the Companion app at the new product**

`SentinelCompanion/Sources/SentinelCompanionApp.swift`: replace `@_spi(SentinelCompanion) import Sentinel` with `import SentinelCompanionKit`.

`SentinelCompanion/SentinelCompanion.xcodeproj/project.pbxproj`: the app now links `SentinelCompanionKit` in place of `Sentinel`:

```bash
sed -i '' -e 's|/\* Sentinel in Frameworks \*/|/* SentinelCompanionKit in Frameworks */|g' -e 's|/\* Sentinel \*/|/* SentinelCompanionKit */|g' -e 's|productName = Sentinel;|productName = SentinelCompanionKit;|' SentinelCompanion/SentinelCompanion.xcodeproj/project.pbxproj
git diff --stat SentinelCompanion/SentinelCompanion.xcodeproj/project.pbxproj
```

Expected: one file changed, 5 lines (the build file, the frameworks phase, the target's package product list, and the product dependency's comment and `productName`).

- [ ] **Step 7: Add the product to the iOS example app**

In `Example/Sentinel.xcodeproj/project.pbxproj`, mirror each `SentinelPulse` line for a new product with the IDs `37A1F00B2E9B000100C0FFEE` (build file) and `37A1F00C2E9B000100C0FFEE` (product dependency). Check first that they're unused:

Run: `grep -c '37A1F00B2E9B000100C0FFEE\|37A1F00C2E9B000100C0FFEE' Example/Sentinel.xcodeproj/project.pbxproj`
Expected: `0`

Then add:

1. In `/* Begin PBXBuildFile section */`, after the `SentinelPulse in Frameworks` line:
   ```
   		37A1F00B2E9B000100C0FFEE /* SentinelMacConnection in Frameworks */ = {isa = PBXBuildFile; productRef = 37A1F00C2E9B000100C0FFEE /* SentinelMacConnection */; };
   ```
2. In the `Example-iOS` frameworks phase (`607FACCD1AFB9204008FA782`), after `37A1F0072E9B000100C0FFEE /* SentinelPulse in Frameworks */,`:
   ```
   				37A1F00B2E9B000100C0FFEE /* SentinelMacConnection in Frameworks */,
   ```
3. In the `Example-iOS` target's `packageProductDependencies`, after `37A1F0062E9B000100C0FFEE /* SentinelPulse */,`:
   ```
   				37A1F00C2E9B000100C0FFEE /* SentinelMacConnection */,
   ```
4. In `/* Begin XCSwiftPackageProductDependency section */`, after the `SentinelPulse` entry:
   ```
   		37A1F00C2E9B000100C0FFEE /* SentinelMacConnection */ = {
   			isa = XCSwiftPackageProductDependency;
   			productName = SentinelMacConnection;
   		};
   ```

`Example/iOSExample/AppDelegate.swift`: add `import SentinelMacConnection` after `import SentinelPulse`.

- [ ] **Step 8: Build and test everything**

Run each and expect success:

```bash
swift test
xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-iOS -destination 'generic/platform=iOS Simulator' build
xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-MacOS -destination 'platform=macOS' build
xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build
xcodebuild test -project Example/Sentinel.xcodeproj -scheme Example-iOS -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Expected: the same tests pass as before the task, now spread over `SentinelTests`, `SentinelPulseTests` and `SentinelCompanionTests`. The UI test `testMacConnectionListsThisMacOnceSwitchedOn` still passes.

- [ ] **Step 9: Commit**

```bash
git add -A Package.swift Sentinel SentinelRemote SentinelMacConnection SentinelCompanionKit SentinelCompanion Example Tests
git status --short
git commit -m "Move the Mac connection into its own products"
```

Check `git status --short` before committing: only source, test and project files.

---

## Task 4: Timeline items and buffer

**Files:**
- Create: `SentinelCompanionKit/Timeline/TimelineItem.swift`, `SentinelCompanionKit/Timeline/TimelineBuffer.swift`
- Create: `Tests/SentinelCompanionTests/CompanionTestSupport.swift`, `Tests/SentinelCompanionTests/TimelineBufferTests.swift`
- Modify: `SentinelCompanionKit/Internal/RemoteDevice.swift`, `Tests/SentinelCompanionTests/CompanionDeviceTests.swift`, `SentinelCompanionKit/RemoteNetworkView.swift`

- [ ] **Step 1: Add the test support**

`Tests/SentinelCompanionTests/CompanionTestSupport.swift`:

```swift
//
//  CompanionTestSupport.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
@testable import Sentinel

extension RemoteNetworkEntry {

    /// A finished `GET` that answered 200, unless told otherwise.
    static func sample(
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
            createdAt: Date(),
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
}
```

- [ ] **Step 2: Write the failing tests**

`Tests/SentinelCompanionTests/TimelineBufferTests.swift`:

```swift
//
//  TimelineBufferTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Timeline buffer")
struct TimelineBufferTests {

    @Test("New items go at the end")
    func appends() {
        var buffer = TimelineBuffer()
        let first = TimelineItem.request(RemoteNetworkEntry.sample())
        let second = TimelineItem.request(RemoteNetworkEntry.sample())

        buffer.add(first)
        buffer.add(second)

        #expect(buffer.items == [first, second])
    }

    @Test("A finished request replaces the one that started, in place")
    func replaces() {
        var buffer = TimelineBuffer()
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
        var buffer = TimelineBuffer(maximumCount: 3)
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
        var buffer = TimelineBuffer()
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
        var buffer = TimelineBuffer()
        buffer.add(TimelineItem.request(RemoteNetworkEntry.sample()))
        buffer.setPaused(true)
        buffer.add(TimelineItem.request(RemoteNetworkEntry.sample()))

        buffer.clear()

        #expect(buffer.items.isEmpty)
        #expect(buffer.pendingItems.isEmpty)
        #expect(buffer.isPaused)
    }
}
```

- [ ] **Step 3: Run them to see them fail**

Run: `swift test --filter TimelineBufferTests`
Expected: build error, `cannot find 'TimelineBuffer' in scope`.

- [ ] **Step 4: Write the item and the buffer**

`SentinelCompanionKit/Timeline/TimelineItem.swift`:

```swift
//
//  TimelineItem.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel

/// One row of a device's timeline. The logs plan adds a case for log messages.
enum TimelineItem: Identifiable, Equatable {

    case request(RemoteNetworkEntry)

    var id: UUID {
        switch self {
        case .request(let entry):
            return entry.id
        }
    }

    var date: Date {
        switch self {
        case .request(let entry):
            return entry.createdAt
        }
    }

    var request: RemoteNetworkEntry? {
        switch self {
        case .request(let entry):
            return entry
        }
    }
}
```

`SentinelCompanionKit/Timeline/TimelineBuffer.swift`:

```swift
//
//  TimelineBuffer.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation

/// A device's timeline, oldest first.
///
/// An item that's already there is replaced in place: a request that started and has now finished, or one a
/// reconnecting device sends again. While paused, new items wait in ``pendingItems`` so the list holds still,
/// but items already shown still update.
struct TimelineBuffer: Equatable {

    /// The Mac keeps this many items per device, dropping the oldest.
    static let defaultMaximumCount = 2000

    let maximumCount: Int
    private(set) var items: [TimelineItem] = []
    private(set) var pendingItems: [TimelineItem] = []
    private(set) var isPaused = false

    init(maximumCount: Int = TimelineBuffer.defaultMaximumCount) {
        self.maximumCount = maximumCount
    }

    mutating func add(_ item: TimelineItem) {
        if let index = items.lastIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else if let index = pendingItems.lastIndex(where: { $0.id == item.id }) {
            pendingItems[index] = item
        } else if isPaused {
            pendingItems.append(item)
            Self.trim(&pendingItems, to: maximumCount)
        } else {
            items.append(item)
            Self.trim(&items, to: maximumCount)
        }
    }

    mutating func setPaused(_ isPaused: Bool) {
        self.isPaused = isPaused
        guard !isPaused else { return }
        items.append(contentsOf: pendingItems)
        pendingItems = []
        Self.trim(&items, to: maximumCount)
    }

    mutating func clear() {
        items = []
        pendingItems = []
    }

    private static func trim(_ items: inout [TimelineItem], to count: Int) {
        if items.count > count {
            items.removeFirst(items.count - count)
        }
    }
}
```

- [ ] **Step 5: Run the tests**

Run: `swift test --filter TimelineBufferTests`
Expected: 5 tests pass.

- [ ] **Step 6: Keep the device's timeline in the buffer**

In `SentinelCompanionKit/Internal/RemoteDevice.swift`:

1. Remove `static let maximumNetworkEntryCount = 2000` and replace `@Published private(set) var networkEntries: [RemoteNetworkEntry] = []` with:

```swift
    /// What the app did, oldest first.
    @Published private(set) var timeline = TimelineBuffer()
```

2. Replace `clearNetworkEntries()` with:

```swift
    func clearTimeline() {
        timeline.clear()
        droppedNetworkEntryCount = 0
    }

    func setPaused(_ isPaused: Bool) {
        timeline.setPaused(isPaused)
    }

    /// The requests in the timeline, oldest first.
    var networkEntries: [RemoteNetworkEntry] {
        timeline.items.compactMap(\.request)
    }
```

3. Replace the whole `// MARK: - Network entries` extension with:

```swift
// MARK: - Network entries

private extension RemoteDevice {

    /// A device that reconnects sends its kept requests again; the buffer replaces them rather than listing
    /// them twice.
    func record(_ entry: RemoteNetworkEntry) {
        timeline.add(TimelineItem.request(entry))
    }
}
```

In `Tests/SentinelCompanionTests/CompanionDeviceTests.swift`, replace `RemoteDevice.maximumNetworkEntryCount` (2 places) with `TimelineBuffer.defaultMaximumCount`, and `device.clearNetworkEntries()` with `device.clearTimeline()`.

In `SentinelCompanionKit/RemoteNetworkView.swift` (deleted in Task 12, kept compiling until then), replace `device.clearNetworkEntries()` with `device.clearTimeline()`.

- [ ] **Step 7: Run all tests**

Run: `swift test`
Expected: all pass.

- [ ] **Step 8: Commit**

```bash
git add SentinelCompanionKit Tests/SentinelCompanionTests
git commit -m "Keep a device's requests in a timeline that can pause"
```

---

## Task 5: Timeline filter

**Files:**
- Create: `SentinelCompanionKit/Timeline/TimelineFilter.swift`
- Test: `Tests/SentinelCompanionTests/TimelineFilterTests.swift`

- [ ] **Step 1: Write the failing tests**

```swift
//
//  TimelineFilterTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Timeline filter")
struct TimelineFilterTests {

    private let users = TimelineItem.request(RemoteNetworkEntry.sample(url: "https://api.example.com/v1/users"))
    private let login = TimelineItem.request(
        RemoteNetworkEntry.sample(
            method: "POST",
            url: "https://auth.example.com/login",
            statusCode: 401,
            isMocked: true
        )
    )
    private let offline = TimelineItem.request(
        RemoteNetworkEntry.sample(
            url: "https://cdn.example.com/a.png",
            statusCode: nil,
            errorDescription: "The Internet connection appears to be offline."
        )
    )
    private let inFlight = TimelineItem.request(RemoteNetworkEntry.sample(isCompleted: false))

    @Test("An empty filter lets everything through and isn't active")
    func empty() {
        let filter = TimelineFilter()

        #expect([users, login, offline, inFlight].allSatisfy(filter.matches))
        #expect(!filter.isActive)
    }

    @Test("Search looks at the URL, the method and the status code, ignoring case")
    func search() {
        var filter = TimelineFilter()

        filter.searchText = "USERS"
        #expect(filter.matches(users))
        #expect(!filter.matches(login))

        filter.searchText = "post"
        #expect(filter.matches(login))

        filter.searchText = " 401 "
        #expect(filter.matches(login))
        #expect(!filter.matches(users))
        #expect(filter.isActive)
    }

    @Test("Errors are statuses from 400 up and failed requests, not requests still in flight")
    func errors() {
        var filter = TimelineFilter()
        filter.showsErrorsOnly = true

        #expect(filter.matches(login))
        #expect(filter.matches(offline))
        #expect(!filter.matches(users))
        #expect(!filter.matches(inFlight))
    }

    @Test("Mocked keeps what an API mock answered")
    func mocked() {
        var filter = TimelineFilter()
        filter.showsMockedOnly = true

        #expect(filter.matches(login))
        #expect(!filter.matches(users))
    }

    @Test("A host keeps that host's requests, ignoring case")
    func host() {
        var filter = TimelineFilter()
        filter.host = "AUTH.example.com"

        #expect(filter.matches(login))
        #expect(!filter.matches(users))
    }

    @Test("The hosts are listed once each, sorted")
    func hosts() {
        let hosts = TimelineFilter.hosts(in: [users, login, offline, inFlight])

        #expect(hosts == ["api.example.com", "auth.example.com", "cdn.example.com"])
    }
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `swift test --filter TimelineFilterTests`
Expected: build error, `cannot find 'TimelineFilter' in scope`.

- [ ] **Step 3: Write the filter**

```swift
//
//  TimelineFilter.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel

/// What the session view's search field and quick filters let through. The filters combine.
struct TimelineFilter: Equatable {

    var searchText = ""
    /// Statuses from 400 up and requests that failed.
    var showsErrorsOnly = false
    /// Requests an API mock answered.
    var showsMockedOnly = false
    /// Only requests to this host, or every host when `nil`.
    var host: String?

    var isActive: Bool {
        !query.isEmpty || showsErrorsOnly || showsMockedOnly || host != nil
    }

    func matches(_ item: TimelineItem) -> Bool {
        switch item {
        case .request(let entry):
            return matches(entry)
        }
    }

    /// The hosts in the items, each once, sorted.
    static func hosts(in items: [TimelineItem]) -> [String] {
        let hosts = items.compactMap { $0.request.flatMap(Self.host(of:)) }
        return Set(hosts).sorted()
    }
}

// MARK: - Requests

private extension TimelineFilter {

    var query: String {
        searchText.trimmingCharacters(in: .whitespaces).lowercased()
    }

    func matches(_ entry: RemoteNetworkEntry) -> Bool {
        if showsErrorsOnly && !Self.isError(entry) {
            return false
        }
        if showsMockedOnly && !entry.isMocked {
            return false
        }
        if let host, Self.host(of: entry) != host.lowercased() {
            return false
        }
        guard !query.isEmpty else { return true }
        let fields = [entry.url, entry.method, entry.statusCode.map(String.init) ?? ""]
        return fields.contains { $0.lowercased().contains(query) }
    }

    static func isError(_ entry: RemoteNetworkEntry) -> Bool {
        entry.errorDescription != nil || (entry.statusCode ?? 0) >= 400
    }

    static func host(of entry: RemoteNetworkEntry) -> String? {
        URLComponents(string: entry.url)?.host?.lowercased()
    }
}
```

- [ ] **Step 4: Run the tests**

Run: `swift test --filter TimelineFilterTests`
Expected: 6 tests pass.

- [ ] **Step 5: Commit**

```bash
git add SentinelCompanionKit/Timeline/TimelineFilter.swift Tests/SentinelCompanionTests/TimelineFilterTests.swift
git commit -m "Filter the timeline by text, errors, mocks and host"
```

---

## Task 6: Copy as cURL

**Files:**
- Create: `SentinelCompanionKit/Inspector/CurlCommand.swift`
- Test: `Tests/SentinelCompanionTests/CurlCommandTests.swift`

- [ ] **Step 1: Write the failing tests**

```swift
//
//  CurlCommandTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Copy as cURL")
struct CurlCommandTests {

    @Test("A GET without a body has no method flag, and its headers are sorted")
    func get() {
        let entry = RemoteNetworkEntry.sample(
            url: "https://api.example.com/v1/users?page=2",
            requestHeaders: ["X-Trace": "1", "Accept": "application/json"]
        )

        #expect(
            CurlCommand.make(for: entry) == """
            curl 'https://api.example.com/v1/users?page=2' \\
              -H 'Accept: application/json' \\
              -H 'X-Trace: 1'
            """
        )
    }

    @Test("A body is sent as it is, and single quotes are escaped for the shell")
    func post() {
        let entry = RemoteNetworkEntry.sample(
            method: "post",
            url: "https://api.example.com/notes",
            requestBody: Data("{\"text\":\"it's\"}".utf8)
        )

        #expect(
            CurlCommand.make(for: entry) == """
            curl -X POST 'https://api.example.com/notes' \\
              --data-raw '{"text":"it'\\''s"}'
            """
        )
    }

    @Test("A body that isn't text, or was cut off, is left out")
    func unusableBody() {
        let binary = RemoteNetworkEntry.sample(method: "PUT", requestBody: Data([0xFF, 0xFE]))
        let cutOff = RemoteNetworkEntry.sample(
            method: "PUT",
            requestBody: Data(repeating: 65, count: RemoteNetworkEntry.maximumBodySize + 1)
        )

        #expect(!CurlCommand.make(for: binary).contains("--data-raw"))
        #expect(!CurlCommand.make(for: cutOff).contains("--data-raw"))
    }
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `swift test --filter CurlCommandTests`
Expected: build error, `cannot find 'CurlCommand' in scope`.

- [ ] **Step 3: Write it**

```swift
//
//  CurlCommand.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel

/// A request as a `curl` command, for repeating it from a terminal.
enum CurlCommand {

    static func make(for entry: RemoteNetworkEntry) -> String {
        let method = entry.method.uppercased()
        let body = entry.requestBody.flatMap(text(of:))
        var parts = ["curl"]
        if method != "GET" || body != nil {
            parts.append("-X \(method)")
        }
        parts.append(quoted(entry.url))
        let headers = entry.requestHeaders.sorted { $0.key.lowercased() < $1.key.lowercased() }
        for (name, value) in headers {
            parts.append("-H \(quoted("\(name): \(value)"))")
        }
        if let body {
            parts.append("--data-raw \(quoted(body))")
        }
        return parts.joined(separator: " \\\n  ")
    }
}

// MARK: - Helpers

private extension CurlCommand {

    /// The body as text, or `nil` when it isn't UTF-8 or was cut off, as sending part of it would mislead.
    static func text(of body: RemoteNetworkEntry.Body) -> String? {
        guard !body.isTruncated, !body.data.isEmpty else { return nil }
        return String(data: body.data, encoding: .utf8)
    }

    /// Single-quoted for a POSIX shell, where nothing inside single quotes is special except the quote itself.
    static func quoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
```

- [ ] **Step 4: Run the tests**

Run: `swift test --filter CurlCommandTests`
Expected: 3 tests pass.

- [ ] **Step 5: Commit**

```bash
git add SentinelCompanionKit/Inspector/CurlCommand.swift Tests/SentinelCompanionTests/CurlCommandTests.swift
git commit -m "Copy a request as a cURL command"
```

---

## Task 7: A mock from a response

**Files:**
- Create: `SentinelCompanionKit/Inspector/APIMockDraft+Response.swift`, `SentinelCompanionKit/Presentation/Presentation.swift`
- Test: `Tests/SentinelCompanionTests/MockDraftFromResponseTests.swift`
- Modify: `SentinelCompanionKit/RemoteNetworkView.swift`

- [ ] **Step 1: Move the presentation helpers out of the old network view**

Create `SentinelCompanionKit/Presentation/Presentation.swift` and move into it, from `RemoteNetworkView.swift`, the `private extension RemoteNetworkEntry` (status and duration text, status colour) and the `private extension RemoteNetworkEntry.Body` (`displayText`, `readableText`), dropping `private` from both extensions. Also move `ReadOnlyTextView` (drop `private`) and add the find bar to it, so ⌘F searches the text:

```swift
//
//  Presentation.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel
import SwiftUI
#if os(macOS)
import AppKit
#endif

// The two extensions moved from RemoteNetworkView.swift go here, unchanged but no longer private:
// `extension RemoteNetworkEntry { statusText, statusColor, durationText }` and
// `extension RemoteNetworkEntry.Body { displayText, readableText }`.

#if os(macOS)

/// An `NSTextView`, as SwiftUI's `Text` slows to a crawl on a body of a megabyte. ⌘F opens its find bar.
struct ReadOnlyTextView: NSViewRepresentable {

    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.usesFindBar = true
            textView.isIncrementalSearchingEnabled = true
            textView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
            textView.textContainerInset = NSSize(width: 4, height: 6)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        textView.string = text
    }
}

#endif
```

`statusColor` uses SwiftUI's `Color` and is fine outside `#if os(macOS)`. Build: `swift build`. Expected: success.

- [ ] **Step 2: Write the failing tests**

```swift
//
//  MockDraftFromResponseTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("Mock this response")
struct MockDraftFromResponseTests {

    @Test("The draft answers the same method and path with the same status, headers and body")
    func http() {
        let entry = RemoteNetworkEntry.sample(
            method: "post",
            url: "https://api.example.com/v1/login?retry=1",
            statusCode: 401,
            responseHeaders: [
                "Content-Type": "application/json",
                "Content-Length": "27",
                "Content-Encoding": "gzip",
                "X-Sentinel-Mock": "Login fails"
            ],
            responseBody: Data("{\"error\":\"invalid_grant\"}".utf8)
        )

        let draft = APIMockDraft(response: entry)

        #expect(draft.name == "POST /v1/login")
        #expect(draft.method == APIMock.HTTPMethod.post)
        #expect(draft.matchKind == APIMock.URLPattern.Kind.wildcard)
        #expect(draft.pattern == "/v1/login")
        #expect(draft.urlPattern.matches(entry.url))
        #expect(draft.responseKind == APIMockDraft.ResponseKind.http)
        #expect(draft.statusCode == "401")
        #expect(draft.headers == ["Content-Type": "application/json"])
        #expect(draft.body.contains("\"error\""))
        #expect(draft.canSave)
    }

    @Test("A request that failed without a response becomes a network error mock")
    func failed() {
        let entry = RemoteNetworkEntry.sample(statusCode: nil, errorDescription: "Offline")

        let draft = APIMockDraft(response: entry)

        #expect(draft.responseKind == APIMockDraft.ResponseKind.networkError)
        #expect(draft.canSave)
    }

    @Test("A cut-off body isn't copied, as the mock would answer with half of it")
    func cutOffBody() {
        let entry = RemoteNetworkEntry.sample(
            responseBody: Data(repeating: 65, count: RemoteNetworkEntry.maximumBodySize + 1)
        )

        let draft = APIMockDraft(response: entry)

        #expect(draft.body.isEmpty)
    }
}
```

- [ ] **Step 3: Run them to see them fail**

Run: `swift test --filter MockDraftFromResponseTests`
Expected: build error, `no exact matches in call to initializer` (no `init(response:)` yet).

- [ ] **Step 4: Write the initializer**

`SentinelCompanionKit/Inspector/APIMockDraft+Response.swift`:

```swift
//
//  APIMockDraft+Response.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel

extension APIMockDraft {

    /// Headers that describe the body as the server sent it, which the mock doesn't repeat, and the marker of
    /// a mocked answer.
    private static let headersLeftOut: Set<String> = [
        "content-length",
        "content-encoding",
        "transfer-encoding",
        APIMockingURLProtocol.mockHeaderName.lowercased()
    ]

    /// A new local mock that answers like the request was answered: the same method and path, with the
    /// status, headers and body it got, or a network error when it got no response.
    init(response entry: RemoteNetworkEntry) {
        self.init()
        let path = URLComponents(string: entry.url).map(\.path).flatMap { $0.isEmpty ? nil : $0 } ?? "/"
        name = "\(entry.method.uppercased()) \(path)"
        method = APIMock.HTTPMethod(rawValue: entry.method.uppercased())
        matchKind = APIMock.URLPattern.Kind.wildcard
        // A path pattern lets any host and query through, so the mock also answers on other environments.
        pattern = path
        guard let code = entry.statusCode else {
            responseKind = ResponseKind.networkError
            return
        }
        statusCode = String(code)
        headers = entry.responseHeaders.filter { !Self.headersLeftOut.contains($0.key.lowercased()) }
        if let responseBody = entry.responseBody, !responseBody.isTruncated, let text = responseBody.readableText {
            body = JSONFormatter.prettyPrinted(text) ?? text
        }
    }
}
```

- [ ] **Step 5: Run the tests**

Run: `swift test --filter MockDraftFromResponseTests`
Expected: 3 tests pass. If `canSave` fails for the network error case, check `APIMockDraft.canSave` — it allows `.networkError` without a status code, so the name and pattern must be non-empty, which they are.

- [ ] **Step 6: Commit**

```bash
git add SentinelCompanionKit Tests/SentinelCompanionTests/MockDraftFromResponseTests.swift Sentinel/Classes/APIMocking
git commit -m "Make a mock from a request's response"
```

---

## Task 8: JSON bodies as a tree

**Files:**
- Create: `SentinelCompanionKit/Inspector/JSONNode.swift`
- Test: `Tests/SentinelCompanionTests/JSONNodeTests.swift`

- [ ] **Step 1: Write the failing tests**

```swift
//
//  JSONNodeTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit

@Suite("JSON tree")
struct JSONNodeTests {

    @Test("Objects list their keys sorted, and every value keeps its type")
    func object() throws {
        let body = RemoteNetworkEntry.Body(data: Data(#"{"b":[1,true,null],"a":"x"}"#.utf8))

        let root = try #require(JSONNode.parse(body))
        let children = try #require(root.children)

        #expect(children.map(\.key) == ["a", "b"])
        #expect(children[0].value == JSONNode.Value.string("x"))
        let array = try #require(children[1].children)
        #expect(array.map(\.value) == [JSONNode.Value.number("1"), JSONNode.Value.bool(true), JSONNode.Value.null])
        #expect(array.map(\.key) == ["0", "1", "2"])
    }

    @Test("Each node has an id unique in the tree, made of its path")
    func ids() throws {
        let body = RemoteNetworkEntry.Body(data: Data(#"{"a":{"a":1}}"#.utf8))

        let root = try #require(JSONNode.parse(body))
        let child = try #require(root.children?.first)
        let grandchild = try #require(child.children?.first)

        #expect(Set([root.id, child.id, grandchild.id]).count == 3)
    }

    @Test("Summaries say what a value is")
    func summaries() throws {
        let body = RemoteNetworkEntry.Body(data: Data(#"{"list":[1,2],"name":"Ana","empty":{}}"#.utf8))

        let children = try #require(JSONNode.parse(body)?.children)

        #expect(children.map(\.summary) == ["{0}", "[2]", "\"Ana\""])
    }

    @Test("Text that isn't JSON, and a body that was cut off, have no tree")
    func notJSON() {
        let text = RemoteNetworkEntry.Body(data: Data("Hello".utf8))
        let cutOff = RemoteNetworkEntry.Body(data: Data(repeating: 32, count: RemoteNetworkEntry.maximumBodySize + 1))

        #expect(JSONNode.parse(text) == nil)
        #expect(JSONNode.parse(cutOff) == nil)
    }
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `swift test --filter JSONNodeTests`
Expected: build error, `cannot find 'JSONNode' in scope`.

- [ ] **Step 3: Write it**

```swift
//
//  JSONNode.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel

/// A JSON body as a tree the inspector expands and collapses.
struct JSONNode: Identifiable, Equatable {

    enum Value: Equatable {
        case object([JSONNode])
        case array([JSONNode])
        case string(String)
        case number(String)
        case bool(Bool)
        case null
    }

    /// Larger bodies show as text: a tree of a few megabytes makes the outline crawl.
    static let maximumSize = 512 * 1024

    /// The path from the root, such as `$.users.0.name`, so it's unique in the tree.
    let id: String
    /// The key in the parent object, or the index in the parent array; `nil` for the root.
    let key: String?
    let value: Value

    var children: [JSONNode]? {
        switch value {
        case .object(let children), .array(let children):
            return children
        case .string, .number, .bool, .null:
            return nil
        }
    }

    var summary: String {
        switch value {
        case .object(let children):
            return "{\(children.count)}"
        case .array(let children):
            return "[\(children.count)]"
        case .string(let text):
            return "\"\(text)\""
        case .number(let text):
            return text
        case .bool(let flag):
            return flag ? "true" : "false"
        case .null:
            return "null"
        }
    }

    /// The tree of a whole, small enough JSON body, or `nil`.
    static func parse(_ body: RemoteNetworkEntry.Body) -> JSONNode? {
        guard !body.isTruncated,
              body.data.count <= maximumSize,
              let object = try? JSONSerialization.jsonObject(with: body.data, options: [.fragmentsAllowed])
        else { return nil }
        return JSONNode(id: "$", key: nil, object: object)
    }
}

// MARK: - Parsing

private extension JSONNode {

    init(id: String, key: String?, object: Any) {
        self.id = id
        self.key = key
        value = Self.value(of: object, id: id)
    }

    static func value(of object: Any, id: String) -> Value {
        switch object {
        case let dictionary as [String: Any]:
            // JSONSerialization doesn't keep the order of the keys, so they're sorted.
            let children = dictionary.keys.sorted().map { key in
                JSONNode(id: "\(id).\(key)", key: key, object: dictionary[key] as Any)
            }
            return .object(children)
        case let array as [Any]:
            let children = array.enumerated().map { index, element in
                JSONNode(id: "\(id).\(index)", key: String(index), object: element)
            }
            return .array(children)
        case let text as String:
            return .string(text)
        case let number as NSNumber:
            // JSONSerialization gives Booleans as NSNumber too; only their type tells them apart.
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            return .number(number.stringValue)
        default:
            return .null
        }
    }
}
```

- [ ] **Step 4: Run the tests**

Run: `swift test --filter JSONNodeTests`
Expected: 4 tests pass.

- [ ] **Step 5: Commit**

```bash
git add SentinelCompanionKit/Inspector/JSONNode.swift Tests/SentinelCompanionTests/JSONNodeTests.swift
git commit -m "Read a JSON body as a tree"
```

---

## Task 9: The connect view

**Files:**
- Create: `SentinelCompanionKit/Connect/ConnectView.swift`, `SentinelCompanionKit/Connect/ConnectDeviceRow.swift`
- Modify: `SentinelCompanionKit/SentinelCompanionView.swift` (rewritten), `SentinelCompanionKit/Presentation/Presentation.swift`

Views have no unit tests (design › Logic and tests); each task ends with a build and a look in Task 13.

- [ ] **Step 1: Add the device state colour to `Presentation.swift`**

```swift
#if os(macOS)

extension RemoteDevice.State {

    var color: Color {
        switch self {
        case .connected: return .green
        case .pairing: return .orange
        case .disconnected: return .gray
        }
    }
}

#endif
```

- [ ] **Step 2: Write the row**

`SentinelCompanionKit/Connect/ConnectDeviceRow.swift`:

```swift
//
//  ConnectDeviceRow.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SentinelRemote
import SwiftUI

/// A device in the connect view: its pairing code while it pairs, otherwise a way to open it.
struct ConnectDeviceRow: View {

    @ObservedObject var device: RemoteDevice
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(device.state.color)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.info.appName)
                    .font(.body1Bold)
                Text(device.info.deviceName)
                    .font(.caption1Regular)
                    .foregroundColor(.secondary)
            }
            Spacer()
            actions
        }
        .padding(.vertical, 6)
        .opacity(isDisconnected ? 0.5 : 1)
    }
}

// MARK: - Helpers

private extension ConnectDeviceRow {

    @ViewBuilder
    var actions: some View {
        switch device.state {
        case .pairing(let code):
            Text(code.formattedPairingCode)
                .font(.system(size: 20, weight: .semibold, design: .monospaced))
                .textSelection(.enabled)
                .help("Allow it only if the device shows the same code.")
            Button("Deny", role: .cancel, action: device.rejectPairing)
            Button("Allow") {
                device.allowPairing()
                open()
            }
            .keyboardShortcut(.defaultAction)
        case .connected, .disconnected:
            Button("Open", action: open)
        }
    }

    var isDisconnected: Bool {
        if case .disconnected = device.state {
            return true
        }
        return false
    }
}

#endif
```

- [ ] **Step 3: Write the connect view**

`SentinelCompanionKit/Connect/ConnectView.swift`:

```swift
//
//  ConnectView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SentinelRemote
import SwiftUI

/// What the window shows before a device is opened: the devices that connected since launch.
struct ConnectView: View {

    @ObservedObject var server: RemoteDeviceServer
    let open: (RemoteDevice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Connect a device")
                .font(.title2.bold())
            Text("Add MacConnectionTool to the app's Sentinel tools, open it on the device and switch on the connection. The device shows up here.")
                .foregroundColor(.secondary)
            if server.devices.isEmpty {
                Text("No devices yet.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(server.devices) { device in
                    ConnectDeviceRow(device: device) {
                        open(device)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: false))
            }
            Text(statusText)
                .font(.caption1Regular)
                .foregroundColor(.secondary)
        }
        .padding(24)
        .frame(maxWidth: 560, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Helpers

private extension ConnectView {

    var statusText: String {
        switch server.status {
        case .starting:
            return "Starting…"
        case .listening(let port) where port == RemoteService.preferredPort.rawValue:
            return "Waiting for devices."
        case .listening:
            return "Waiting for devices. Another app uses port \(RemoteService.preferredPort.rawValue), so the iOS Simulator can't connect."
        case .failed(let message):
            return "Can't wait for devices: \(message)"
        }
    }
}

#endif
```

- [ ] **Step 4: Rewrite the root view**

Replace `SentinelCompanionKit/SentinelCompanionView.swift` with the version below. Until Task 10 adds `SessionView`, the session branch shows the old `RemoteDeviceView`, so the app keeps working between tasks.

```swift
//
//  SentinelCompanionView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 13.10.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The window of Sentinel Companion: the connect view until a device is opened, then that device's session.
/// One device at a time. Creating it starts listening for devices.
public struct SentinelCompanionView: View {

    @StateObject private var server = RemoteDeviceServer.makeDefault()
    @State private var openDeviceID: String?
    /// The first device that connects after launch opens on its own; after that the user picks.
    @State private var hasOpenedDevice = false

    public init() {}

    public var body: some View {
        Group {
            if let device = openDevice {
                RemoteDeviceView(device: device)
                    .toolbar {
                        Button("Switch Device…") {
                            openDeviceID = nil
                        }
                    }
            } else {
                ConnectView(server: server, open: open)
            }
        }
        .onAppear {
            server.start()
        }
        .onChange(of: server.devices.map(\.id)) { _ in
            openFirstConnectedDeviceIfNeeded()
        }
    }
}

// MARK: - Helpers

private extension SentinelCompanionView {

    var openDevice: RemoteDevice? {
        server.devices.first { $0.id == openDeviceID }
    }

    func open(_ device: RemoteDevice) {
        openDeviceID = device.id
        hasOpenedDevice = true
    }

    func openFirstConnectedDeviceIfNeeded() {
        guard !hasOpenedDevice, let device = server.devices.first(where: { $0.state == .connected }) else { return }
        open(device)
    }
}

#endif
```

- [ ] **Step 5: Build**

Run: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add SentinelCompanionKit
git commit -m "Start Sentinel Companion on a connect view"
```

---

## Task 10: The session view

**Files:**
- Create: `SentinelCompanionKit/Session/SessionView.swift`, `SentinelCompanionKit/Session/DeviceMenu.swift`, `SentinelCompanionKit/Session/TimelineTable.swift`
- Modify: `SentinelCompanionKit/SentinelCompanionView.swift`, `SentinelCompanionKit/Presentation/Presentation.swift`

- [ ] **Step 1: Add the row presentation to `Presentation.swift`**

```swift
extension TimelineItem {

    var statusText: String {
        switch self {
        case .request(let entry):
            return entry.statusText
        }
    }

    var statusColor: Color {
        switch self {
        case .request(let entry):
            return entry.statusColor
        }
    }

    /// The method of a request.
    var kind: String {
        switch self {
        case .request(let entry):
            return entry.method.uppercased()
        }
    }

    /// The URL of a request.
    var title: String {
        switch self {
        case .request(let entry):
            return entry.url
        }
    }

    var isMocked: Bool {
        switch self {
        case .request(let entry):
            return entry.isMocked
        }
    }
}
```

- [ ] **Step 2: Write the table**

`SentinelCompanionKit/Session/TimelineTable.swift`:

```swift
//
//  TimelineTable.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The timeline, oldest first. It follows the newest item while `followsNewest` is on.
struct TimelineTable: View {

    let items: [TimelineItem]
    @Binding var selection: TimelineItem.ID?
    let followsNewest: Bool

    var body: some View {
        ScrollViewReader { proxy in
            Table(items, selection: $selection) {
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
            .onChange(of: items.last?.id) { id in
                guard followsNewest, let id else { return }
                proxy.scrollTo(id, anchor: .bottom)
            }
        }
    }
}

#endif
```

- [ ] **Step 3: Write the device menu**

`SentinelCompanionKit/Session/DeviceMenu.swift`:

```swift
//
//  DeviceMenu.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The toolbar's device: what it is, and a way back to the connect view.
struct DeviceMenu: View {

    @ObservedObject var device: RemoteDevice
    /// Other devices asking to pair.
    let waitingDeviceCount: Int
    let switchDevice: () -> Void

    var body: some View {
        Menu {
            Section(device.info.deviceName) {
                Text("\(device.info.appName) \(device.info.appVersion)")
                Text(device.info.bundleID)
                Text(device.info.systemVersion)
            }
            Divider()
            Button(switchTitle, action: switchDevice)
        } label: {
            Label {
                Text("\(device.info.appName) · \(device.info.deviceName)")
            } icon: {
                Image(systemName: "circle.fill")
                    .foregroundColor(device.state.color)
            }
            .labelStyle(.titleAndIcon)
        }
        .help(waitingDeviceCount > 0 ? "\(waitingDeviceCount) more devices want to connect." : device.info.bundleID)
    }
}

// MARK: - Helpers

private extension DeviceMenu {

    var switchTitle: String {
        waitingDeviceCount > 0 ? "Switch Device… (\(waitingDeviceCount) waiting)" : "Switch Device…"
    }
}

#endif
```

- [ ] **Step 4: Write the session view**

`SentinelCompanionKit/Session/SessionView.swift`. The inspector and the mocks come in Tasks 11 and 12; for now the inspector slot shows a placeholder and the mocks button is left out.

```swift
//
//  SessionView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// One device's session: the timeline, the inspector and the toolbar that filters them.
struct SessionView: View {

    @ObservedObject var device: RemoteDevice
    let waitingDeviceCount: Int
    let switchDevice: () -> Void

    @State private var filter = TimelineFilter()
    @State private var selectedID: TimelineItem.ID?

    var body: some View {
        VStack(spacing: 0) {
            banners
            HSplitView {
                TimelineTable(
                    items: filteredItems,
                    selection: $selectedID,
                    followsNewest: !device.timeline.isPaused && selectedID == nil
                )
                .frame(minWidth: 420)
                inspector
                    .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(device.info.appName)
        .searchable(text: $filter.searchText, placement: .toolbar, prompt: "URL, method or status")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                DeviceMenu(
                    device: device,
                    waitingDeviceCount: waitingDeviceCount,
                    switchDevice: switchDevice
                )
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Toggle(isOn: pausedBinding) {
                    Label("Pause", systemImage: "pause.fill")
                }
                .help("Stop the timeline from moving while you read it.")
                Toggle("Errors", isOn: $filter.showsErrorsOnly)
                    .toggleStyle(.button)
                Toggle("Mocked", isOn: $filter.showsMockedOnly)
                    .toggleStyle(.button)
                hostPicker
                Button {
                    selectedID = nil
                    device.clearTimeline()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .disabled(device.timeline.items.isEmpty && device.timeline.pendingItems.isEmpty)
            }
        }
    }
}

// MARK: - Parts

private extension SessionView {

    @ViewBuilder
    var banners: some View {
        switch device.state {
        case .disconnected(let message):
            banner("Disconnected: \(message) Waiting for it to come back.")
        case .pairing(let code):
            banner("Waiting for \(device.info.deviceName) to confirm the code \(code.formattedPairingCode).")
        case .connected:
            EmptyView()
        }
        if device.droppedNetworkEntryCount > 0 {
            banner("\(device.droppedNetworkEntryCount) requests were left out because the connection fell behind.")
        }
        if device.timeline.isPaused, !device.timeline.pendingItems.isEmpty {
            HStack {
                Text("↓ \(device.timeline.pendingItems.count) new")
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

    @ViewBuilder
    var inspector: some View {
        Text(device.timeline.items.isEmpty ? "Requests the app makes show up here." : "Select a request.")
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var hostPicker: some View {
        Picker("Host", selection: $filter.host) {
            Text("All Hosts").tag(String?.none)
            ForEach(TimelineFilter.hosts(in: device.timeline.items), id: \.self) { host in
                Text(host).tag(String?.some(host))
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: 200)
    }

    func banner(_ message: String) -> some View {
        Text(message)
            .font(.caption1Regular)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.orange.opacity(0.15))
    }

    var filteredItems: [TimelineItem] {
        device.timeline.items.filter(filter.matches)
    }

    var pausedBinding: Binding<Bool> {
        Binding(
            get: { device.timeline.isPaused },
            set: { device.setPaused($0) }
        )
    }
}

#endif
```

- [ ] **Step 5: Show the session view**

In `SentinelCompanionView.swift`, replace the `RemoteDeviceView(device: device).toolbar { … }` block with:

```swift
                SessionView(
                    device: device,
                    waitingDeviceCount: waitingDeviceCount,
                    switchDevice: { openDeviceID = nil }
                )
                .id(device.id)
```

and add to the `Helpers` extension:

```swift
    /// Devices other than the open one that are asking to pair.
    var waitingDeviceCount: Int {
        server.devices.filter { device in
            guard device.id != openDeviceID, case .pairing = device.state else { return false }
            return true
        }.count
    }
```

`.id(device.id)` resets the session's filter and selection when another device is opened.

`waitingDeviceCount` and `openFirstConnectedDeviceIfNeeded()` read each device's `state`, but `SentinelCompanionView` observes only the server. Make the server announce state changes: at the end of the `.pairingCode`, `.connected` and `.closed` cases in `RemoteDeviceServer.handle(_:from:)` (not `.message`, which is frequent and changes no state), add `objectWillChange.send()`, with one comment on the first: `// The window reads the devices' states: who's waiting to pair, and which to open first.` Then also call `openFirstConnectedDeviceIfNeeded()` from `.onReceive(server.objectWillChange) { _ in DispatchQueue.main.async { openFirstConnectedDeviceIfNeeded() } }` in place of the `.onChange(of: server.devices.map(\.id))` (the async hop reads the state after the change, as `objectWillChange` fires before it).

- [ ] **Step 6: Build**

Run: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 7: Commit**

```bash
git add SentinelCompanionKit
git commit -m "Show a device's session as a timeline with filters and pause"
```

---

## Task 11: The inspector

**Files:**
- Create: `SentinelCompanionKit/Inspector/RequestInspector.swift`, `SentinelCompanionKit/Inspector/JSONTreeView.swift`
- Modify: `SentinelCompanionKit/Session/SessionView.swift`, `SentinelCompanionKit/Presentation/Presentation.swift`

- [ ] **Step 1: Add the raw text of a body to `Presentation.swift`**

In the `extension RemoteNetworkEntry.Body` moved in Task 7, add:

```swift
    /// The body as sent, without formatting, with a note when it was cut off.
    var rawText: String {
        guard let text = readableText else { return displayText }
        guard isTruncated else { return text }
        let shown = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        return "\(text)\n\n— Showing the first \(shown) of \(total). —"
    }
```

- [ ] **Step 2: Write the tree view**

`SentinelCompanionKit/Inspector/JSONTreeView.swift`:

```swift
//
//  JSONTreeView.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import SwiftUI

/// A JSON body as an outline: the root's children at the top level, each expandable.
struct JSONTreeView: View {

    let root: JSONNode

    var body: some View {
        List(root.children ?? [root], children: \.children) { node in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let key = node.key {
                    Text(key)
                        .fontWeight(.semibold)
                }
                Text(node.summary)
                    .foregroundColor(node.children == nil ? .primary : .secondary)
                    .lineLimit(3)
            }
            .font(.system(.body, design: .monospaced))
            .textSelection(.enabled)
        }
        .listStyle(.inset)
    }
}

#endif
```

- [ ] **Step 3: Write the request inspector**

`SentinelCompanionKit/Inspector/RequestInspector.swift`:

```swift
//
//  RequestInspector.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import AppKit
import Sentinel
import SwiftUI

/// The selected request: Request, Response and Timing tabs, and the actions on it.
struct RequestInspector: View {

    private enum Tab: Hashable {
        case request
        case response
        case timing
    }

    private enum Part: Hashable {
        case headers
        case body
        case raw
    }

    let entry: RemoteNetworkEntry
    /// `false` while the device is away, as a new mock couldn't reach it.
    let canMock: Bool
    let mockResponse: () -> Void

    @State private var tab = Tab.response
    @State private var part = Part.body

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Picker("Tab", selection: $tab) {
                Text("Request").tag(Tab.request)
                Text("Response").tag(Tab.response)
                Text("Timing").tag(Tab.timing)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch tab {
            case .request:
                partPicker
                content(headers: entry.requestHeaders, body: entry.requestBody)
            case .response:
                partPicker
                if entry.isCompleted {
                    content(headers: entry.responseHeaders, body: entry.responseBody)
                } else {
                    placeholder("Waiting for the response…")
                }
            case .timing:
                timing
            }
            HStack {
                Button("Copy as cURL") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(CurlCommand.make(for: entry), forType: .string)
                }
                Button("Mock This Response", action: mockResponse)
                    .disabled(!canMock || !entry.isCompleted)
                Spacer()
            }
        }
        .padding(12)
    }
}

// MARK: - Parts

private extension RequestInspector {

    var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(entry.method.uppercased()) \(entry.url)")
                .font(.system(.body, design: .monospaced))
                .lineLimit(3)
                .textSelection(.enabled)
            HStack(spacing: 12) {
                Text(entry.statusText)
                    .foregroundColor(entry.statusColor)
                if !entry.durationText.isEmpty {
                    Text(entry.durationText)
                }
                if entry.isMocked {
                    Text("MOCK")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange.opacity(0.3)))
                }
            }
            .font(.caption1Regular)
            .foregroundColor(.secondary)
            if let error = entry.errorDescription {
                Text(error)
                    .font(.caption1Regular)
                    .foregroundColor(.red)
            }
        }
    }

    var partPicker: some View {
        Picker("Part", selection: $part) {
            Text("Headers").tag(Part.headers)
            Text("Body").tag(Part.body)
            Text("Raw").tag(Part.raw)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    @ViewBuilder
    func content(headers: [String: String], body: RemoteNetworkEntry.Body?) -> some View {
        switch part {
        case .headers:
            ReadOnlyTextView(text: Self.text(of: headers))
        case .body:
            if let body, let root = JSONNode.parse(body) {
                JSONTreeView(root: root)
            } else {
                ReadOnlyTextView(text: body?.displayText ?? "No body")
            }
        case .raw:
            ReadOnlyTextView(text: body?.rawText ?? "No body")
        }
    }

    var timing: some View {
        Form {
            LabeledContent("Started") {
                Text(entry.createdAt, format: Date.FormatStyle().hour().minute().second())
            }
            LabeledContent("Duration", value: entry.durationText.isEmpty ? "In flight" : entry.durationText)
        }
        .formStyle(.grouped)
    }

    func placeholder(_ text: String) -> some View {
        Text(text)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static func text(of headers: [String: String]) -> String {
        guard !headers.isEmpty else { return "No headers" }
        return headers
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { "\($0.key): \($0.value)" }
            .joined(separator: "\n")
    }
}

#endif
```

- [ ] **Step 4: Show it in the session**

In `SessionView.swift`, add `@ObservedObject var mockStore: RemoteAPIMockStore` after `device` (Task 12 uses it for the mocks too), and replace the `inspector` property with:

```swift
    @ViewBuilder
    var inspector: some View {
        if let item = device.timeline.items.first(where: { $0.id == selectedID }) {
            switch item {
            case .request(let entry):
                RequestInspector(
                    entry: entry,
                    canMock: mockStore.isEditable,
                    mockResponse: {}
                )
            }
        } else {
            Text(device.timeline.items.isEmpty ? "Requests the app makes show up here." : "Select a request.")
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
```

The inspector isn't given an `.id`, so the chosen tab stays when another row is selected.

In `SentinelCompanionView.swift`, pass the store: `SessionView(device: device, mockStore: device.mockStore, waitingDeviceCount: …, switchDevice: …)`.

- [ ] **Step 5: Build**

Run: `xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add SentinelCompanionKit
git commit -m "Inspect a request in tabs, with JSON as a tree and copy as cURL"
```

---

## Task 12: Mocks: checklist and side panel

**Files:**
- Create: `SentinelCompanionKit/Mocks/MocksPopover.swift`, `SentinelCompanionKit/Mocks/MockSidePanel.swift`
- Modify: `SentinelCompanionKit/Session/SessionView.swift`, `Sentinel/Classes/APIMocking/APIMockEditorView.swift`, `Sentinel/Classes/APIMocking/APIMockingView.swift`
- Delete: `SentinelCompanionKit/RemoteDeviceView.swift`, `SentinelCompanionKit/RemoteNetworkView.swift`

- [ ] **Step 1: Let the caller size the macOS editor**

The macOS editor sets `.frame(minWidth: 520, minHeight: 600)` itself, which is right for a sheet and too wide for a side panel. In `APIMockEditorView.swift`, delete that line from the `#else` branch of `body`. In `APIMockingView.swift`, give the sheet the size instead:

```swift
        .sheet(item: $editor) { route in
            APIMockEditorView(
                route: route,
                isEditable: store.isEditable,
                save: store.save,
                delete: store.delete,
                dismiss: { editor = nil }
            )
            #if os(macOS)
            .frame(minWidth: 520, minHeight: 600)
            #endif
        }
```

Run: `xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-MacOS -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 2: Write the checklist**

`SentinelCompanionKit/Mocks/MocksPopover.swift`:

```swift
//
//  MocksPopover.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The toolbar's mocks: the main switch and a checklist. Editing opens the side panel.
struct MocksPopover: View {

    @ObservedObject var store: RemoteAPIMockStore
    let edit: (APIMockEditorRoute) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("API mocking", isOn: mockingBinding)
                .toggleStyle(.switch)
            Divider()
            if store.localMocks.isEmpty && store.appMocks.isEmpty {
                Text("The app has no mocks yet.")
                    .foregroundColor(.secondary)
            } else {
                List {
                    if !store.localMocks.isEmpty {
                        Section("Made in Sentinel") {
                            rows(store.localMocks, mode: APIMockEditorRoute.Mode.editLocal)
                        }
                    }
                    if !store.appMocks.isEmpty {
                        Section("From the app") {
                            rows(store.appMocks, mode: APIMockEditorRoute.Mode.viewApp)
                        }
                    }
                }
                .frame(minHeight: 160, maxHeight: 360)
            }
            Divider()
            Button("New Mock…") {
                edit(APIMockEditorRoute(mode: APIMockEditorRoute.Mode.create, draft: APIMockDraft()))
            }
        }
        .padding(12)
        .frame(width: 340)
        .disabled(!store.isEditable)
    }
}

// MARK: - Helpers

private extension MocksPopover {

    func rows(_ mocks: [APIMock], mode: APIMockEditorRoute.Mode) -> some View {
        ForEach(mocks) { mock in
            HStack {
                Toggle(isOn: enabledBinding(for: mock)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mock.name)
                        if let warning = store.warning(for: mock) {
                            Text(warning)
                                .font(.caption1Regular)
                                .foregroundColor(.orange)
                        }
                    }
                }
                .toggleStyle(.checkbox)
                Spacer()
                Button {
                    edit(APIMockEditorRoute(mode: mode, draft: APIMockDraft(mock: mock)))
                } label: {
                    Image(systemName: mode == APIMockEditorRoute.Mode.viewApp ? "eye" : "pencil")
                }
                .buttonStyle(.borderless)
                .help(mode == APIMockEditorRoute.Mode.viewApp ? "View" : "Edit")
            }
        }
    }

    var mockingBinding: Binding<Bool> {
        Binding(
            get: { store.isMockingEnabled },
            set: { store.setMockingEnabled($0) }
        )
    }

    func enabledBinding(for mock: APIMock) -> Binding<Bool> {
        Binding(
            get: { store.isEnabled(mock) },
            set: { store.setEnabled($0, for: mock) }
        )
    }
}

#endif
```

`APIMockEditorRoute.Mode` must be `Equatable` for the `==` above. It's a plain enum without associated values, so it already is.

- [ ] **Step 3: Write the side panel**

`SentinelCompanionKit/Mocks/MockSidePanel.swift`:

```swift
//
//  MockSidePanel.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

#if os(macOS)

import Sentinel
import SwiftUI

/// The mock editor beside the timeline, so the next request can be watched after saving.
struct MockSidePanel: View {

    static let width: CGFloat = 400

    let route: APIMockEditorRoute
    @ObservedObject var store: RemoteAPIMockStore
    let close: () -> Void

    var body: some View {
        APIMockEditorView(
            route: route,
            isEditable: store.isEditable,
            save: store.save,
            delete: store.delete,
            dismiss: close
        )
        // A new route starts a new draft; without this the editor would keep the previous one's state.
        .id(route.id)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
    }
}

#endif
```

- [ ] **Step 4: Put both in the session**

In `SessionView.swift`:

1. Add state: `@State private var editor: APIMockEditorRoute?` and `@State private var isShowingMocks = false`.
2. Wrap the `HSplitView` so the panel sits on its right:

```swift
            HStack(spacing: 0) {
                HSplitView {
                    // TimelineTable and inspector, unchanged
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
```

3. Add the mocks button as the last item of the `ToolbarItemGroup`:

```swift
                Button {
                    isShowingMocks.toggle()
                } label: {
                    Label(mocksTitle, systemImage: "theatermasks")
                        .labelStyle(.titleAndIcon)
                }
                .popover(isPresented: $isShowingMocks, arrowEdge: .bottom) {
                    MocksPopover(store: mockStore) { route in
                        isShowingMocks = false
                        editor = route
                    }
                }
```

4. Add to the `Parts` extension:

```swift
    var mocksTitle: String {
        let count = mockStore.activeMocks.count
        return count > 0 ? "Mocks (\(count))" : "Mocks"
    }
```

5. Make "Mock This Response" open the panel: in `inspector`, replace `mockResponse: {}` with

```swift
                    mockResponse: {
                        editor = APIMockEditorRoute(
                            mode: APIMockEditorRoute.Mode.create,
                            draft: APIMockDraft(response: entry)
                        )
                    }
```

- [ ] **Step 5: Delete the old views**

```bash
git rm SentinelCompanionKit/RemoteDeviceView.swift SentinelCompanionKit/RemoteNetworkView.swift
```

`APIMockingView` is no longer used outside `Sentinel`; set it and its initializer back to internal.

- [ ] **Step 6: Build and test**

```bash
xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build
swift test
```

Expected: build succeeds; all tests pass.

- [ ] **Step 7: Commit**

```bash
git add -A SentinelCompanionKit Sentinel/Classes/APIMocking
git commit -m "Switch mocks from a checklist and edit them beside the timeline"
```

---

## Task 13: Check it by hand

No code changes unless something's wrong. Fix what you find in the task it belongs to, then come back here.

- [ ] **Step 1: Run the Companion**

```bash
xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' -derivedDataPath /tmp/companion-dd build
open /tmp/companion-dd/Build/Products/Debug/SentinelCompanion.app
```

Expected: the connect view, saying "Waiting for devices."

- [ ] **Step 2: Run the example app in the Simulator and connect**

Build and run the `Example-iOS` scheme on an iPhone simulator (the iOS Simulator tool, or Xcode). In the app: open Sentinel, go to Tools › Connect to Mac, switch it on, pick *This Mac*.

Check, in order:

1. The Mac shows the device with a pairing code matching the Simulator's. **Allow** opens the session; the banner says it waits for the device; confirming on the device removes it.
2. Use the example app to make requests. Rows appear at the bottom and the table follows them.
3. Select a row: the table stops following. The inspector shows Request / Response / Timing; Body shows a JSON tree; Raw shows text and ⌘F finds in it; Copy as cURL puts a command on the clipboard that runs in Terminal.
4. **Pause**: new requests show "↓ N new"; **Resume** adds them.
5. **Errors**, **Mocked** and the host picker narrow the list; the search field narrows it further.
6. **Mocks**: the checklist switches a mock; the badge count follows. **Mock This Response** opens the side panel filled in from the request; **Save** adds it, and the next matching request shows MOCK.
7. Switch off the connection on the device: the disconnected banner shows and the mock controls go grey. Switch it on again: the same timeline carries on.
8. **Switch Device…** returns to the connect view; **Open** goes back.

If step 2's table doesn't scroll to new rows (`ScrollViewReader` not driving `Table`), change `TimelineTable` to newest-first: pass `items.reversed()` to `Table`, scroll to `items.last?.id` with `anchor: .top`, and update the design's Timeline paragraph to say newest first.

- [ ] **Step 3: Run every suite once more**

```bash
swift test
xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
xcodebuild test -project Example/Sentinel.xcodeproj -scheme Example-iOS -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Expected: all succeed.

---

## Task 14: Docs

**Files:** `README.md`, `Sentinel/Documentation.docc/Sentinel.md`, `Sentinel/Documentation.docc/Articles/Setup.md`, `CHANGELOG.md`, `CLAUDE.md`

- [ ] **Step 1: README**

In `#### MacConnectionTool` (around line 470):

1. After the first paragraph, add:

   > The tool is in its own product, so apps that don't use Sentinel Companion don't build it. Add `SentinelMacConnection` to the app's target next to `Sentinel`, and `import SentinelMacConnection` where Sentinel is configured.

2. Replace the "Once connected, Sentinel Companion shows:" list with:

   > Sentinel Companion opens the first device that connects. Its window shows what the app does as a timeline, newest at the bottom, with the selected request's headers, body and timing beside it. The toolbar pauses the timeline, filters it to errors, mocked requests or one host, and searches it. *Mocks* lists the app's API mocks with a checkmark to switch each one; creating or editing a mock opens it beside the timeline, and *Mock This Response* starts one from a request. Every change is made on the device, and the mock controls are disabled while it's disconnected. Requests come from [Pulse](https://github.com/kean/Pulse), so the app needs *PulseTool*. Bodies over 1 MB are cut off.

- [ ] **Step 2: DocC**

`MacConnectionTool` is no longer in the `Sentinel` module. In `Sentinel/Documentation.docc/Sentinel.md`, remove the line `- ``MacConnectionTool```. In `Articles/Setup.md` › `### MacConnectionTool`, change ``` ``MacConnectionTool`` ``` symbol links to plain code (`` `MacConnectionTool` ``) and add the sentence about the `SentinelMacConnection` product from Step 1.

- [ ] **Step 3: CHANGELOG**

At the top, under the intro paragraph, add:

```markdown
## [Unreleased]

### Added

- `MacConnectionTool` (iOS), in the new `SentinelMacConnection` product, connects the app to Sentinel Companion, a Mac app in this repository that shows the app's requests live as a timeline and controls its API mocks. Apps that don't add the product don't build any of it.
```

- [ ] **Step 4: CLAUDE.md**

1. In **What this is**, after the SwiftPM sentence: `Products: Sentinel, SentinelPulse, SentinelMacConnection (device side of Sentinel Companion) and SentinelCompanionKit (Mac side; only the Companion app links it).`
2. Replace the **Sentinel Companion** section with:

   > `SentinelCompanion/` is a Mac app that shows a device's requests live and controls its API mocks. It's a thin shell around `SentinelCompanionView` from the `SentinelCompanionKit` product, and consumes the repository as a local package like the example apps. Devices connect through `MacConnectionTool` in the `SentinelMacConnection` product. What both sides speak (connection, crypto, messages) is in `SentinelRemote`, an internal target. Connections run over Network.framework with Bonjour (`_sentinel._tcp`), and the Simulator connects on localhost. Pairing and encryption use CryptoKit rather than TLS, because a TLS server can't pick a pre-shared key after the device says who it is. Producers such as `SentinelPulse` don't know about the connection: they send to `SentinelEventFeed`, a `package` type in `Sentinel` that does nothing until the connection listens. Types shared across these targets are `package`, not `public`.

3. In **Tests**, add `Tests/SentinelCompanionTests` to the unit test targets: `(one target for both sides of the connection, as several suites run a device and a Mac against each other)`.

- [ ] **Step 5: Commit**

```bash
git add README.md Sentinel/Documentation.docc CHANGELOG.md CLAUDE.md
git commit -m "Document the Mac connection's own product and the new Companion window"
```
