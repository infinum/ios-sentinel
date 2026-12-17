# Sentinel

<p align="center">
    <img src="Resources/ic-sentinel.svg" width="300" max-width="50%" alt="Sentinel"/>
</p>

![CI](https://github.com/infinum/ios-sentinel/actions/workflows/ci.yml/badge.svg)
[![Version](https://img.shields.io/github/v/tag/infinum/ios-sentinel?label=version&style=flat)](https://github.com/infinum/ios-sentinel/releases)
[![License](https://img.shields.io/github/license/infinum/ios-sentinel?style=flat)](LICENSE)

## Description

**Sentinel** is a simple library that gives developers the possibility to configure one entry point for every debug tool. The idea of **Sentinel** is to give the ability to developers to configure a screen with multiple debug tools which are available via some event (e.g. shake, notification).

**Sentinel** supports **iOS**, and **MacOS**. There are some differences which will be mentioned in the following sections.

**Sentinel** has a tab bar that contains five screens. Three of those aren't configurable, and two of them are. The first screen is the **Device** screen which allows the user to look into the device-specific information: the model, whether it is a simulator, the screen, the locale and the accessibility settings. The second screen is the **Application** screen which allows the user to look into the application-specific information: the runtime details, such as the app language and how the app was distributed, and the <i>info.plist</i>. Both screens have a share button which shares the device and application information together as plain text, and a row can be copied with a long press (a right-click on MacOS). The values are read when Sentinel opens, so the shared text matches the screen. The shared text includes the device name, the vendor identifier (`identifierForVendor`) and the app's sandbox path, so check it before posting it somewhere public. The third, the first configurable screen, is the **Tools** screen. **Tools** screen allows you to add as many `Tool` objects as your heart desires which can be used by the user to find out some specific information. The fourth, last configurable screen, is the **Preferences** screen. **Preferences** screen allows you to add options that allow or deny some activity inside the app. **Preferences** tab can also be used as a feature control entry point, the user will be able to enable or disable the features by pressing the option button. Last, but not the least, is the **Performance** screen which contains performance-specific information. Later on, we'll explain how you can configure those screens.

**Sentinel** contains a few custom tools which can be used. You can find out more about it in the [Usage](#usage) section.

This library supports **Swift**, and **SwiftUI**.

**Note: For Objective-C support, please use 1.2.2 version**

## Table of contents

* [Requirements](#requirements)
* [Getting started](#getting-started)
* [Usage](#usage)
* [Contributing](#contributing)
* [License](#license)
* [Credits](#credits)

## Requirements

* iOS 15 and above
* MacOS 13 and above
* Xcode 16 and above

## Getting started

### Installation

#### Swift Package Manager

*Sentinel* is distributed through Swift Package Manager. Add it to the dependencies in your `Package.swift` file:

```swift
dependencies: [
    .package(url: "https://github.com/infinum/ios-sentinel.git", from: "3.0.0")
]
```

or add `https://github.com/infinum/ios-sentinel.git` in Xcode under *File › Add Package Dependencies…*. All of the tools are part of the `Sentinel` product, except `PulseTool`, which is in the `SentinelPulse` product, and `MacConnectionTool`, which is in the `SentinelMacConnection` product.

CocoaPods is no longer supported; the last version published to CocoaPods is 2.3.0. See the [changelog](CHANGELOG.md) for what changed in 3.0.0 and in earlier versions.

## Usage

`Sentinel` is the main class used to set up the *Sentinel* which will be used in the application. `Sentinel` has a main View which is called `SentinelTabBarView`. The main View can be accessed in two different ways:

- by using the `setup(with:)` method on the `Sentinel` class, and providing a `Configuration` object. The `setup:` can be called in the `AppDelegate` method `application(_:didFinishLaunchingWithOptions:)`. *Sentinel* will be shown based on the *Trigger* which is specified in the `Configuration` object.

- by using the `createSentinelView(with:)` and providing the `Configuration` object. The method will return the `SentinelTabBarView` which can be shown in whichever way possible.

```swift
var optionSwitchItems: [PreferencesTool.Section] {
    [
        PreferencesTool.Section(
            title: "UserDefaults flags",
            items: [
                ToggleToolItem(
                    title: "Analytics",
                    userDefaults: .standard,
                    userDefaultsKey: "com.infinum.sentinel.optionSwitch.analytics"
                ),
                ToggleToolItem(
                    title: "Crashlytics",
                    setter: { AppSwitches.crashlyticsEnabled = $0 },
                    getter: { AppSwitches.crashlyticsEnabled }
                ),
                ToggleToolItem(
                    title: "Logging",
                    userDefaults: .standard,
                    userDefaultsKey: "com.infinum.sentinel.optionSwitch.logging"
                )
            ]
        )
    ]
 }

 var colorChangeTool: Tool {
    ToolTable(
        name: "Color Change Tool",
        sections: [
            ToolTableSection(
                title: "Color change", 
                items: [ToolTableItem.custom(ColorChangeToolTableItem())]
            )
        ]
    )
}

 var baseUrlTool: Tool {
    TextEditingTool(
        name: "Base URL",
        setter: { AppUrl.baseURL = $0 },
        getter: { AppUrl.baseURL },
        userDefaults: .standard,
        userDefaultsKey: "base_url_user_defaults_key"
    )
}

let configuration = Sentinel.Configuration(
    trigger: Triggers.shake,
    tools: [
        UserDefaultsTool(),
        baseUrlTool,
        colorChangeTool
    ],
    preferences: optionSwitchItems
)

Sentinel.shared.setup(with: configuration)
```

### Configuration

To configure the `Sentinel` object, the `Configuration` object is introduced. `Configuration` contains multiple objects which define general *Sentinel* behaviour. The inputs which this object needs are; `trigger`, `sourceScreenProvider`, `tools`, `preferences` and, on iOS, `showsTouchesToggle` (see [Preferences](#preferences)).

#### Trigger

The `trigger` object is a type of `Trigger` which defines on which event the *Sentinel* will be triggered. Currently, three types are supported on iOS; `ShakeTrigger`, `ScreenshotTrigger`, `NotificationTrigger`. On MacOS only the `NotificationTrigger` is available. New triggers can be added as well, just by conforming to the `Trigger` protocol. Currently, available triggers can be accessed from the `Triggers` class by using its designated static properties like `shake`, `screenshot` or `notification(forName:)`.

In case there's a need for another `Trigger`, take a look at the currently implemented ones to gain some information on how it should be done.

*Note: if the `Trigger` object hasn't been specified when using the `setup(with:)` method, Sentinel will **never** be shown!*

```swift
/// Defines interaction with trigger.
public protocol Trigger {

    /// Subscribes to the triggering event.
    ///
    /// - Parameter events: The block which will be called when notification arrives.
    func subscribe(on events: @escaping () -> ())
}
```

#### SourceScreenProvider

The `sourceScreenProvider` object is of type `SourceScreenProvider` which shows the *Sentinel* main View. Currently, one type is supported, `default`, and the initializer will default to it.

On iOS the `SourceScreenProvider.default` finds the current top ViewController, and presents *Sentinel* on top of it.

On MacOS the `SourceScreenProvider.default` finds the current top window, and presents a new modal Window on top of it.

#### Tool

The `tools` object is an array of `Tool` objects. `Tool` objects represent tools which will be available from *Sentinel*. There are multiple tools already supported by the library based on the platform, but custom tools can be created and added to the *Sentinel*.

#### Preferences

Last, but not the least, is the `preferences` object which is an array of `PreferencesTool.Section` objects. `PreferencesTool.Section` is used to allow the user to create sections of editable options. Each section consists of `PreferenceItem` objects.

```swift
public protocol PreferenceItem: Identifiable, Equatable {
    associatedtype T

    /// Name of the item
    var name: String { get }

    /// Description of the item
    var description: String? { get }

    /// This function is called when value is changed.
    ///
    /// It should be used to change the current variable value.
    var setter: (T) -> () { get }

    /// This function is called when value needs to be read.
    ///
    /// It should be used to provide the current variable value.
    var getter: () -> T { get }

    /// Array of validators used to define validation rules..
    var validators: [AnyPreferenceValidator<T>] { get }

    /// Default storage used for storing information if the key is provided.
    var userDefaults: UserDefaults { get }

    /// Defines key for storing information.
    ///
    /// If the value is not provided, the information won't be stored.
    var userDefaultsKey: String? { get }
}
```

**PreferenceItem** is a protocol which defines which properties are mandatory for a preference object. It provides a `setter`, and a `getter` so Sentinel can know how to store new values or fetch existing ones. There is an optional `userDefaultsKey` parameter which is used if the value should be stored in the `UserDefaults`.

`PreferenceItem` also supports validators. You can create your own validator by conforming to the `PreferenceValidator`.
```swift
///
/// Defines validator behavior for preference items.
///
public protocol PreferenceValidator<T> {
    associatedtype T

    ///
    /// Defines custom message which will be shown instead
    /// of default validator message.
    ///
    /// - Returns: Custom validation message.
    ///
    var validationMessage: String? { get }

    ///
    /// Validates the provided value and returns `true`
    /// if value is valid for the provided validator.
    ///
    /// - Parameter value: Value to be validated.
    /// - Returns: `true` if value is valid, `false` otherwise.
    ///
    func validate(value: T) -> Bool
}
```
There are two validators already created; `PreferenceCountValidator`, and `PreferenceValueValidator`.
When creating a `PreferenceItem`, you will need to wrap them in the `AnyPreferenceValidator` struct so that it is type agnostic.

There is a couple of supported `PreferenceItem` objects:
- **ToggleToolItem** - toggleable view
- **PreferencesTextItem** - view with a text field
- **PreferencesIntItem** - view witha a text field which only accepts Int when saving
- **PreferencesFloatItem** - view witha a text field which only accepts Float when saving
- **PreferencesDoubleItem** - view witha a text field which only accepts Double when saving
- **PreferencesPickerItem** - view witha a picker view

e.g. The app supports Analitycs and you can add an `PreferencesTool.Section` which will be shown on the `Preferences` screen and the user can turn it off if he doesn't want it.

```swift
PreferencesTool.Section(
    title: "UserDefaults flags",
    items: [
        ToggleToolItem(
            title: "Analytics",
            userDefaults: .standard,
            userDefaultsKey: "com.infinum.sentinel.optionSwitch.analytics"
        )
    ]
)
```

On iOS, Sentinel adds a **Sentinel** section in front of your own sections. It contains the **Show touches** toggle, which draws a circle under every finger so screen recordings show where the tester tapped. The toggle is off by default and needs no code in your app. To leave the section out, pass `showsTouchesToggle: false` to `Configuration`; Sentinel then never installs the touch hook, even if the toggle was left on in an earlier build. It stays on across launches: after a relaunch it takes effect once `Sentinel.shared.setup(with:)` runs or, if your app only calls `createSentinelView(with:)`, once that view is first created.

Show touches has some limitations:
- Touches outside the app's windows aren't shown, such as alerts, system sheets and, on iOS 17 and later, the system keyboard.
- Indicators appear in recordings and screenshots, including taps on custom PIN pads and in-app secure keypads.
- It swizzles `UIWindow.sendEvent(_:)` the first time it is turned on, which affects every window in the process. Apps that swizzle `sendEvent(_:)` themselves keep working as long as their implementation calls the original one.

### Custom tools

To be able to create a custom tool that will be available through the *Sentinel*, a new class should be created which conforms to the `Tool` protocol. This protocol is defined as:

```swift
/// Defines tool behaviour and the content View.
public protocol Tool {
    
    /// The name of the tool.
    var name: String { get }

    #if os(macOS)
    /// Tool's content View. Selection is a binding provided from the parent view which should be set to nil if we want to navigate the user back to the previous screen.
    func createContent(selection: Binding<String?>) -> any View
    #else
    /// Tool's content View
    @ViewBuilder var content: any View { get }
    #endif
}
```
The `name` property will be available in the `Tools` tab as one of the cells.
Depending on the platform you are using, there are different conformances due to a bit different handling of the navigation.

#### MacOS
The `createContent(selection: Binding<String?>)` method provides the *View* which will be shown when the *Tool* is selected. If the *Tool* contains multiple navigation Views, you can provide the `selection` binding which needs to be set to `nil` when the user should be navigated back.

If you need more context, you can check out the `UserDefaultsTool` or `EditTextTool`.

#### iOS
The `content` property provides the *View* which will be shown when the *Tool* is selected.

For example, a tool which shows the app's own network log screen inside Sentinel only needs a name and the view to show. (For Pulse, use the ready-made [PulseTool](#pulsetool) instead.)

```swift
struct NetworkLogTool: Tool {
    var name: String { "Network log" }

    var content: any View {
        NetworkLogView()
    }
}
```

When creating custom `Tool` objects. You can use the `ToolTable` object which will use `SentinelListView` as the main View which is a ScrollView with a predefined number of items which can be shown. To create a `ToolTable` you need to provide a name for that tool, and the section items. Section items are items of type `ToolTableSection` which can have a section title, and an array of items of type `ToolTableItem`. `ToolTableItem` is an Enum with five different states which can be shown just by providing the required information for it:
 - **navigation** - creates a View with title + arrow right which will lead to a different screen when tapped
 - **toggle** - creates a View with a Toggle which will change the state of the provided property when tapped
 - **customInfo** - creates a View with a title + value
 - **performance** - creates a View with a title + value which will be updated each second
 - **custom** - creates a View whichever you provide, gives the ability to show a custom View. The item will need to conform to the `CustomToolTableItem` protocol.

```swift
struct ColorChangeToolTableItem: CustomToolTableItem {

    var title: String {
        "Color change"
    }

    var content: any View {
        ColorChangeToolView()
    }
}

var colorChangeTool: Tool {
    ToolTable(
        name: "Color Change Tool",
        sections: [
            ToolTableSection(title: "Color change", items: [ToolTableItem.custom(ColorChangeToolTableItem())])
        ]
    )
}
```

### Available custom tools

#### CustomInfoTool

*CustomInfoTool* is used on the `Device`, and `Application` tabs. Its primary use is to list out properties and their values. The tool is available on both iOS, and MacOS platforms. The tool has a share button which shares its properties and values as plain text.

#### TextEditingTool

*TextEditingTool* is used to give the ability to edit a value. Where you have to provide a `getter`, and a `setter` for the property you want to change dynamically. The tool is available on both iOS, and MacOS platforms.

#### UserDefaultsTool

*UserDefaultsTool* is used to give an overview of all the `UserDefaults` properties, their values, and the ability to update or delete properties. The tool is available on both iOS, and MacOS platforms.

#### CrashDetectionTool

*CrashDetectionTool* sets up listeners on system exceptions which will be logged into a local json file with the stack trace. The tool is available on iOS.

The crash list can be searched by crash name, date or stack trace.

#### Database tool

*DatabaseImportExportTool* gives the ability to import or export the database file which is located in the documents folder of the app. The tool is available on iOS and MacOS.

#### CustomLocationTool

*CustomLocationTool* is used to change the current user's location. While it's turned on, every `CLLocationManager` that calls `startUpdatingLocation()` receives the custom location instead of the real one, so restart location updates (or the app) after changing it. `requestLocation()` isn't affected. The tool is available on iOS.

#### EmailSenderTool

*EmailSenderTool* is used to let the user send emails with attachments from the app with ease. The tool is available on iOS.

#### ClearAppDataTool

*ClearAppDataTool* wipes the app's stored data so it can be tested from a clean state without being deleted and reinstalled, which is the iOS equivalent of Android's *Clear storage*. It clears the app's user defaults and the suites it created, the temporary and Documents directories, the Library directory including Caches and Application Support, the shared URL cache, cookies, web site data, and the keychain items in the app's own access group. The tool is available on iOS.

The app has to be force quit and relaunched afterwards. iOS cannot restart it, so anything already held in memory — singletons, open database connections, cached credentials — stays live until the app is relaunched.

Keychain items in shared access groups and data in app group containers are left alone, since both are shared with other apps and extensions. Clearing those stays the host app's responsibility. System `com.apple.*` preference domains are left alone too.

#### APIMockingTool

*APIMockingTool* answers the app's network requests with mocked responses. The app passes the mocks it ships with, and testers create more in the tool by pasting a response body, without rebuilding the app. Every mock has its own switch, a short description, and an HTTP response or a network error, optionally after a delay.

```swift
APIMockingTool(
    mocks: [
        APIMock(
            name: "Products – empty",
            description: "No products, shows the empty state",
            method: .get,
            url: .wildcard("/api/v2/products"),
            body: .file(named: "products-empty") // products-empty.json in the main bundle
        ),
        APIMock(
            name: "Products – server error",
            url: .wildcard("/api/v2/products"),
            statusCode: 500,
            body: .json(#"{ "error": "Server error" }"#),
            delay: 1
        ),
        APIMock(
            name: "Products – offline",
            url: .wildcard("/api/v2/products"),
            error: .notConnectedToInternet
        )
    ]
)
```

A mock answers the requests that match its method (`nil` matches any method) and its URL pattern, ignoring case:

- `.wildcard` matches URLs that end with the pattern, where `*` stands for any run of characters. The query and a trailing `/` are ignored unless the pattern contains `?`. A pattern without a leading `/` still starts at a path segment or the host, so `products` matches `/api/products` but not `/api/myproducts`. `/api/v2/products` matches `https://example.com/api/v2/products?page=2` but not `/api/v2/products/42`. Use `/api/v2/products*` for every URL under the path, or `/accounts/*/details` for a path with an identifier in it.
- `.regex` is a regular expression that has to match somewhere in the full URL.

Switching a mock on switches off the other mocks with the same pattern and an overlapping method, so variants of one endpoint can sit side by side. When different patterns match the same request, mocks made in the tool win over the app's, then the app's mocks are tried in the order they were passed. The *Enabled* switch at the top of the tool turns every mock off at once. Mocks given the same `group` name, in code or in the tool, are listed together under a row that expands and collapses, so a long list stays manageable.

Mocks are served by a `URLProtocol`, so a mocked request still goes through `URLSession`: the app's own networking code, such as Alamofire's validation and interceptors, runs as it would for a real response. When the tool is created, it adds its protocol to every `URLSessionConfiguration.default` and `.ephemeral` configuration created from then on, and to `URLSession.shared`. A configuration created before the tool, such as one made in a SwiftUI `App` initializer, needs the protocol added before a session is created from it:

```swift
let configuration = URLSessionConfiguration.default
APIMockingTool.register(in: configuration)
let session = URLSession(configuration: configuration)
```

Pass `injectsAutomatically: false` to leave the session configurations alone and register every one yourself. Background sessions, web views and media playback are never mocked, and mocked redirects aren't followed.

[Pulse](https://github.com/kean/Pulse) shows mocked requests with a *Mock* badge, and every mocked response carries an `X-Sentinel-Mock` header naming the mock that answered.

Mocks made in the tool and the switches are saved in `Library/Sentinel`, so they survive relaunches and *ClearAppDataTool*, which leaves that folder alone. They stay switched on until they're switched off in the tool, so the app logs how many mocks are on when it launches, and on iOS shows a toast over the app saying so. Pass `showsLaunchToast: false` to leave the toast out. Pass `showsRequestToasts: true` to also show a toast naming the mock each time one answers a request; requests that come in while it's up are counted in the same toast. Testers can switch request toasts on or off in the tool, and their choice is saved with the mocks. A mock made in the tool can be shared as its JSON body together with the Swift code that adds it to the app.

The tool is available on iOS and macOS.

#### PulseTool

*PulseTool* shows the [Pulse](https://github.com/kean/Pulse) console, with the app's logs and network requests, inside Sentinel. It lives in a separate `SentinelPulse` product, so Pulse is only added to apps that use the tool. The app also depends on Pulse itself, which it uses to log messages and network requests:

```swift
dependencies: [
    .package(url: "https://github.com/infinum/ios-sentinel.git", from: "3.0.0"),
    .package(url: "https://github.com/kean/Pulse.git", from: "5.0.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: [
            .product(name: "Sentinel", package: "ios-sentinel"),
            .product(name: "SentinelPulse", package: "ios-sentinel"),
            .product(name: "Pulse", package: "Pulse")
        ]
    )
]
```

```swift
import Sentinel
import SentinelPulse

let configuration = Sentinel.Configuration(
    trigger: Triggers.shake,
    tools: [
        PulseTool()
    ]
)
```

By default the tool shows `LoggerStore.shared`; pass `PulseTool(store:)` to show a different store. The tool only displays what Pulse has already recorded, so set up network logging as described in Pulse's [Getting Started](https://kean-docs.github.io/pulse/documentation/pulse/gettingstarted) guide.

The tool is available on iOS. `SentinelPulse` works with Pulse 4 and 5, but newer Pulse versions need a newer iOS to show the console. On older systems Pulse shows an *Unsupported* placeholder instead:

| Pulse | Console shown on |
| --- | --- |
| 4.x, 5.0 | iOS 15 and newer |
| 5.1 | iOS 16 and newer |
| 5.2 and newer | iOS 18 and newer |

`from: "5.0.0"` resolves to the newest 5.x, so apps that support iOS 15 to 17 should pin an older Pulse, for example `.upToNextMinor(from: "5.0.0")` for iOS 15 or `.upToNextMinor(from: "5.1.0")` for iOS 16, or stay on Pulse 4.

#### MacConnectionTool

*MacConnectionTool* connects the app to *Sentinel Companion*, a Mac app that shows the app's network requests and log messages live and controls its API mocks. Sentinel Companion lives in `SentinelCompanion/` in this repository; open `SentinelCompanion/SentinelCompanion.xcodeproj` and run it.

The tool is in its own product, so apps that don't use Sentinel Companion don't build it. Add `SentinelMacConnection` to the app's target next to `Sentinel`, and `import SentinelMacConnection` where Sentinel is configured.

```swift
let configuration = Sentinel.Configuration(
    trigger: Triggers.shake,
    tools: [
        apiMockingTool,
        PulseTool(),
        MacConnectionTool()
    ]
)
```

Switch on *Connect to Mac* in the tool and pick a Mac from the list. Sentinel finds Macs running Sentinel Companion over Bonjour, on the same Wi-Fi network or through peer-to-peer Wi-Fi, the link AirDrop uses, when the two aren't on one network. In the iOS Simulator, the Mac is listed as *This Mac* and reached on localhost.

The first connection to a Mac pairs the two. Both show the same six-digit code: confirm it on the device, then allow the connection on the Mac. Later connections are made without asking, and the app reconnects to the last Mac on its own while the connection is switched on, including after it comes back from the background. Everything sent between the two is encrypted with keys only the paired device and Mac hold. The device keeps its pairings in `Library/Sentinel`, so *ClearAppDataTool* doesn't undo them.

Sentinel Companion opens the first device that connects. Its *Network* view shows the app's requests as a timeline, newest at the bottom, with the selected request's headers, body and timing beside it. The toolbar pauses the timeline, filters it to errors, mocked requests or one host, and searches it. *Mocks* lists the app's API mocks with a checkmark to switch each one; creating or editing a mock opens it beside the timeline, and *Mock This Response* starts one from a request. Every change is made on the device, and the mock controls are disabled while it's disconnected. Requests and log messages come from [Pulse](https://github.com/kean/Pulse), so the app needs *PulseTool*, for the store it logs to. Bodies over 1 MB are cut off.

*Network* and *Logs* in the toolbar, also on ⌘1 and ⌘2, switch between the timeline and the app's log messages. *Logs* lists the messages the app stores in Pulse, for example with `LoggerStore.shared.storeMessage(label:level:message:)`, as they're stored, with the time, level and label of each. The selected message shows its whole text, its metadata and the file, line and function it was logged from. The toolbar filters the messages by level and searches their text and label. *Pause* holds both views still, and *Clear* empties the one shown. Messages written with `print`, `NSLog` or Apple's `Logger` don't show up. Messages over 64 KB are cut off.

Sentinel Companion can also share what it shows with an AI agent such as Claude Code, through an [MCP](https://modelcontextprotocol.io) server on the Mac. The *Agent* menu in the toolbar chooses what the agent sees:

- *Off*, the default. The server isn't running.
- *All Requests and Messages*: every captured request and log message of the open device.
- *Selected Requests and Messages*: only the ones you mark. Both views get a *Share* column, and their context menus get *Share with Agent*, *Stop Sharing* and *Share All Visible*, which marks every row the filters show. Marks belong to the open device and go when another device is opened.

In both *All* and *Selected*, the agent also sees and manages the device's API mocks. It can create, change, switch and delete mocks made on the device, and switch mocking on or off as a whole. Mocks defined in the app's code can only be switched on or off; the agent can't change or delete them.

The server listens on `127.0.0.1` only, on port 47654, or the next free one up to 47663. If all ten are in use, it doesn't start and sharing goes back to *Off*. Every request needs a token, which is kept in the Keychain. *Settings › Agent Access* shows the server's address and the token, and, while the server runs, the command that adds it to Claude Code:

```sh
claude mcp add --transport http sentinel http://127.0.0.1:47654/mcp --header "Authorization: Bearer <token>"
```

*Regenerate* makes a new token and ends every agent's session at once; add the server again with the new command.

The agent gets these tools:

| Tool | What it does |
|---|---|
| `get_device` | The open app and device: names, versions, whether it's connected, how many requests and messages were captured and shared, whether the view is paused and mocking is on |
| `list_requests` | Requests, newest first, without headers or bodies; filtered by method, host, path, status, errors, mocked requests or text |
| `get_request` | One request's headers, timing, body sizes, error and a `curl` command without the body |
| `get_request_body` | The request's or the response's body as text, up to 16 KB unless the agent asks for more (at most 1 MB) |
| `list_log_messages` | Log messages, newest first, with the first 300 characters of each; filtered by minimum level, label or text |
| `get_log_message` | One message's whole text, metadata, and the file, line and function it was logged from |
| `list_mocks`, `get_mock` | The app's mocks, and one mock with its response headers and body |
| `create_mock` | A new mock on the device |
| `create_mock_from_request` | A mock that answers like a shared request was answered |
| `update_mock` | Changes a mock made on the device |
| `set_mock_enabled` | Switches one mock on or off |
| `set_mocking_enabled` | Switches API mocking on or off |
| `delete_mock` | Deletes a mock made on the device |

Lists come first, and a body is sent only when the agent asks for one. Before anything reaches the agent, secrets are replaced with `•••• (redacted, N characters)`. Masking goes by name, from two lists edited in the same settings pane: header names (by default `Authorization`, `Cookie`, `X-API-Key` and a few more) and keys (such as `password`, `token`, `api_key` and `client_secret`). It covers headers, URL query items and the password in a URL, JSON and form bodies, log metadata, and values after a listed name in text, such as `token=…`, `password: …` or `<pin>…</pin>`. `Authorization` keeps its scheme, as in `Bearer •••• (redacted, 412 characters)`. Names ignore case, spaces, `_` and `-`, and a name of 5 or more characters also matches names ending with it, so `token` covers `sessionToken`. A secret with no listed name next to it, such as a bare token in a sentence or a field with another name, isn't caught. For a session with sensitive data, use *Selected* and share only what the agent needs.

Sentinel Companion needs macOS 15, and building it needs Xcode 26.2 or later. The package itself still supports iOS 15 and macOS 13.

Finding Macs needs local network access, so the app's Info.plist needs a usage description and the Bonjour service Sentinel looks for:

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>Sentinel connects to Sentinel Companion on your local network to show the app's network traffic.</string>
<key>NSBonjourServices</key>
<array>
    <string>_sentinel._tcp</string>
</array>
```

`NSBonjourServices` is an array, so it can't be set with an `INFOPLIST_KEY_` build setting. To keep both keys out of release builds, put them in an Info.plist used only by the configurations that include Sentinel. The tool says which keys are missing. Nothing is searched for, and the system doesn't ask for local network access, until the connection is switched on in the tool.

The tool is available on iOS.

## Contributing

We believe that the community can help us improve and build better a product.
Please refer to our [contributing guide](CONTRIBUTING.md) to learn about the types of contributions we accept and the process for submitting them.

To ensure that our community remains respectful and professional, we defined a [code of conduct](CODE_OF_CONDUCT.md) that we expect all contributors to follow.

We appreciate your interest and look forward to your contributions.

## License

```text
Copyright 2024 Infinum

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
```

## Credits

Maintained and sponsored by [Infinum](https://infinum.com).

<div align="center">
<a href='https://infinum.com'>
<picture>
<source srcset="https://assets.infinum.com/brand/logo/static/white.svg" media="(prefers-color-scheme: dark)">
<img src="https://assets.infinum.com/brand/logo/static/default.svg">
</picture>
</a>
</div>
