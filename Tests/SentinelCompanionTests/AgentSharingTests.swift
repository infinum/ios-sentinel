//
//  AgentSharingTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

#if os(macOS)
import Foundation
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit
@testable import SentinelRemote

@Suite("Sharing with agents")
struct AgentSharingTests {

    @Test("Requests and messages are marked and unmarked apart")
    func marks() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample()
        let message = RemoteLogMessage.sample()
        device.handle(.networkEntry(entry))
        device.handle(.logMessage(message))

        device.setShared(true, requests: [entry.id])
        device.setShared(true, messages: [message.id])

        #expect(device.sharedRequestIDs == [entry.id])
        #expect(device.sharedMessageIDs == [message.id])

        device.setShared(false, requests: [entry.id])

        #expect(device.sharedRequestIDs.isEmpty)
        #expect(device.sharedMessageIDs == [message.id])
    }

    @Test("Marking an entry the device doesn't keep changes nothing")
    func unknownIDs() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample()
        device.handle(.networkEntry(entry))

        device.setShared(true, requests: [entry.id, UUID()])
        device.setShared(true, messages: [UUID()])

        #expect(device.sharedRequestIDs == [entry.id])
        #expect(device.sharedMessageIDs.isEmpty)
    }

    @Test("A request or message sent again keeps its mark")
    func resent() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample()
        let message = RemoteLogMessage.sample()
        device.handle(.networkEntry(entry))
        device.handle(.logMessage(message))
        device.setShared(true, requests: [entry.id])
        device.setShared(true, messages: [message.id])

        device.handle(.networkEntry(entry))
        device.handle(.logMessage(message))

        #expect(device.sharedRequestIDs == [entry.id])
        #expect(device.sharedMessageIDs == [message.id])
    }

    @Test("Clearing a view drops its own marks only")
    func clearing() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let entry = RemoteNetworkEntry.sample()
        let message = RemoteLogMessage.sample()
        device.handle(.networkEntry(entry))
        device.handle(.logMessage(message))
        device.setShared(true, requests: [entry.id])
        device.setShared(true, messages: [message.id])

        device.clearTimeline()

        #expect(device.sharedRequestIDs.isEmpty)
        #expect(device.sharedMessageIDs == [message.id])

        device.clearLogs()

        #expect(device.sharedMessageIDs.isEmpty)
    }

    @Test("A request the cap trims off loses its mark")
    func trimmed() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteNetworkEntry.sample()
        device.handle(.networkEntry(first))
        device.setShared(true, requests: [first.id])

        for _ in 0..<RemoteDevice.maximumTimelineCount {
            device.handle(.networkEntry(RemoteNetworkEntry.sample()))
        }

        #expect(device.sharedRequestIDs.isEmpty)
    }

    @Test("A message trimmed off on resuming loses its mark")
    func trimmedOnResume() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteLogMessage.sample()
        device.handle(.logMessage(first))
        device.setShared(true, messages: [first.id])
        device.setPaused(true)

        for _ in 0..<RemoteDevice.maximumLogCount {
            device.handle(.logMessage(RemoteLogMessage.sample()))
        }
        #expect(device.sharedMessageIDs == [first.id])

        device.setPaused(false)

        #expect(device.sharedMessageIDs.isEmpty)
    }

    @Test("Share All Visible marks the requests the filters show")
    func shareVisibleRequests() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let failed = RemoteNetworkEntry.sample(statusCode: 500)
        let succeeded = RemoteNetworkEntry.sample()
        device.handle(.networkEntry(failed))
        device.handle(.networkEntry(succeeded))
        var filter = TimelineFilter()
        filter.showsErrorsOnly = true

        device.shareVisibleRequests(matching: filter)

        #expect(device.sharedRequestIDs == [failed.id])
    }

    @Test("Share All Visible marks the messages the filters show")
    func shareVisibleMessages() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let warning = RemoteLogMessage.sample(level: .warning)
        let info = RemoteLogMessage.sample(level: .info)
        device.handle(.logMessage(warning))
        device.handle(.logMessage(info))
        var filter = LogFilter()
        filter.threshold = .warning

        device.shareVisibleMessages(matching: filter)

        #expect(device.sharedMessageIDs == [warning.id])
    }

    @Test("Opening another device stops sharing what the previous one marked")
    func switchingDevice() {
        let server = RemoteDeviceServer(
            macID: RemoteLoopback.macID,
            macName: "Test Mac",
            keyStore: InMemoryPairingKeyStore()
        )
        let first = RemoteDevice(info: RemoteLoopback.device)
        let second = RemoteDevice(
            info: RemoteDeviceInfo(
                id: "other-device",
                deviceName: "Other iPhone",
                systemVersion: "iOS 26.0",
                appName: "Other App",
                bundleID: "com.infinum.other",
                appVersion: "1.0"
            )
        )
        server.devices = [first, second]
        let model = CompanionWindowModel(server: server)
        let entry = RemoteNetworkEntry.sample()
        model.open(first)
        first.handle(.networkEntry(entry))
        first.setShared(true, requests: [entry.id])

        model.open(second)

        #expect(first.sharedRequestIDs.isEmpty)
    }
}
#endif
