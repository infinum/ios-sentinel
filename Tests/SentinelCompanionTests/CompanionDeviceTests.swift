//
//  CompanionDeviceTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 13.10.2026..
//

#if os(macOS)
import CryptoKit
import Foundation
import Network
import Testing
@testable import Sentinel
@testable import SentinelCompanionKit
@testable import SentinelMacConnection
@testable import SentinelRemote

@Suite("Sentinel Companion")
struct CompanionDeviceTests {

    // MARK: - Device

    @Test("A finished request replaces the one that started, in place")
    func replacesEntry() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        var started = entry()
        let other = entry()
        device.handle(.networkEntry(started))
        device.handle(.networkEntry(other))

        started.duration = 0.3
        device.handle(.networkEntry(started))

        #expect(device.timeline.items.compactMap(\.request) == [started, other])
    }

    @Test("Only the latest requests are kept")
    func cap() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = entry()
        device.handle(.networkEntry(first))

        for _ in 0..<RemoteDevice.maximumTimelineCount {
            device.handle(.networkEntry(entry()))
        }

        #expect(device.timeline.items.compactMap(\.request).count == RemoteDevice.maximumTimelineCount)
        #expect(!device.timeline.items.compactMap(\.request).contains(first))
    }

    @Test("Left-out requests add up, and clearing forgets them with the rest")
    func droppedAndCleared() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        device.handle(.networkEntry(entry()))
        device.handle(.droppedEvents(2))
        device.handle(.droppedEvents(3))

        #expect(device.droppedEventCount == 5)
        #expect(device.hosts == ["example.com"])

        device.clearTimeline()

        #expect(device.timeline.items.compactMap(\.request).isEmpty)
        #expect(device.droppedEventCount == 0)
        #expect(device.hosts.isEmpty)
    }

    // MARK: - Logs

    @Test("Log messages are kept in the order they arrive, apart from the requests")
    func recordsMessages() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteLogMessage.sample(text: "First")
        let second = RemoteLogMessage.sample(text: "Second")

        device.handle(.logMessage(first))
        device.handle(.networkEntry(entry()))
        device.handle(.logMessage(second))

        #expect(device.logs.items == [first, second])
        #expect(device.timeline.items.count == 1)
    }

    @Test("A message a reconnecting device sends again isn't listed twice")
    func messageSentAgain() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let message = RemoteLogMessage.sample()

        device.handle(.logMessage(message))
        device.handle(.logMessage(message))

        #expect(device.logs.items == [message])
    }

    @Test("Only the latest messages are kept")
    func logCap() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let first = RemoteLogMessage.sample()
        device.handle(.logMessage(first))

        for _ in 0..<RemoteDevice.maximumLogCount {
            device.handle(.logMessage(RemoteLogMessage.sample()))
        }

        #expect(device.logs.items.count == RemoteDevice.maximumLogCount)
        #expect(!device.logs.items.contains(first))
    }

    @Test("Clearing the logs leaves the requests, and clearing the timeline leaves the messages")
    func clearing() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let message = RemoteLogMessage.sample()
        device.handle(.networkEntry(entry()))
        device.handle(.logMessage(RemoteLogMessage.sample()))
        device.handle(.droppedEvents(4))

        device.clearLogs()

        #expect(device.logs.items.isEmpty)
        #expect(device.timeline.items.count == 1)
        #expect(device.droppedEventCount == 0)

        device.handle(.logMessage(message))
        device.clearTimeline()

        #expect(device.timeline.items.isEmpty)
        #expect(device.logs.items == [message])
    }

    @Test("Pausing holds back new requests and new messages alike")
    func pausesBoth() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let message = RemoteLogMessage.sample()

        device.setPaused(true)
        device.handle(.networkEntry(entry()))
        device.handle(.logMessage(message))

        #expect(device.isPaused)
        #expect(device.timeline.items.isEmpty)
        #expect(device.timeline.pendingItems.count == 1)
        #expect(device.logs.items.isEmpty)
        #expect(device.logs.pendingItems == [message])

        device.setPaused(false)

        #expect(!device.isPaused)
        #expect(device.timeline.items.count == 1)
        #expect(device.logs.items == [message])
    }

    @Test("Mocks can be changed only while the device is connected")
    func editableWhileConnected() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let connection = idleConnection()

        device.attach(connection, state: .pairing(code: "123456"))
        #expect(!device.mockStore.isEditable)

        device.attach(connection, state: .connected)
        #expect(device.mockStore.isEditable)

        device.detach(reason: .timedOut)
        #expect(!device.mockStore.isEditable)
        #expect(device.state == .disconnected(RemoteConnection.CloseReason.timedOut.message, canReconnect: true))
    }

    @Test("The device's mocks and switches reach the Mac's copy")
    func mocks() {
        let device = RemoteDevice(info: RemoteLoopback.device)
        let mock = APIMock(name: "Products", url: .wildcard("/products"), body: .json("[]"))

        device.handle(.mocks([RemoteMock(mock: mock, isLocal: false)]))
        device.handle(.mockSwitches(RemoteMockSwitches(isMockingEnabled: true, enabledIDs: [mock.id])))

        #expect(device.mockStore.appMocks == [mock])
        #expect(device.mockStore.activeMocks == [mock])
    }

    // MARK: - Server

    @Test("A device that connects again is the same device, keeping what the Mac received")
    func reconnectingDevice() async throws {
        let server = makeServer()
        let port = try await listen(server)
        let deviceStore = InMemoryPairingKeyStore()

        let first = connectDevice(to: port, keyStore: deviceStore)
        let device = try await waitForDevice(on: server) { $0.pairingCode != nil }
        device.allowPairing()
        first.connection.confirmPairing()
        _ = try await first.events.next { $0.isConnected }
        device.handle(.networkEntry(entry()))
        first.connection.cancel()

        let second = connectDevice(to: port, keyStore: deviceStore)
        _ = try await second.events.next { $0.isConnected }

        #expect(server.devices.count == 1)
        #expect(server.devices.first === device)
        #expect(device.state == .connected)
        #expect(device.timeline.items.compactMap(\.request).count == 1)
        server.stop()
    }

    @Test("When the preferred port is taken, the Mac listens on another one")
    func portTaken() async throws {
        let blocker = try NWListener(using: RemoteService.makeParameters(), on: .any)
        blocker.newConnectionHandler = { $0.cancel() }
        blocker.start(queue: .main)
        let takenPort = try await waitForPort(of: blocker)
        let server = makeServer()

        server.start(on: takenPort)
        let port = try await listen(server, startingOn: nil)

        #expect(port != takenPort.rawValue)
        server.stop()
        blocker.cancel()
    }

    // MARK: - Keychain

    @Test("The Keychain keeps a key per device until it's removed")
    func keychain() {
        let store = RemoteKeychainKeyStore(service: "com.infinum.sentinel.tests.\(UUID().uuidString)")
        let key = SymmetricKey(size: .bits256)
        defer { store.removeKey(forPeer: "device") }

        store.save(key, forPeer: "device")
        #expect(store.key(forPeer: "device")?.data == key.data)

        let newKey = SymmetricKey(size: .bits256)
        store.save(newKey, forPeer: "device")
        #expect(store.key(forPeer: "device")?.data == newKey.data)

        store.removeKey(forPeer: "device")
        #expect(store.key(forPeer: "device") == nil)
    }

    // MARK: - Helpers

    private func entry() -> RemoteNetworkEntry {
        RemoteNetworkEntry(
            id: UUID(),
            createdAt: Date(),
            method: "GET",
            url: "https://example.com/products",
            requestHeaders: [:],
            isMocked: false
        )
    }

    /// A connection that's never started, for attaching to a device.
    private func idleConnection() -> RemoteConnection {
        RemoteConnection(
            connection: NWConnection(host: "127.0.0.1", port: 9, using: .tcp),
            role: .mac(id: "mac", name: "Mac"),
            keyStore: InMemoryPairingKeyStore()
        )
    }

    private func makeServer() -> RemoteDeviceServer {
        RemoteDeviceServer(macID: RemoteLoopback.macID, macName: "Test Mac", keyStore: InMemoryPairingKeyStore())
    }

    /// Starts the server on any port, unless it was started already, and waits until it listens.
    private func listen(_ server: RemoteDeviceServer, startingOn port: NWEndpoint.Port? = .any) async throws -> UInt16 {
        if let port {
            server.start(on: port)
        }
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if case .listening(let port) = await MainActor.run(body: { server.status }) {
                return port
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw ConnectionEventLog.Timeout()
    }

    private func waitForPort(of listener: NWListener) async throws -> NWEndpoint.Port {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if let port = listener.port, port != .any {
                return port
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw ConnectionEventLog.Timeout()
    }

    private func connectDevice(
        to port: UInt16,
        keyStore: InMemoryPairingKeyStore
    ) -> (connection: RemoteConnection, events: ConnectionEventLog) {
        let events = ConnectionEventLog()
        let connection = RemoteConnection(
            connection: NWConnection(
                host: "127.0.0.1",
                port: NWEndpoint.Port(rawValue: port)!,
                using: RemoteService.makeParameters()
            ),
            role: .device(RemoteLoopback.device, pairedMacIDs: keyStore.pairedPeerIDs),
            keyStore: keyStore
        )
        connection.onEvent = { events.record($0) }
        connection.start()
        return (connection, events)
    }

    private func waitForDevice(
        on server: RemoteDeviceServer,
        where matches: @escaping (RemoteDevice) -> Bool
    ) async throws -> RemoteDevice {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            let device = await MainActor.run { server.devices.first(where: matches) }
            if let device {
                return device
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw ConnectionEventLog.Timeout()
    }
}

private extension RemoteDevice {

    var pairingCode: String? {
        if case .pairing(let code) = state { return code }
        return nil
    }
}
#endif
