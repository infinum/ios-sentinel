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
