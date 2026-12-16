# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

This project can use AI assistance freely.

## What this is

Sentinel is an Infinum library (iOS 15+, macOS 13+) that gives an app one debug screen hosting all of its debug tools, opened by a trigger such as a shake, a screenshot or a notification. It is distributed only through SwiftPM (`Package.swift`); CocoaPods support was dropped after 2.3.0. Products: Sentinel, SentinelPulse, SentinelMacConnection (device side of Sentinel Companion) and SentinelCompanionKit (Mac side; only the Companion app links it).

## Commands

The example apps consume the repository root as a local Swift package (`Example/Sentinel.xcodeproj` → package reference `..`), so new source files are picked up without any extra step.

```bash
xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-iOS -destination 'generic/platform=iOS Simulator' build
```

```bash
xcodebuild -project Example/Sentinel.xcodeproj -scheme Example-MacOS -destination 'platform=macOS' build
```

```bash
xcodebuild -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS' build
```

```bash
xcodebuild test -project SentinelCompanion/SentinelCompanion.xcodeproj -scheme SentinelCompanion -destination 'platform=macOS'
```

Build the SwiftPM package for iOS (a plain `swift build` on a Mac only builds the macOS variant):

```bash
xcodebuild -scheme Sentinel -destination 'generic/platform=iOS' build
```

## Tests

There are three layers, plus the Companion app's own unit tests. Unit and integration tests use Swift Testing; UI tests use XCTest, because Swift Testing can't drive `XCUIApplication`.

- **Unit tests** (`Tests/SentinelTests`, `Tests/SentinelPulseTests`, `Tests/SentinelCompanionTests`) are SwiftPM test targets with `@testable import Sentinel`. `SentinelCompanionTests` is one target for both sides of the connection, as several suites run a device and a Mac against each other. They run on macOS and on the iOS simulator; iOS-only types are tested behind `#if os(iOS)`. Tests that touch shared state get a throwaway `UserDefaults` suite (`IsolatedUserDefaults`) or temp directory (`TemporaryDirectory`), because Swift Testing runs tests in parallel.
- **Integration tests** (`Example/Tests`, target `Sentinel_Tests`) run inside the iOS example app (`TEST_HOST`) for anything that needs an app: the Keychain, the sandboxed Documents directory, `UIApplication` swizzling, presenting Sentinel. The bundle doesn't link the `Sentinel` product; it reaches the host app's copy through `BUNDLE_LOADER`, so there is one `Sentinel.shared`. Every suite is nested in the `.serialized` `IntegrationTests` suite. The example app skips its own Sentinel setup while hosting these tests.
- **UI tests** (`Example/UITests`, target `Example-iOSUITests`) launch the example app with `-uiTesting` (shows an "Open Sentinel" button that sends a shake event, since XCUITest can't shake) and `-resetState` (wipes defaults and saved crashes). They find Sentinel views by the identifiers in `Core/Internal/AccessibilityIdentifier.swift`.
- **Companion app tests** (`SentinelCompanion/Tests`, target `SentinelCompanionAppTests` in `SentinelCompanion.xcodeproj`) cover the MCP server: the tools through the SDK's `InMemoryTransport`, HTTP parsing, and the server over real sockets on an ephemeral port. They run inside the app (`TEST_HOST`), which doesn't start its own server while hosting them, and reach a demo device through `@_spi(AgentTesting)` factories in `SentinelCompanionKit`, as `RemoteDevice` is internal.

Known bugs are pinned with `withKnownIssue` (Swift Testing) or `XCTExpectFailure` (XCTest), so the suites stay green and say when a bug gets fixed.

```bash
swift test
```

```bash
xcodebuild test -scheme Sentinel-Package -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

```bash
xcodebuild test -project Example/Sentinel.xcodeproj -scheme Example-iOS -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

If several runtimes have a simulator with the same name, pass its `id=` instead of `name=`.

## Architecture

**Entry point.** `Sentinel.shared.setup(with: Configuration)` takes a `Trigger`, a `SourceScreenProvider`, the app's `[Tool]` and `[PreferencesTool.Section]`. When the trigger fires, the source screen provider toggles presentation of a `SentinelTabBarView`. The tab layout is fixed in `Core/Internal/SentinelInternal.swift`: Device, Application, Tools (the configured tools), Preferences and Performance.

**Triggers.** `Triggers.shake` works by swizzling `UIApplication.motionEnded(_:with:)` and reposting it as a notification; `screenshot` and `notification(forName:)` wrap `NotificationTrigger`.

**Show touches.** On iOS, `Core/Internal/TouchVisualizer.swift` lazily swizzles `UIWindow.sendEvent(_:)` for the built-in Show touches toggle, and `createTabItems` puts that section in front of the app's preferences unless `Configuration.showsTouchesToggle` is `false`. Both public entry points call `restoreBuiltInPreferences(for:)` so a toggle left on reinstalls the hook at launch (restoring lazily would wait until Sentinel is first opened); a new entry point needs the call too.

**The `Tool` protocol differs per platform** because navigation differs: on iOS a tool provides `var content: any View`; on macOS it provides `func createContent(selection: Binding<String?>) -> any View`, where setting `selection` to `nil` navigates back. Every tool implements the right one behind `#if os(macOS)`. List-style tools are usually built from `ToolTable` + `ToolTableSection` + `ToolTableItem` (`navigation`, `toggle`, `customInfo`, `performance`, `custom`) instead of a bespoke view.

**One folder per tool.** Each directory in `Sentinel/Classes/` holds one tool (`Core` holds the framework itself); they compile into the single `Sentinel` SwiftPM target, so every tool ships with the `Sentinel` product, except the ones in their own product (below). Non-public types live in `Internal/` subfolders. Adding a tool means: a new folder, a section under "Available custom tools" in `README.md` and in the DocC `Setup` article, and registering it in the example app's `AppDelegate` if it should be showcased.

**`SentinelPulse` is a tool outside the `Sentinel` target (`MacConnectionTool` is the other, in `SentinelMacConnection/`).** It lives in the top-level `SentinelPulse/` folder as its own SwiftPM target and product, so only apps that use it compile and link [Pulse](https://github.com/kean/Pulse). Pulse is linked for iOS only through `condition: .when(platforms: [.iOS])`, because Pulse 5 has no embeddable macOS console. Pulse 5 is also why the package requires iOS 15 / macOS 13. The Pulse version range in `Package.swift` (`"4.0.0"..<"6.0.0"`) still constrains every app that adds the package, even one that uses only `Sentinel`, so it deliberately allows both Pulse 4 and 5. SwiftPM platforms apply to the whole package too, so allowing a new Pulse major can raise the minimum platforms for every Sentinel user; check Pulse's requirements and that `ConsoleView(store:)` and `closeButtonHidden()` still exist before widening the range.

**iOS-only code.** Guard it with `#if os(iOS)` inside the source files, as `ClearAppData` does. Don't exclude it in `Package.swift`: the manifest's `#if os(iOS)` is evaluated on the host when SwiftPM compiles it, so a manifest exclusion also drops the code from iOS builds made on a Mac. SwiftPM also can't restrict a resource to one platform, so iOS-only tools build their UI in code rather than in storyboards or XIBs.

**Resources.** `Sentinel/Assets` and `SupportingFiles/PrivacyInfo.xcprivacy` are declared in `Package.swift` (`resources`); declare new resources there.

## Sentinel Companion

`SentinelCompanion/` is a Mac app that shows a device's requests and log messages live and controls its API mocks. It's a thin shell around `SentinelCompanionView` from the `SentinelCompanionKit` product, and consumes the repository as a local package like the example apps. Devices connect through `MacConnectionTool` in the `SentinelMacConnection` product. What both sides speak (connection, crypto, messages) is in `SentinelRemote`, an internal target. Connections run over Network.framework with Bonjour (`_sentinel._tcp`), and the Simulator connects on localhost. Pairing and encryption use CryptoKit rather than TLS, because a TLS server can't pick a pre-shared key after the device says who it is. Producers don't know about the connection: they send to `SentinelEventFeed`, a `package` type in `Sentinel` that does nothing until the connection listens. `PulseForwarder` in `SentinelPulse` sends both the requests and the messages Pulse stores, and on the device `RemoteEventRecorder` keeps them in one list for a Mac that connects later. A change to what the two sides send raises `RemoteHandshake.protocolVersion`. Types shared across these targets are `package`, not `public`.

The app also runs an MCP server for AI agents (`SentinelCompanion/Sources/MCP`), only while sharing is All or Selected in the toolbar's Agent menu. `AgentServer` listens on 127.0.0.1 only, on the first free port of 47654-47663, with `NWListener`, parses HTTP/1.1 itself, checks the bearer token (kept in the Keychain), and hands each request to the [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk)'s `StatefulHTTPServerTransport`, one SDK `Server` per session; `AgentTools` defines the 14 tools. The SDK is a dependency of `SentinelCompanion.xcodeproj` only, never of `Package.swift`: it needs macOS 15 and Swift tools 6.2 (Xcode 26.2 or later), which would raise the requirements of every app that adds the package. So the app is macOS 15 and Swift 6 while `SentinelCompanionKit` stays macOS 13 and Swift 5 mode. Everything that touches device data is in the kit: `CompanionAgentAccess` (`Agent/`) is the only way to it, applies the sharing mode (`AgentAccessSettings`, sharing marks on `RemoteDevice`) and masks secrets (`AgentRedactor`), returning `Sendable` snapshots; the tools only call it. A new tool goes in `AgentTools.all` and reads data only through `CompanionAgentAccess`.

## Example apps

- `Example/iOSExample` is a SwiftUI `App` that keeps an `AppDelegate` through `UIApplicationDelegateAdaptor`; Sentinel is configured there.
- `Example/MacOSExample` is an AppKit storyboard app. Its product is named `Sentinel` but `PRODUCT_MODULE_NAME` is pinned to `Example_MacOS`, so the app module doesn't clash with the `Sentinel` framework it imports.

## Conventions

- Swift sources use 4-space indentation, the Xcode file header, `// MARK: -` sections and `///` doc comments on public API.
- Public API is documented in both `README.md` and the DocC catalog in `Sentinel/Documentation.docc`.
- The library version is the git tag; there is no version number in the sources.
