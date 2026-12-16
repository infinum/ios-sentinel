# Sentinel Companion: MCP server for AI agents

**Status:** agreed 2026-12-16. Third of three plans for the Companion: the UI rework (`2026-12-15-companion-ui-design.md`, done), app logs (`2026-12-16-companion-logs-design.md`, done), then this one. Written against `feature/mac-api-logger-poc` (`55c9cd9`).

## Why

When something goes wrong in an app, the requests and log messages Sentinel Companion captures are what a developer reads to find out why. AI coding agents (Claude Code, Cursor and the like) can't see them, so the developer copies them over by hand. Through MCP, an agent can read the traffic itself and set up API mocks to reproduce a case.

The traffic holds secrets (auth headers, tokens, passwords in bodies), so what the agent sees is the developer's choice: nothing, everything, or the entries they pick, with secrets masked in any case.

## Goal

Sentinel Companion runs an MCP server on localhost, off until switched on and protected by a token. Through it, an agent reads the open device's captured requests and log messages and manages its API mocks. A toolbar control picks what is shared: nothing, everything, or selected entries. Secrets are masked in everything the agent receives, and request bodies are sent only when the agent asks for one.

Not goals: waiting for new traffic or live notifications to the agent; pausing, resuming or clearing from the agent; choosing the device from the agent; several devices at once; MCP over stdio; redacting the Companion's own window; redaction on the device; remote (non-localhost) access; sharing marks that survive Clear or a restart; MCP prompts and resources (tools only).

## Where things live

### The Sentinel package doesn't change

`Package.swift` keeps its platforms (iOS 15, macOS 13) and its dependencies. Apps that use Sentinel compile and link nothing new.

### The MCP SDK, in the Companion app only

The server uses the official MCP Swift SDK, `modelcontextprotocol/swift-sdk`, `.upToNextMajor(from: "1.0.0")`. The SDK requires macOS 15 / iOS 18 and Swift 6.2.3 (Xcode 26.2+), so it can't be a dependency of the Sentinel package: every app using Sentinel would need iOS 18. It is added to `SentinelCompanion.xcodeproj` only, and the Companion app's deployment target goes from macOS 13 to macOS 15.

The SDK's HTTP server transports don't open sockets: the host reads each HTTP request, passes it to the transport's `handleRequest(_:)` and writes back the response. The Companion does that with Network.framework, which it already uses for devices.

New folder `SentinelCompanion/Sources/MCP/`:

- `AgentServer` owns the SDK's `Server` and a `StatefulHTTPServerTransport` (one `Server` per session, which every client that starts with `initialize` uses). It listens with an `NWListener` on `127.0.0.1` only, on port 47654, or the next free port if that one is taken. It reads HTTP/1.1 requests, checks `Authorization: Bearer <token>` with a constant-time comparison and answers 401 without touching the MCP layer when the token is wrong or missing, hands good requests to the transport and writes back the response, including streamed bodies.
- `AgentTools` registers the tools below and turns their arguments into calls on `CompanionAgentAccess`. It holds no state of its own.

### SentinelCompanionKit: a small public API for the app

The kit stays on macOS 13. The app reaches device state only through new public types; `RemoteDevice` and the rest stay internal.

- `CompanionAgentAccess` (`@MainActor`) is the facade the tools call. It always works on the device open in the window, returns `Sendable` snapshot types (requests, request bodies, log messages, mocks, device summary), applies the sharing mode and redaction before returning anything, and runs mock changes through the same commands the Companion's UI uses.
- `AgentRedactor` masks secrets (rules below). Every snapshot passes through it; there is no path out of the kit that skips it.
- `AgentAccessSettings` holds the sharing mode (`UserDefaults`), the token (32 random bytes, base64url, in the Keychain like the pairing keys, behind the same kind of key store so tests can replace it) and the redaction rules (`UserDefaults`).
- `SentinelCompanionView` takes the settings and access objects from the app, so the toolbar control and the share column can show and change them.

## Sharing

### Modes

The session toolbar gets an **Agent** menu:

| Mode | What the agent gets |
|---|---|
| **Off** (default) | Nothing. The server isn't listening. |
| **All** | Every captured request and log message. |
| **Selected** | Only the requests and log messages marked as shared. New entries are never shared until marked. |

In All and Selected the server listens, and `get_device` and the mock tools work; marks limit only captured traffic. The menu also shows the server's state (listening on port N, or the error) and opens the settings pane.

Switching to Off stops the listener and ends open sessions. When the server can't start (no free port), the menu shows the error and the mode goes back to Off.

### Marking entries

In Selected mode, the Network and Logs tables show a narrow share column with a checkbox per row. The rows' context menu has *Share with Agent* and *Stop Sharing*, which apply to every selected row, and *Share All Visible*, which shares the rows the current filters show.

A mark lives as long as its entry: Clear, the cap trimming the entry and switching device drop it. Marks are kept in `RemoteDevice` as sets of IDs, one for requests and one for log messages.

When the agent asks for an entry it can't see, the answer is "Request <id> isn't shared." whether the entry exists or not.

### Settings pane

A `Settings` scene (⌘,) gets an **Agent Access** pane:

- the server's state, the URL (`http://127.0.0.1:<port>/mcp`) and the token, with Copy and Regenerate (regenerating cuts off clients using the old one);
- a copyable setup command: `claude mcp add --transport http sentinel http://127.0.0.1:<port>/mcp --header "Authorization: Bearer <token>"`;
- the redaction rules: two editable lists (header names; body, query and metadata keys) with Reset to Defaults, and a note that log message text is only filtered for `key=value` and `"key": "value"` pairs.

## Tools

Every tool works on the device open in the Companion's window. IDs are the UUIDs the Companion uses. Lists are newest first, take `limit` (default 50, at most 200) and say how many more entries match. Everything returned is redacted.

### Device

- `get_device`: app name, version and build; device model and OS; connected or not; captured request and message counts; how many events were left out; whether the view is paused; whether API mocking is on.

### Requests

- `list_requests`: per request the ID, time, method, URL, status or error, duration, response size and the name of the mock that answered, if any. Filters: `method`, `host`, `path_contains`, `status` (a code or a range such as `400-499`), `errors_only`, `mocked_only`, `search` (method and URL only, never bodies) and `since` (an ISO 8601 time, or the ID of a request to start after).
- `get_request(id)`: request and response headers, timing, sizes, content types, error and a cURL command without the body. No bodies.
- `get_request_body(id, part, max_bytes)`: one body per call, `part` being `request` or `response`. Text and JSON come as text, JSON pretty-printed; a binary body comes as a note such as "image/png, 48 KB". Cut off at `max_bytes`, 16 KB by default and at most 1 MB (the device's own limit), with a note when cut. The tool's description asks the agent to fetch a body only when headers and status aren't enough.

### Log messages

- `list_log_messages`: per message the ID, time, level, label and the first 300 characters of the text. Filters: `min_level` (`trace` to `critical`), `label`, `search` (text and label) and `since`.
- `get_log_message(id)`: the whole text (cut off at 64 KB on the device), the metadata and the file, line and function.

### Mocks

- `list_mocks`: per mock the ID, name, group, on or off, method, URL pattern, response (status or network error), delay and whether it can be edited (mocks defined in the app's code can only be switched on or off); and whether mocking is on overall.
- `get_mock(id)`: everything, including the response headers and body.
- `create_mock`: name, method, URL pattern (wildcard or regex), either a status with headers and body or a network error, delay, and whether it starts on (default on).
- `create_mock_from_request(request_id, …)`: starts from a captured response, like *Mock This Response*, with any field overridden. The mock's body is the device's full response body, so the agent doesn't fetch it first. The request must be shared.
- `update_mock(id, …)`: changes only the fields given. A field still holding the redaction marker keeps its current value, so an agent can't overwrite a real secret with the mask.
- `set_mock_enabled(id, enabled)`, `set_mocking_enabled(enabled)`, `delete_mock(id)` (editable mocks only).

Mock changes go to the device as the UI's do, so the device validates them and the agent gets the device's error when one is refused.

## Redaction

### Rules

- Header names (default): `Authorization`, `Proxy-Authorization`, `Cookie`, `Set-Cookie`, `X-API-Key`, `X-Auth-Token`. They match without regard to case or surrounding whitespace.
- Keys (default): `password`, `passwd`, `secret`, `token`, `access_token`, `refresh_token`, `id_token`, `auth_token`, `client_secret`, `private_key`, `api_key`, `apikey`, `pin`, `otp`, `cvv`, `cvc`, `ssn`.

### Matching

- **Normalisation.** Keys are compared after normalising both the rule and the key: lowercased, without `_`, `-` or whitespace (in query strings and form bodies the key is percent-decoded first, with `+` as a space). So `access_token` matches `accessToken`, `ACCESS-TOKEN`, `access__token` and `Access Token`.
- **Suffix rule.** A rule of 5 characters or more after normalising also matches keys that *end* with it: `token` matches `sessionToken`, `bearerToken`, `csrfToken` and `x-refresh-token`; `secret` matches `apiSecret`; `password` matches `newPassword`; `private_key` matches `rsaPrivateKey`. It doesn't match `tokenizer` or `tokens`. Shorter rules (`pin`, `otp`, `cvv`, `cvc`, `ssn`) match only the whole key, so `spin` and `shopping` are left alone. Known false positives are accepted: `pageToken`, `nextPageToken`, `isSecret`, `forgotPassword`.
- **Headers.** A listed header, or one named like a key (`X-Refresh-Token`, `X-CSRF-Token`), is masked whole. `Authorization` and `Proxy-Authorization` keep their scheme. Every other header's value is masked as a URL if it is one (`Location`, `Referer`), otherwise as text.
- **URLs.** The password in `scheme://user:password@host`, and the values of matching items in the query and in the fragment (`#access_token=…`, or a route's own query `#/cb?token=…`). Items are split on `&`, so a value runs to the next `&` (`?token=a;b,c` is masked whole). A key matches if it or any part in brackets does (`user[password]`, `token[]`).
- **Bodies.** Valid JSON: by key at any depth, and every string value as text. A form body (no whitespace, contains `=`, doesn't start like JSON): as URL items. Anything else, including JSON the device cut off: as text.
- **Log metadata.** By key; other values as text.
- **Text** (log messages, error descriptions, cut-off bodies, JSON string values). It covers:
  - URLs, masked as above, so their values also run to `&`;
  - XML elements named by a key, e.g. `<password>…</password>`, and the first line of a multipart part whose `name="…"` is a key;
  - a key or header name, then `=`, `:` or `=>` (not `==` or `::`), with whitespace and newlines allowed around them. The key may be quoted, escaped-quoted or have brackets after it. The value is masked when it is:
    - a double-quoted string (escapes allowed), an escaped one (`\"…\"`) or a single-quoted one, inside the quotes, to the end of the text if the closing quote was cut off;
    - an object or array, up to its balancing bracket (strings skipped), or to the end of the text if cut off;
    - Swift's `Optional("…")`, inside the quotes;
    - a bare word, up to whitespace or `& , ; " ' ) ] }`, which covers numbers, `true`, `false` and `null`;
    - for a header name with an unquoted value, the rest of the line (`Cookie: a=1; session=…`).

  Text matching is linear in the input's length (possessive quantifiers, one pass per pattern; a megabyte takes well under a second).

### Not handled

- A secret without a key: a bare JWT or a token pasted into a sentence.
- Keys in text written with characters other than letters, digits, `_` and `-` (a rule like `a.b`), or keys in non-Latin punctuation, such as a full-width colon.
- A quote inside a quoted value it doesn't escape (`password='it's'` masks `it`), and double-escaped quotes inside escaped JSON.
- A key followed by an empty line and then another pair: `token:` at the end of a line masks the first word of the next line, and a secret there stays visible.
- A bare value in text that isn't a URL still ends at `,` or `;` (`token=a;b` leaks `;b`); in URLs and form bodies a value ends only at `&`, so `a=1;token=x` hides `token=x` inside `a`'s value.
- Multipart values beyond their first line.

Redaction can't be switched off; an empty list is the closest to that. It applies to every result: headers, URLs, cURL commands, bodies, metadata, message text and mocks.

### Mask

A value becomes `•••• (redacted, 412 characters)`. For `Authorization` and `Proxy-Authorization` the scheme stays: `Bearer •••• (redacted, 412 characters)`. In JSON the masked value is a string, so the body stays valid JSON; a body that isn't valid JSON is redacted as text, like log messages.

## Errors

Tool failures are `isError` results with a sentence the agent can act on; only bad arguments are JSON-RPC errors (`invalidParams`, naming the argument).

| Case | Result |
|---|---|
| No device open | "No device is open in Sentinel Companion." |
| Device disconnected | Reads work on what was captured and say "disconnected"; mock changes fail with "The device is disconnected." |
| Entry not shared, or no such entry | "Request <id> isn't shared." / "Log message <id> isn't shared." |
| Mock defined in code | "This mock is defined in the app's code and can only be switched on or off." |
| Device refuses a mock | The device's message, e.g. an invalid regex or a body that isn't JSON. |

## Tests

- **SentinelCompanionKit** (Swift Testing, `swift test`):
  - redaction: header and key matching, normalisation and the suffix rule, nested JSON, query items and fragments, form bodies, metadata, the text forms above, the mask's format, JSON staying valid, invalid and cut-off JSON, and a megabyte of adversarial input redacting in well under a second;
  - sharing: what each mode reveals, marks dropped on Clear, on the cap and on switching device, *Share All Visible* following the filters, "isn't shared" for missing and unshared entries alike;
  - the facade: filters, order, limits and the "more" count, no bodies outside `get_request_body`, binary bodies, cut-off bodies, the error cases;
  - mock changes: drafts from arguments, code-defined mocks read-only, the redaction marker keeping the old value;
  - settings: mode and rules saved, Reset to Defaults, the token's length and randomness, the token in a stand-in key store.
- **Companion app**: a new unit test target runs every tool end to end through the SDK's `InMemoryTransport` against a fake device, and tests the HTTP layer (token required, 401 on a wrong token, requests handed to the transport).
- **By hand**: `claude mcp add …` in Claude Code; switch Off, All and Selected; mark and unmark rows and see the agent's view follow; create a mock through the agent and see the device use it; check secrets are masked.
- **Builds**: `swift test` count up; the Companion, both example apps and the iOS package build; `Package.swift` and `Package.resolved` unchanged.

## Docs

- `README.md` and the DocC catalog: a "Sentinel Companion and AI agents" section with the modes, the token, the redaction rules, the tools and the Claude Code setup command.
- `CHANGELOG.md` (`[Unreleased]`): the MCP server, and that the Companion requires macOS 15.
- `CLAUDE.md`: the MCP SDK is a dependency of the Companion project only and must never be added to `Package.swift`; the Companion builds with Xcode 26.2 or later.

## Risks

- The SDK's 1.0.0 is new (released 2026-12-16); its HTTP server API may change in minor versions. Pin to `upToNextMajor` and keep the HTTP glue in one file.
- The SDK compiles in Swift 6 language mode with strict concurrency; the tools cross from its concurrent handlers to the `@MainActor` facade, which only returns `Sendable` snapshots.
- Raising the Companion to macOS 15 drops Macs that can't run it; the Companion is a developer tool, and Xcode 26 itself needs macOS 15.
- Redaction is by name; a secret under an unusual name, or in free text, isn't caught. The settings pane says so, and Selected mode is the way to share only what's been looked at.
