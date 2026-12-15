# Sentinel Companion: package split and new UI (design)

**Status:** agreed 2026-12-15. First of three plans for the Companion: this one, then app logs, then MCP. Written against `feature/mac-api-logger-poc` (`e6c780a`).

The Companion is a beta of an upcoming release, so breaking changes to its API and to how apps add it are fine.

## Why

- Every app that uses Sentinel compiles the Companion's code, whether or not it uses the Companion: about 1,450 lines of shared protocol on every platform, 525 lines of device side in every iOS app and 810 lines of Mac side in every macOS app. The logs and MCP work would make that worse.
- The Mac window is built around a device list and a `TabView` (Network, API Mocking, Device). It has no room for app logs, and it can't show requests next to the mocks that answer them.

## Goals

- An app that doesn't use the Companion compiles none of its code.
- One window, one device per session, built around a timeline of what the app did.
- Switching a mock on, or writing one from a request, takes a click or two and leaves the timeline in view.

Not goals: app logs (next plan), MCP (the plan after), exporting a session, keeping a session after the Companion quits, several devices at once.

## Package structure

| Target | Product | Contents | Depends on |
|---|---|---|---|
| `Sentinel` | yes, as today | The debug screen and tools, plus the event feed (below) and `RemoteNetworkEntry` | – |
| `SentinelRemote` | no | The protocol both sides speak: `RemoteConnection`, `RemoteCrypto`, `RemoteFrame`, `RemoteMessage`, `RemoteMock` and its conversion to `APIMock`, `RemoteBacklog`, `RemoteService` | `Sentinel` |
| `SentinelMacConnection` | **new** | The device side: `MacConnectionTool`, `MacConnectionView`, `DeviceSession`, `RemoteHandshake`, `MacConnectionStore`, `RemoteMockBridge`, `RemoteNetworkRecorder` | `SentinelRemote` |
| `SentinelCompanionKit` | **new** | The Mac side: `RemoteDeviceServer`, `RemoteDevice`, `RemotePairingKeyStore`, `RemoteAPIMockStore` and the UI below | `SentinelRemote` |
| `SentinelPulse` | yes, as today | Writes requests to the event feed in place of `RemoteNetworkRecorder` | `Sentinel`, Pulse |

`SentinelRemote` exists because the Companion app can link only products and both new products need the protocol. If SwiftPM turns out to need it as a product too, it becomes a product with a name that says it's internal, and nothing else changes.

### Event feed

A `package` type in `Sentinel`: a thread-safe sink that keeps nothing and starts with no listener.

- Producers check `isListening` before building an entry, so an app without the Companion pays one Boolean check per event. Today the producer is `PulseNetworkForwarder`; the logs plan adds more.
- `RemoteNetworkRecorder` (in `SentinelMacConnection`) starts listening when the Mac connection is switched on and stops when it's switched off. The backlog stays in the recorder, so the core keeps nothing in memory.
- `RemoteNetworkEntry` moves into `Sentinel`, because `SentinelPulse` builds it and must not depend on `SentinelMacConnection`.

### Access

- Types shared across targets become `package`: `APIMock`, `APIMockStore`, `APIMockStoring`, and the mock editor views that `SentinelCompanionKit` reuses.
- `SentinelCompanionKit` gives the Companion app plain `public` API. `@_spi(SentinelCompanion)` goes away.
- An app that wants the Companion adds the `SentinelMacConnection` product and registers `MacConnectionTool` after `import SentinelMacConnection`. The CHANGELOG records it as a breaking change.

### Tests and docs

- `Tests/SentinelTests/MacConnection/` moves to one new test target, `SentinelCompanionTests`, which imports all three new modules. One target, not one per module, because several suites drive both sides of a connection at once (`RemoteConnectionTests`, `RemoteMockSyncTests`). The timeline logic below is tested there too. `PulseNetworkForwarderTests` tests against the event feed.
- The example app adds the `SentinelMacConnection` product; its integration and UI tests otherwise stay as they are.
- README: the Mac connection gets its own setup section, like Pulse. DocC: the tool's documentation moves to a catalog in `SentinelMacConnection`. CLAUDE.md: the architecture section describes the new targets.

## The window

One `Window` scene (not a `WindowGroup`), in one of two states.

### Connect view

Shown at launch and from "Switch device…".

- Lists the devices that connected since launch. Devices connect to the Mac, never the other way round, so there's nothing to "connect" from here: one asking to pair shows its code with **Deny** and **Allow**; one that's connected has **Open**; one that dropped is dimmed and still has **Open**, which shows what it sent before.
- Shows how to switch the connection on in the app, and the listening status, including today's warning when port 47653 is taken and the Simulator can't connect.
- Opens the first device that connects after launch on its own. **Allow** opens the device it allowed.

### Session view

**Toolbar**, left to right:

- **Device menu** (`● MyApp · iPhone 15 ▾`): app, version, bundle ID, system version; "Switch device…". No "Disconnect": the device reconnects on its own, so the connection is switched off on the device. When another device asks to connect during a session, the menu says how many are waiting; they're handled in the connect view.
- **Pause**: the timeline stops changing; new entries wait and the list shows "↓ 3 new". Resuming adds them.
- **Search**: free text over URL, method and status code.
- **Quick filters**: *Errors* (status 400 and up, or a failed request), *Mocked*, *Host ▾* (hosts seen in this session). They combine with the search.
- **Clear**.
- **Mocks (2) ▾**: a popover with the main mocking switch and a checklist of mocks; a checkmark switches one on or off. "New mock…" and each row's edit button open the side panel. The badge counts the mocks that are on.

**Timeline**: a `Table`, oldest first, that follows the newest entry unless the timeline is paused or a row is selected. (SwiftUI's `Table` doesn't say when the user scrolled, so selection stands in for "I'm reading this".) Columns: time, status (coloured; ⋯ while in flight), method, URL with a MOCK badge. Rows are a `TimelineItem` enum that has only `.request` in this plan; the logs plan adds `.log` and the All / Network / Logs scope control. The dropped-entries notice stays above the list.

**Inspector**, for the selected request:

- Header: method, path, status, duration, MOCK badge.
- **Request / Response / Timing** tabs; Request and Response have **Headers / Body / Raw**.
- **Body**: a body that parses as JSON (and is under 512 KB, whole) shows as a tree that expands and collapses, otherwise as formatted text. **Raw**: the text as sent, searchable with ⌘F through the text view's find bar. A note when the body was cut off at `RemoteNetworkEntry.maximumBodySize`.
- **Copy as cURL** and **Mock this response**.

**Mock side panel**: slides in on the right and narrows the timeline and inspector. It's `APIMockEditorView`, so the editor works the same as on the device. "Mock this response" fills in the method, URL, status, headers and body from the request. Saving sends `RemoteMockCommand.save`; deleting sends `.delete`.

### Disconnects

The timeline stays with a banner ("Disconnected: <reason>. Waiting for it to come back."). When the same device reconnects, the session carries on with the same timeline. Mock controls are disabled while the device is away.

## Logic and tests

The views stay thin. The logic is in plain types in `SentinelCompanionKit`, with Swift Testing unit tests:

- `TimelineFilter`: search text, the quick filters and the host list.
- `TimelineBuffer`: the entries, replacing a started request with its finished one, the pause queue.
- `CurlCommand`: a request as a `curl` command, with quoting.

There's no UI test target for the Companion app, and this plan doesn't add one. The views are checked by running the Companion against the iOS example app in the Simulator.

## Order of work

1. Add the event feed and move `RemoteNetworkEntry` into `Sentinel`; point `SentinelPulse` at the feed.
2. Split the targets and move the files and tests, with no behaviour change. All suites and the three builds in CLAUDE.md pass.
3. Build the timeline logic (`TimelineBuffer`, `TimelineFilter`, `CurlCommand`) test-first.
4. Build the connect view and the session view, then the inspector, then the mocks popover and side panel.
5. Update the README, DocC, CHANGELOG and CLAUDE.md.
