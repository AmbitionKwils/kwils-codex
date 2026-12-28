import AVFoundation
import Combine
import Foundation
import Network

enum CameraSourceType: String, Codable, Sendable {
    case localBackCamera
    case localFrontCamera
    case remoteKwilsCamera
    case mock
}

enum CameraRole: String, Codable, Sendable {
    case primary
    case overview
    case rearCourt
    case sideCourt
    case auxiliary
}

enum CameraConnectionState: String, Codable, Hashable, Sendable {
    case discovered
    case connecting
    case ready
    case disconnected
    case failed
}

struct CameraSource: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let type: CameraSourceType
    let role: CameraRole
    let connectionState: CameraConnectionState
}

protocol CameraSourceProvider: Sendable {
    func availableSources() async -> [CameraSource]
}

struct LocalCameraProvider: CameraSourceProvider {
    func availableSources() async -> [CameraSource] {
        let devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera],
            mediaType: .video,
            position: .unspecified
        ).devices
        return devices.map { device in
            CameraSource(
                id: device.uniqueID,
                name: device.localizedName,
                type: device.position == .front ? .localFrontCamera : .localBackCamera,
                role: .primary,
                connectionState: device.isConnected ? .ready : .disconnected
            )
        }
    }
}

struct RemoteCameraProvider: CameraSourceProvider {
    let load: @Sendable () async -> [CameraSource]

    func availableSources() async -> [CameraSource] {
        await load()
    }
}

struct MockCameraSourceProvider: CameraSourceProvider {
    let values: [CameraSource]

    func availableSources() async -> [CameraSource] {
        values
    }
}

typealias MockCameraProvider = MockCameraSourceProvider

struct CameraSourceState: Identifiable, Equatable, Sendable {
    let source: CameraSource
    let resolution: String?
    let framesPerSecond: Int?
    let batteryLevel: Int?
    let storageAvailableBytes: Int64?

    var id: String { source.id }
}

struct DiscoveredKwilsDevice: Identifiable, Equatable, Sendable {
    let id: String
    let deviceName: String
    let protocolVersion: KwilsDeviceProtocolVersion?
    let firmwareVersion: String?
    let capabilities: [String]
    let host: String?
    let port: UInt16?
}

@MainActor
final class DeviceDiscoveryService: ObservableObject {
    static let serviceType = "_kwils._tcp"

    @Published private(set) var devices: [DiscoveredKwilsDevice] = []
    @Published private(set) var errorMessage: String?

    private let queue = DispatchQueue(label: "com.kwils.device.discovery")
    private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil),
            using: .tcp
        )
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                switch state {
                case .failed(let error), .waiting(let error):
                    self?.errorMessage = error.localizedDescription
                case .ready:
                    self?.errorMessage = nil
                default:
                    break
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let devices = results.compactMap(Self.device(from:))
                .sorted { $0.deviceName.localizedStandardCompare($1.deviceName) == .orderedAscending }
            Task { @MainActor [weak self] in self?.devices = devices }
        }
        self.browser = browser
        browser.start(queue: queue)
    }

    func stop() {
        browser?.cancel()
        browser = nil
        devices = []
    }

    nonisolated static func device(from result: NWBrowser.Result) -> DiscoveredKwilsDevice? {
        guard case let .service(serviceName, _, _, _) = result.endpoint else { return nil }
        let txt: [String: String]
        if case .bonjour(let record) = result.metadata { txt = record.dictionary }
        else { txt = [:] }
        let port = txt["port"].flatMap(UInt16.init)
        return DiscoveredKwilsDevice(
            id: txt["device_id"] ?? serviceName,
            deviceName: txt["device_name"] ?? serviceName,
            protocolVersion: txt["protocol_version"].flatMap(KwilsDeviceProtocolVersion.init),
            firmwareVersion: txt["firmware_version"],
            capabilities: (txt["capabilities"] ?? "")
                .split(separator: ",")
                .map(String.init),
            host: txt["host"],
            port: port
        )
    }
}

typealias EdgeDiscoveryService = DeviceDiscoveryService

enum EdgeHealthState: String, Codable, CaseIterable, Sendable {
    case healthy
    case degraded
    case unreachable
}

struct EdgeHealthSnapshot: Equatable, Sendable {
    let state: EdgeHealthState
    let consecutiveFailures: Int
    let lastHeartbeatAt: Date?
}

actor EdgeHealthMonitor {
    private let degradedAfterFailures: Int
    private let unreachableAfterFailures: Int
    private var failures = 0
    private var lastHeartbeatAt: Date?

    init(degradedAfterFailures: Int = 2, unreachableAfterFailures: Int = 4) {
        self.degradedAfterFailures = max(1, degradedAfterFailures)
        self.unreachableAfterFailures = max(degradedAfterFailures, unreachableAfterFailures)
    }

    func recordSuccess(at date: Date = Date()) -> EdgeHealthSnapshot {
        failures = 0
        lastHeartbeatAt = date
        return snapshot()
    }

    func recordFailure() -> EdgeHealthSnapshot {
        failures += 1
        return snapshot()
    }

    func snapshot() -> EdgeHealthSnapshot {
        let state: EdgeHealthState
        if failures >= unreachableAfterFailures { state = .unreachable }
        else if failures >= degradedAfterFailures { state = .degraded }
        else { state = .healthy }
        return EdgeHealthSnapshot(
            state: state,
            consecutiveFailures: failures,
            lastHeartbeatAt: lastHeartbeatAt
        )
    }
}

actor EdgeConnectionManager {
    private(set) var state: RemoteDeviceConnectionState = .discovered

    @discardableResult
    func transition(to next: RemoteDeviceConnectionState) -> Bool {
        guard Self.canTransition(from: state, to: next) else { return false }
        state = next
        return true
    }

    static func canTransition(
        from current: RemoteDeviceConnectionState,
        to next: RemoteDeviceConnectionState
    ) -> Bool {
        if next == .failed || next == .offline || next == .incompatible { return true }
        return switch (current, next) {
        case (.discovered, .connecting),
             (.connecting, .authenticating),
             (.authenticating, .synchronizingClock),
             (.synchronizingClock, .ready),
             (.synchronizingClock, .degraded),
             (.ready, .degraded),
             (.degraded, .ready),
             (.ready, .reconnecting),
             (.degraded, .reconnecting),
             (.offline, .reconnecting),
             (.failed, .reconnecting),
             (.reconnecting, .connecting):
            true
        default:
            current == next
        }
    }
}

protocol EdgeClockExchangeProviding: Sendable {
    func exchangeClock(localSendMicroseconds: Int64) async throws -> RemoteClockExchange
}

actor EdgeDeviceClient {
    private let transport: any EdgeControlTransport
    private let authentication: any EdgeAuthenticationService
    private let clock: any EdgeClockExchangeProviding
    private let connection = EdgeConnectionManager()
    private let synchronizer: RemoteClockSynchronizer

    init(
        transport: any EdgeControlTransport,
        authentication: any EdgeAuthenticationService,
        clock: any EdgeClockExchangeProviding,
        synchronizer: RemoteClockSynchronizer = RemoteClockSynchronizer()
    ) {
        self.transport = transport
        self.authentication = authentication
        self.clock = clock
        self.synchronizer = synchronizer
    }

    func connect(to device: DiscoveredKwilsDevice, clockRounds: Int = 5) async throws -> RemoteDeviceConnectionState {
        guard device.protocolVersion.map({
            DeviceProtocolCompatibility.evaluate(client: .init(major: 1, minor: 0), device: $0) == .compatible
        }) ?? false else {
            _ = await connection.transition(to: .incompatible)
            return .incompatible
        }
        guard let host = device.host, let port = device.port else {
            _ = await connection.transition(to: .failed)
            return .failed
        }
        _ = await connection.transition(to: .connecting)
        try await transport.connect(host: host, port: port)
        _ = await connection.transition(to: .authenticating)
        try await authentication.authenticate(deviceId: device.id, using: transport)
        _ = await connection.transition(to: .synchronizingClock)
        for _ in 0..<max(3, clockRounds) {
            let send = KwilsEdgeSimulator.monotonicMicroseconds
            try await synchronizer.add(clock.exchangeClock(localSendMicroseconds: send))
        }
        let estimate = await synchronizer.estimate()
        _ = await connection.transition(to: estimate.quality == .unsynchronized ? .degraded : .ready)
        return await connection.state
    }

    func send(_ command: EdgeCommand) async throws -> EdgeCommandResponse {
        let response = try await transport.send(command)
        guard response.commandId == command.commandId else { throw EdgeClientError.mismatchedCommandResponse }
        return response
    }

    func state() async -> RemoteDeviceConnectionState { await connection.state }
    func syncMetrics() async -> SyncQualityMetrics { await synchronizer.metrics() }
}

enum EdgeClientError: Error, Equatable {
    case mismatchedCommandResponse
}

@MainActor
protocol LocalCameraPreview: AnyObject {
    var previewSession: AVCaptureSession { get }
}

protocol RemoteVideoPreview: Sendable {
    var previewURL: URL? { get }
    var isMock: Bool { get }
}

struct MockRemoteVideoPreview: RemoteVideoPreview, Equatable {
    let previewURL: URL?
    let isMock = true
}

enum RemoteDeviceCommandName: String, Codable, Sendable {
    case ping
    case getStatus
    case startRecording
    case stopRecording
    case setQuality
    case markHighlight
    case calibrate
    case syncClock
}

struct RemoteDeviceCommand: Codable, Equatable, Sendable {
    let id: UUID
    let name: RemoteDeviceCommandName
    let parameters: [String: String]

    init(id: UUID = UUID(), name: RemoteDeviceCommandName, parameters: [String: String] = [:]) {
        self.id = id
        self.name = name
        self.parameters = parameters
    }
}

struct RemoteDeviceStatus: Codable, Equatable, Sendable {
    let deviceId: String
    let name: String
    let firmwareVersion: String?
    let capabilities: [String]
    let connectionState: CameraConnectionState
    let isRecording: Bool
    let batteryLevel: Int?
    let temperatureCelsius: Double?
    let storageAvailableBytes: Int64?
    let signalStrength: Int?
    let resolution: String?
    let framesPerSecond: Int?
    let latencyMilliseconds: Int?
    let clockOffsetMilliseconds: Int?
    let lastSeen: Date
}

protocol DeviceControlTransport: Sendable {
    func connect(to url: URL) async throws
    func disconnect() async
    func send(_ command: RemoteDeviceCommand) async throws
    func receiveStatus() async throws -> RemoteDeviceStatus
}

actor WebSocketDeviceControlTransport: DeviceControlTransport {
    enum TransportError: Error {
        case notConnected
        case timeout
    }

    private let session: URLSession
    private var socket: URLSessionWebSocketTask?
    private var endpoint: URL?
    private var heartbeatTask: Task<Void, Never>?

    init(session: URLSession = .shared) {
        self.session = session
    }

    func connect(to url: URL) async throws {
        await disconnect()
        endpoint = url
        let socket = session.webSocketTask(with: url)
        self.socket = socket
        socket.resume()
        startHeartbeat()
    }

    func connectWithRetry(to url: URL, maximumAttempts: Int = 5) async throws {
        var delay: UInt64 = 500_000_000
        for attempt in 1...max(1, maximumAttempts) {
            do {
                try await connect(to: url)
                try await ping(timeoutNanoseconds: 3_000_000_000)
                return
            } catch {
                await disconnect()
                guard attempt < maximumAttempts else { throw error }
                try await Task.sleep(nanoseconds: delay)
                delay = min(delay * 2, 8_000_000_000)
            }
        }
    }

    func disconnect() async {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }

    func send(_ command: RemoteDeviceCommand) async throws {
        guard let socket else { throw TransportError.notConnected }
        let data = try JSONEncoder().encode(command)
        try await socket.send(.data(data))
    }

    func receiveStatus() async throws -> RemoteDeviceStatus {
        guard let socket else { throw TransportError.notConnected }
        let message = try await socket.receive()
        let data: Data
        switch message {
        case .data(let value): data = value
        case .string(let value): data = Data(value.utf8)
        @unknown default: throw TransportError.notConnected
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(RemoteDeviceStatus.self, from: data)
    }

    private func startHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                do {
                    try await self?.ping(timeoutNanoseconds: 3_000_000_000)
                } catch {
                    guard let endpoint = await self?.endpoint else { return }
                    await self?.clearHeartbeatTask()
                    try? await self?.connectWithRetry(to: endpoint)
                    return
                }
            }
        }
    }

    private func clearHeartbeatTask() {
        heartbeatTask = nil
    }

    private func ping(timeoutNanoseconds: UInt64) async throws {
        guard let socket else { throw TransportError.notConnected }
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { continuation in
                    socket.sendPing { error in
                        if let error { continuation.resume(throwing: error) }
                        else { continuation.resume() }
                    }
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: timeoutNanoseconds)
                throw TransportError.timeout
            }
            _ = try await group.next()
            group.cancelAll()
        }
    }
}
