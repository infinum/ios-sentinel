//
//  APIMockStore.swift
//  Sentinel
//
//  Created by Nikola Simunko on 13.10.2026..
//

import Foundation

/// Holds the mocks and which of them are switched on, saves them, and tells the matcher which mocks
/// answer requests. Used from the main thread.
package final class APIMockStore: APIMockStoring {

    package static let shared = APIMockStore(
        persistence: APIMockPersistence(fileURL: APIMockPersistence.defaultFileURL),
        matcher: APIMockMatcher.shared
    )

    // MARK: - Internal properties

    @Published package private(set) var appMocks: [APIMock] = []
    @Published package private(set) var localMocks: [APIMock]
    @Published package private(set) var enabledIDs: Set<String>
    @Published package private(set) var isMockingEnabled: Bool
    /// The tester's choice of request toasts, which wins over the app's.
    @Published private(set) var requestToastOverride: Bool?
    package let isEditable = true

    /// Whether a toast shows each time a mock answers a request.
    var showsRequestToasts: Bool {
        requestToastOverride ?? requestToastDefault
    }

    // MARK: - Private properties

    private var requestToastDefault = false

    private let persistence: APIMockPersistence
    private let matcher: APIMockMatcher

    private var allMocks: [APIMock] {
        localMocks + appMocks
    }

    // MARK: - Lifecycle

    init(persistence: APIMockPersistence, matcher: APIMockMatcher) {
        self.persistence = persistence
        self.matcher = matcher
        let state = persistence.load()
        isMockingEnabled = state.isMockingEnabled
        enabledIDs = state.enabledIDs
        localMocks = state.localMocks
        requestToastOverride = state.showsRequestToasts
        matcher.update(activeMocks: activeMocks)
    }
}

// MARK: - App mocks

extension APIMockStore {

    func setAppMocks(_ mocks: [APIMock]) {
        var ids = Set<String>()
        appMocks = mocks.filter { mock in
            guard ids.insert(mock.id).inserted else {
                NSLog("Sentinel API mocking ignores a second mock with the id \"%@\". Give each mock a unique name or id.", mock.id)
                return false
            }
            return true
        }
        matcher.update(activeMocks: activeMocks)
    }
}

// MARK: - Looking mocks up

extension APIMockStore {

    package func mock(withID id: String) -> APIMock? {
        allMocks.first { $0.id == id }
    }

    package func warning(for mock: APIMock) -> String? {
        mock.warning
    }
}

// MARK: - Toasts

extension APIMockStore {

    /// What the app passed to the tool, used until a tester changes it.
    func setRequestToastDefault(_ showsRequestToasts: Bool) {
        requestToastDefault = showsRequestToasts
    }

    func setShowsRequestToasts(_ showsRequestToasts: Bool) {
        requestToastOverride = showsRequestToasts
        didChange()
    }
}

// MARK: - Switching mocks on and off

extension APIMockStore {

    package func setEnabled(_ isEnabled: Bool, for mock: APIMock) {
        if isEnabled {
            switchOffMocks(sharingEndpointWith: mock)
            enabledIDs.insert(mock.id)
        } else {
            enabledIDs.remove(mock.id)
        }
        didChange()
    }

    package func setMockingEnabled(_ isEnabled: Bool) {
        isMockingEnabled = isEnabled
        didChange()
    }
}

// MARK: - Local mocks

extension APIMockStore {

    func isLocal(_ mock: APIMock) -> Bool {
        localMocks.contains { $0.id == mock.id }
    }

    package func save(_ mock: APIMock) {
        if let index = localMocks.firstIndex(where: { $0.id == mock.id }) {
            localMocks[index] = mock
        } else {
            localMocks.append(mock)
        }
        // The edit may have moved an enabled mock onto an endpoint another enabled mock answers.
        if isEnabled(mock) {
            switchOffMocks(sharingEndpointWith: mock)
        }
        didChange()
    }

    package func delete(_ mock: APIMock) {
        localMocks.removeAll { $0.id == mock.id }
        enabledIDs.remove(mock.id)
        didChange()
    }
}

// MARK: - Helpers

private extension APIMockStore {

    func switchOffMocks(sharingEndpointWith mock: APIMock) {
        allMocks
            .filter { $0.sharesEndpoint(with: mock) }
            .forEach { enabledIDs.remove($0.id) }
    }

    func didChange() {
        matcher.update(activeMocks: activeMocks)
        persistence.save(
            APIMockPersistence.State(
                isMockingEnabled: isMockingEnabled,
                enabledIDs: enabledIDs,
                localMocks: localMocks,
                showsRequestToasts: requestToastOverride
            )
        )
    }
}
