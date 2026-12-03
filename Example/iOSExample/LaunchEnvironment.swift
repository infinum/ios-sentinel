//
//  LaunchEnvironment.swift
//  Example-iOS
//
//  Created by Nikola Simunko on 12.10.2026..
//

import Foundation

/// How the example app was launched: normally, as the host of the `Sentinel_Tests` bundle, or by the UI tests.
enum LaunchEnvironment {

    /// Passed by the UI tests in `XCUIApplication.launchArguments`.
    static let uiTestingArgument = "-uiTesting"
    /// Passed by the UI tests on a fresh launch, and left out when relaunching to check that state persisted.
    static let resetStateArgument = "-resetState"

    /// `true` while the app hosts the `Sentinel_Tests` bundle; those tests configure Sentinel themselves.
    /// `-simulateHang <seconds>` freezes the main thread for that long shortly after launch, so `HangDetectionTool`
    /// can be checked on a device that is launched from the command line (`xcrun devicectl device process launch`).
    static let simulateHangKey = "simulateHang"

    static var isHostingUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    static var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains(uiTestingArgument)
    }

    static var shouldResetState: Bool {
        isUITesting && ProcessInfo.processInfo.arguments.contains(resetStateArgument)
    }

    /// Starts every UI test from a clean slate: no saved defaults, no recorded crashes or hangs and no API mocks.
    static func resetStateForUITests() {
        if let bundleIdentifier = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleIdentifier)
        }
        // API mocks are kept outside the folders Clear App Data empties, so they're removed on their own.
        if let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: library.appendingPathComponent("Sentinel/APIMocking.json"))
        }
        if let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: applicationSupport.appendingPathComponent("Sentinel/hang_reports.json"))
        }
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        for crashFile in ["nsexception_crashes.json", "signal_crashes.json"] {
            try? FileManager.default.removeItem(at: documents.appendingPathComponent(crashFile))
        }
    }

    static func scheduleSimulatedHang() {
        let seconds = UserDefaults.standard.double(forKey: simulateHangKey)
        guard seconds > 0 else { return }

        // Waits for the first frames, so MetricKit sees a hang in a running app rather than a slow launch
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            Thread.sleep(forTimeInterval: seconds)
        }
    }
}
