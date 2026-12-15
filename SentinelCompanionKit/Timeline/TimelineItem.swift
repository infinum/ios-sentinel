//
//  TimelineItem.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation
import Sentinel

/// One row of a device's timeline. The logs plan adds a case for log messages.
enum TimelineItem: Identifiable, Equatable {

    case request(RemoteNetworkEntry)

    var id: UUID {
        switch self {
        case .request(let entry):
            return entry.id
        }
    }

    var date: Date {
        switch self {
        case .request(let entry):
            return entry.createdAt
        }
    }

    var request: RemoteNetworkEntry? {
        switch self {
        case .request(let entry):
            return entry
        }
    }
}
