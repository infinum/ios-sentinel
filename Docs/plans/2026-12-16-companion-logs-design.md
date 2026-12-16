# Sentinel Companion: app logs

**Status:** agreed 2026-12-16. Second of three plans for the Companion: the UI rework (`2026-12-15-companion-ui-design.md`, done), this one, then MCP. Written against `feature/mac-api-logger-poc` (`18cc917`).

## Why

Sentinel Companion shows a device's requests, but not what the app logs around them. Apps that use `SentinelPulse` already log messages to Pulse (`LoggerStore.shared.storeMessage(...)`), and those messages only show in Pulse's console on the device.

## Goal

The messages an app stores in Pulse show up live in a Logs view in Sentinel Companion, next to the Network view, with a level filter, search and a detail pane.

Not goals: logs from Apple's `Logger`/`os_log`, `print` or `NSLog` output, a Sentinel logging function, a label filter, linking a message to a request, sending logs in batches, MCP (the next plan).

## How messages reach the Mac

Logs take the same path as requests: Pulse's store, the event feed, the device's recorder, the connection, the Mac.

### The message

`RemoteLogMessage` is a new `package` struct in `Sentinel/Classes/Core/Internal`, next to `RemoteNetworkEntry`, and `Codable`, `Equatable` and `Sendable` like it.

| Field | Type | Notes |
|---|---|---|
| `id` | `UUID` | Made when the message is converted; Pulse's event has none. |
| `createdAt` | `Date` | |
| `level` | `Level` | `trace`, `debug`, `info`, `notice`, `warning`, `error`, `critical` (Pulse's seven), `Comparable` in that order. |
| `label` | `String` | Pulse's category. |
| `text` | `String` | Cut off at `maximumTextLength` (64 KB of UTF-8, at a character boundary). |
| `isTruncated` | `Bool` | |
| `metadata` | `[String: String]` | Empty when Pulse has none. |
| `file`, `function` | `String` | `file` is the file name, not the whole path. |
| `line` | `Int` | |

It has `approximateSize` like `RemoteNetworkEntry`, which the recorder uses for its cap.

`SentinelEvent` gets a second case, `logMessage(RemoteLogMessage)`.

### Pulse

`PulseNetworkForwarder` is renamed `PulseForwarder`. Besides requests, it turns `LoggerStore.Event.messageStored` into a `RemoteLogMessage` and sends it to the feed. As for requests, it checks `feed.isListening` before building anything, so an app with the connection switched off pays one Boolean check per message.

Only `storeMessage` sends `messageStored`; Pulse's network logging sends its own events, so request rows don't show up as messages too. The Pulse version range allows Pulse 4 and 5, so the plan checks that `MessageCreated` has the same fields in Pulse 4.

### The device's recorder

`RemoteNetworkRecorder` is renamed `RemoteEventRecorder`. It keeps requests and messages in one list, in the order they were recorded, under the size cap it already has (oldest dropped first). A Mac that connects after the switch went on gets that list, then everything live.

### The connection

- `RemoteMessage` gets `logMessage(RemoteLogMessage)`, which can be left out when the connection falls behind, like `networkEntry`.
- `droppedNetworkEntries(Int)` becomes `droppedEvents(Int)`, counting both kinds. The Mac's notice reads "N requests and messages were left out because the connection fell behind."
- `RemoteHandshake.protocolVersion` goes from 1 to 2, so a Companion and a device built from different versions say one needs updating instead of misreading each other.

## The Mac side

### What the device keeps

- `TimelineBuffer` becomes a generic `LiveBuffer<Item: Identifiable>`: the pause queue, replacing an item in place, and the cap. The timeline is a `LiveBuffer<TimelineItem>` capped at 2,000, as now.
- `RemoteDevice` gets `@Published private(set) var logs: LiveBuffer<RemoteLogMessage>`, capped at 5,000, as logs come faster than requests.
- `setPaused` pauses both buffers. `clearTimeline()` empties requests and hosts as now; a new `clearLogs()` empties the logs and, like `clearTimeline()`, resets the shared "left out" count (`droppedEventCount`).
- `TimelineItem` keeps only `.request`: logs don't share the timeline, so the UI plan's `.log` case and All / Network / Logs scope are dropped.

### Switching views

A Network | Logs segmented control in the toolbar, also on ⌘1 and ⌘2. `SessionView` keeps the device menu, the Mocks popover, Pause and the banners, and shows `NetworkView` (the current timeline, filters, inspector and mock panel, moved out of `SessionView`) or `LogsView`. Each view's search, filters, selection and divider position are `@State` in `SessionView` and passed down as bindings, so switching views doesn't reset them.

The toolbar shows the shown view's search and filters. Pause pauses the device's stream, so both views. The "↓ N new" bar counts what the shown view has waiting. Clear empties the shown view.

### The Logs view

- **Table**, oldest first, following the newest message under the Network view's rule (not paused, and no visible row selected), with the same table scroller. Columns: time (with milliseconds), level, label, message (one line, cut off at the end).
- **Level tag**: a small coloured capsule. Grey for trace and debug, blue for info and notice, orange for warning, red for error and critical.
- **Filters**: search over the text and the label; a level menu with All Levels, Debug and Up, Info and Up, Warning and Up, Error and Up. "No messages match the filters." when they hide everything.
- **Detail pane**, the same `ResizableSplit` at 50/50: a header with the level, the label, the time with milliseconds and `file:line in function`; the whole text in a `ReadOnlyTextView` with the find bar, plus a Copy button; the metadata as a key/value list sorted by key, when there is any; a note when the text was cut off. With nothing selected: "Select a message.", or "Messages the app logs show up here." when there are none.

## Logic and tests

The views stay thin. Swift Testing unit tests in `SentinelCompanionTests` and `SentinelPulseTests`:

- `RemoteLogMessage` from a Pulse `messageStored` event: fields, the file name, metadata, a long text cut at a character boundary.
- `PulseForwarder`: builds nothing while nobody listens; forwards messages and requests while someone does.
- The recorder: requests and messages in one list, in order, under the cap.
- A message making the full trip from device to Mac over a paired connection, and the dropped count covering both kinds.
- `LiveBuffer` (the current `TimelineBuffer` tests, made generic).
- `LogFilter`: each level threshold, search over text and label, both together.
- `RemoteDevice`: recording messages; `clearLogs()` leaves requests, `clearTimeline()` leaves messages; pause holds both.

## Docs

README and the DocC `Setup` article: the Mac connection section says the messages the app stores in Pulse show up in a Logs view. CHANGELOG: an entry under Unreleased. CLAUDE.md: the Sentinel Companion section mentions `PulseForwarder` sending messages too.

## Order

1. `RemoteLogMessage`, the feed event and the Pulse conversion, test-first.
2. The recorder and the connection message, with the protocol version.
3. `LiveBuffer`, `LogFilter` and `RemoteDevice`'s logs, test-first.
4. Split `SessionView` into the switcher, `NetworkView` and `LogsView`.
5. The Logs table, filters and detail pane.
6. A button in the example app that stores a Pulse message at each level (today it logs two only at launch, before the connection can be on), a check by hand against it, then the docs.
