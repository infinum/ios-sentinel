//
//  Mocks.swift
//  SentinelTests
//
//  Created by Nikola Simunko on 12.10.2026..
//

import SwiftUI
@testable import Sentinel

// MARK: - MockTrigger

final class MockTrigger: Trigger {

    private(set) var events: (() -> ())?

    func subscribe(on events: @escaping () -> ()) {
        self.events = events
    }

    func fire() {
        events?()
    }
}

// MARK: - MockSourceScreenProvider

final class MockSourceScreenProvider: SourceScreenProvider {

    var isShownResult = false
    private(set) var showToolsCount = 0
    private(set) var dismissCount = 0
    /// Whether each call, in order, ran on the main thread.
    private(set) var callsOnMainThread: [Bool] = []

    func showTools(for view: some View) {
        callsOnMainThread.append(Thread.isMainThread)
        showToolsCount += 1
    }

    func isShown() -> Bool {
        callsOnMainThread.append(Thread.isMainThread)
        return isShownResult
    }

    func dismiss() {
        callsOnMainThread.append(Thread.isMainThread)
        dismissCount += 1
    }
}

// MARK: - MockTool

struct MockTool: Tool {

    let name: String

    #if os(macOS)
    func createContent(selection: Binding<String?>) -> any View {
        Text(name)
    }
    #else
    var content: any View {
        Text(name)
    }
    #endif
}

// MARK: - MockCustomItem

struct MockCustomItem: CustomToolTableItem {

    let title: String

    var content: any View {
        Text(title)
    }
}
