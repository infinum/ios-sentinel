//
//  AgentAccessError.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)

import Foundation

/// Why the facade can't answer, with a sentence an agent can act on.
public enum AgentAccessError: Error, Equatable, Sendable {

    case sharingOff
    case noDevice
    case disconnected
    /// Also for a request that doesn't exist, so an agent can't tell the two apart.
    case requestNotShared(String)
    case messageNotShared(String)
    /// A mock can't start from a request that has no response yet; the agent can try again later.
    case requestNotFinished(String)
    case mockNotFound(String)
    case mockDefinedInCode
    /// The agent called the tool wrongly: the argument's name, and what was expected.
    case invalidArgument(String, String)

    public var message: String {
        switch self {
        case .sharingOff:
            return "Sharing with agents is off in Sentinel Companion."
        case .noDevice:
            return "No device is open in Sentinel Companion."
        case .disconnected:
            return "The device is disconnected."
        case .requestNotShared(let id):
            return "Request \(id) isn't shared."
        case .messageNotShared(let id):
            return "Log message \(id) isn't shared."
        case .requestNotFinished(let id):
            return "Request \(id) hasn't finished yet."
        case .mockNotFound(let id):
            return "There's no mock \(id)."
        case .mockDefinedInCode:
            return "This mock is defined in the app's code and can only be switched on or off."
        case .invalidArgument(let name, let reason):
            return "\(name): \(reason)"
        }
    }

    public var isInvalidArgument: Bool {
        if case .invalidArgument = self {
            return true
        }
        return false
    }
}

#endif
