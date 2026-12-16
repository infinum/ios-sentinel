//
//  LiveBuffer.swift
//  SentinelCompanionKit
//
//  Created by Nikola Simunko on 15.12.2026..
//

import Foundation

/// What a device sent for one of the session's views, oldest first: the timeline's requests or the log
/// messages.
///
/// An item that's already there is replaced in place: a request that started and has now finished, or one a
/// reconnecting device sends again. While paused, new items wait in ``pendingItems`` so the list holds still,
/// but items already shown still update. Only the latest ``maximumCount`` items are kept.
struct LiveBuffer<Item: Identifiable & Equatable>: Equatable {

    let maximumCount: Int
    private(set) var items: [Item] = []
    private(set) var pendingItems: [Item] = []
    private(set) var isPaused = false
    /// The IDs in `items` and `pendingItems`. Log messages are almost always new, so this spares searching
    /// both lists for each one.
    private var ids: Set<Item.ID> = []

    init(maximumCount: Int) {
        self.maximumCount = maximumCount
    }

    mutating func add(_ item: Item) {
        if ids.contains(item.id) {
            if let index = items.lastIndex(where: { $0.id == item.id }) {
                items[index] = item
            } else if let index = pendingItems.lastIndex(where: { $0.id == item.id }) {
                pendingItems[index] = item
            }
        } else if isPaused {
            ids.insert(item.id)
            pendingItems.append(item)
            for id in Self.trim(&pendingItems, to: maximumCount) {
                ids.remove(id)
            }
        } else {
            ids.insert(item.id)
            items.append(item)
            for id in Self.trim(&items, to: maximumCount) {
                ids.remove(id)
            }
        }
    }

    mutating func setPaused(_ isPaused: Bool) {
        self.isPaused = isPaused
        guard !isPaused else { return }
        items.append(contentsOf: pendingItems)
        pendingItems = []
        for id in Self.trim(&items, to: maximumCount) {
            ids.remove(id)
        }
    }

    mutating func clear() {
        items = []
        pendingItems = []
        ids = []
    }

    /// Drops the oldest of `list` beyond `count`, and returns their IDs.
    private static func trim(_ list: inout [Item], to count: Int) -> [Item.ID] {
        guard list.count > count else { return [] }
        let removed = list.prefix(list.count - count).map(\.id)
        list.removeFirst(removed.count)
        return removed
    }
}
