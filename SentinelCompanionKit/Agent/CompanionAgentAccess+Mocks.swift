//
//  CompanionAgentAccess+Mocks.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation
import Sentinel

// Changes go to the device as the UI's do, and the device sends back its mocks; what these methods return is
// the mock as it was sent.

public extension CompanionAgentAccess {

    func mocks() throws -> AgentMockList {
        let store = try currentDevice().mockStore
        let mocks = store.localMocks.map { summary(of: $0, isEditable: true, store: store) }
            + store.appMocks.map { summary(of: $0, isEditable: false, store: store) }
        return AgentMockList(isMockingEnabled: store.isMockingEnabled, mocks: mocks)
    }

    func mock(id: String) throws -> AgentMockDetail {
        let store = try currentDevice().mockStore
        let (mock, isEditable) = try Self.find(id, in: store)
        return detail(
            of: mock,
            isEnabled: store.isEnabled(mock),
            isEditable: isEditable,
            warning: store.warning(for: mock)
        )
    }

    func createMock(_ fields: AgentMockFields) throws -> AgentMockDetail {
        let store = try editableStore()
        var values = AgentMockValues.blank
        try values.apply(fields)
        let mock = try values.makeMock(id: Self.newMockID())
        return save(mock, isEnabled: fields.enabled ?? true, in: store)
    }

    /// Starts from the request's response, like *Mock This Response*, with the device's full response body,
    /// which the agent hasn't seen.
    func createMock(fromRequest requestID: String, fields: AgentMockFields) throws -> AgentMockDetail {
        let device = try currentDevice()
        let entry = try sharedRequest(requestID, of: device)
        let store = try editableStore()
        guard entry.isCompleted else {
            throw AgentAccessError.invalidArgument("request_id", "The request hasn't finished yet.")
        }
        var values = AgentMockValues(draft: APIMockDraft(response: entry))
        try values.apply(fields)
        let mock = try values.makeMock(id: Self.newMockID())
        return save(mock, isEnabled: fields.enabled ?? true, in: store)
    }

    func updateMock(id: String, fields: AgentMockFields) throws -> AgentMockDetail {
        let store = try editableStore()
        let (current, isEditable) = try Self.find(id, in: store)
        guard isEditable else { throw AgentAccessError.mockDefinedInCode }
        var values = AgentMockValues(mock: current)
        try values.apply(fields)
        let mock = try values.makeMock(id: current.id)
        return save(mock, isEnabled: fields.enabled ?? store.isEnabled(current), in: store)
    }

    func setMockEnabled(id: String, isEnabled: Bool) throws -> AgentMockSummary {
        let store = try editableStore()
        let (mock, isEditable) = try Self.find(id, in: store)
        store.setEnabled(isEnabled, for: mock)
        let summary = summary(of: mock, isEditable: isEditable, store: store)
        return AgentMockSummary(
            id: summary.id,
            name: summary.name,
            group: summary.group,
            isEnabled: isEnabled,
            method: summary.method,
            matchKind: summary.matchKind,
            urlPattern: summary.urlPattern,
            response: summary.response,
            delay: summary.delay,
            isEditable: summary.isEditable,
            warning: summary.warning
        )
    }

    func setMockingEnabled(_ isEnabled: Bool) throws -> String {
        let store = try editableStore()
        store.setMockingEnabled(isEnabled)
        return isEnabled ? "Mocking is on." : "Mocking is off."
    }

    func deleteMock(id: String) throws -> String {
        let store = try editableStore()
        let (mock, isEditable) = try Self.find(id, in: store)
        guard isEditable else { throw AgentAccessError.mockDefinedInCode }
        store.delete(mock)
        return "Deleted the mock \(mock.name)."
    }
}

// MARK: - Helpers

private extension CompanionAgentAccess {

    func editableStore() throws -> RemoteAPIMockStore {
        let store = try currentDevice().mockStore
        guard store.isEditable else { throw AgentAccessError.disconnected }
        return store
    }

    /// The mock, and whether it's one of the device's own, which only those can be edited.
    static func find(_ id: String, in store: RemoteAPIMockStore) throws -> (APIMock, Bool) {
        if let mock = store.localMocks.first(where: { $0.id == id }) {
            return (mock, true)
        }
        if let mock = store.appMocks.first(where: { $0.id == id }) {
            return (mock, false)
        }
        throw AgentAccessError.mockNotFound(id)
    }

    /// The same form of ID the mock editor gives a new mock.
    static func newMockID() -> String {
        "local.\(UUID().uuidString)"
    }

    func save(_ mock: APIMock, isEnabled: Bool, in store: RemoteAPIMockStore) -> AgentMockDetail {
        store.save(mock)
        store.setEnabled(isEnabled, for: mock)
        return detail(
            of: mock,
            isEnabled: isEnabled,
            isEditable: true,
            warning: nil
        )
    }

    func summary(of mock: APIMock, isEditable: Bool, store: RemoteAPIMockStore) -> AgentMockSummary {
        let response: String
        switch mock.response {
        case .http(let statusCode, _, _):
            response = "\(statusCode)"
        case .networkError(let error):
            response = "network error \(error.rawValue)"
        }
        return AgentMockSummary(
            id: mock.id,
            name: mock.name,
            group: mock.group,
            isEnabled: store.isEnabled(mock),
            method: mock.method?.rawValue ?? "ANY",
            matchKind: mock.url.kind.rawValue,
            urlPattern: mock.url.pattern,
            response: response,
            delay: mock.delay,
            isEditable: isEditable,
            warning: store.warning(for: mock)
        )
    }

    func detail(
        of mock: APIMock,
        isEnabled: Bool,
        isEditable: Bool,
        warning: String?
    ) -> AgentMockDetail {
        let redactor = settings.redactor
        var statusCode: Int?
        var headers: [String: String]?
        var body: String?
        var networkError: String?
        switch mock.response {
        case .http(let code, let responseHeaders, let responseBody):
            statusCode = code
            headers = redactor.headers(responseHeaders)
            // The Mac's copy of a mock always has its body written into it.
            if case .json(let text) = responseBody {
                body = redactor.body(text)
            }
        case .networkError(let error):
            networkError = error.rawValue
        }
        return AgentMockDetail(
            id: mock.id,
            name: mock.name,
            description: mock.description,
            group: mock.group,
            isEnabled: isEnabled,
            isEditable: isEditable,
            method: mock.method?.rawValue ?? "ANY",
            matchKind: mock.url.kind.rawValue,
            urlPattern: mock.url.pattern,
            statusCode: statusCode,
            headers: headers,
            body: body,
            networkError: networkError,
            delay: mock.delay,
            warning: warning
        )
    }
}

#endif
