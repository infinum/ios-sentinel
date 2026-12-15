//
//  TimelineBuffer.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation

/// A device's timeline, oldest first.
///
/// An item that's already there is replaced in place: a request that started and has now finished, or one a
/// reconnecting device sends again. While paused, new items wait in ``pendingItems`` so the list holds still,
/// but items already shown still update.
struct TimelineBuffer: Equatable {

    /// The Mac keeps this many items per device, dropping the oldest.
    static let defaultMaximumCount = 2000

    let maximumCount: Int
    private(set) var items: [TimelineItem] = []
    private(set) var pendingItems: [TimelineItem] = []
    private(set) var isPaused = false

    init(maximumCount: Int = TimelineBuffer.defaultMaximumCount) {
        self.maximumCount = maximumCount
    }

    mutating func add(_ item: TimelineItem) {
        if let index = items.lastIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else if let index = pendingItems.lastIndex(where: { $0.id == item.id }) {
            pendingItems[index] = item
        } else if isPaused {
            pendingItems.append(item)
            Self.trim(&pendingItems, to: maximumCount)
        } else {
            items.append(item)
            Self.trim(&items, to: maximumCount)
        }
    }

    mutating func setPaused(_ isPaused: Bool) {
        self.isPaused = isPaused
        guard !isPaused else { return }
        items.append(contentsOf: pendingItems)
        pendingItems = []
        Self.trim(&items, to: maximumCount)
    }

    mutating func clear() {
        items = []
        pendingItems = []
    }

    private static func trim(_ items: inout [TimelineItem], to count: Int) {
        if items.count > count {
            items.removeFirst(items.count - count)
        }
    }
}
