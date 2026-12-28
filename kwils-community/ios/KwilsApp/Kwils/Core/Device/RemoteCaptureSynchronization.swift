import Foundation

enum SyncQuality: String, Codable, CaseIterable, Sendable {
    case excellent
    case good
    case degraded
    case unsynchronized
}

struct SyncQualityConfiguration: Equatable, Sendable {
    let minimumRounds: Int
    let excellentMaximumRoundTripMilliseconds: Double
    let excellentMaximumJitterMilliseconds: Double
    let goodMaximumRoundTripMilliseconds: Double
    let goodMaximumJitterMilliseconds: Double
    let maximumAgeSeconds: TimeInterval

    static let standard = SyncQualityConfiguration(
        minimumRounds: 3,
        excellentMaximumRoundTripMilliseconds: 20,
        excellentMaximumJitterMilliseconds: 2,
        goodMaximumRoundTripMilliseconds: 60,
        goodMaximumJitterMilliseconds: 8,
        maximumAgeSeconds: 20
    )
}

struct RemoteClockExchange: Codable, Equatable, Sendable {
    let localSendMicroseconds: Int64
    let remoteReceiveMicroseconds: Int64
    let remoteSendMicroseconds: Int64
    let localReceiveMicroseconds: Int64

    var roundTripMicroseconds: Int64 {
        max(0, (localReceiveMicroseconds - localSendMicroseconds) - (remoteSendMicroseconds - remoteReceiveMicroseconds))
    }

    var estimatedRemoteMinusLocalOffsetMicroseconds: Int64 {
        ((remoteReceiveMicroseconds - localSendMicroseconds) + (remoteSendMicroseconds - localReceiveMicroseconds)) / 2
    }
}

struct RemoteClockEstimate: Codable, Equatable, Sendable {
    let roundTripTimeMilliseconds: Double
    let estimatedClockOffsetMilliseconds: Double
    let jitterMilliseconds: Double
    let driftPartsPerMillion: Double
    let lastSyncTime: Date?
    let sampleCount: Int
    let quality: SyncQuality

    static let unsynchronized = RemoteClockEstimate(
        roundTripTimeMilliseconds: 0,
        estimatedClockOffsetMilliseconds: 0,
        jitterMilliseconds: 0,
        driftPartsPerMillion: 0,
        lastSyncTime: nil,
        sampleCount: 0,
        quality: .unsynchronized
    )
}

actor RemoteClockSynchronizer {
    private let configuration: SyncQualityConfiguration
    private let now: @Sendable () -> Date
    private var samples: [RemoteClockExchange] = []
    private var lastSyncTime: Date?

    init(
        configuration: SyncQualityConfiguration = .standard,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.configuration = configuration
        self.now = now
    }

    @discardableResult
    func add(_ exchange: RemoteClockExchange) -> RemoteClockEstimate {
        guard exchange.localReceiveMicroseconds >= exchange.localSendMicroseconds,
              exchange.remoteSendMicroseconds >= exchange.remoteReceiveMicroseconds
        else { return estimate() }
        samples.append(exchange)
        if samples.count > 20 { samples.removeFirst(samples.count - 20) }
        lastSyncTime = now()
        return estimate()
    }

    func estimate() -> RemoteClockEstimate {
        guard !samples.isEmpty else { return .unsynchronized }
        let filteredCount = max(1, samples.count / 2)
        let filtered = Array(samples.sorted { $0.roundTripMicroseconds < $1.roundTripMicroseconds }.prefix(filteredCount))
        let offsets = filtered.map { Double($0.estimatedRemoteMinusLocalOffsetMicroseconds) / 1_000 }
        let roundTrips = filtered.map { Double($0.roundTripMicroseconds) / 1_000 }
        let offset = Self.median(offsets)
        let roundTrip = Self.median(roundTrips)
        let jitter = offsets.isEmpty
            ? 0
            : offsets.map { abs($0 - offset) }.reduce(0, +) / Double(offsets.count)
        let chronological = filtered.sorted { $0.localReceiveMicroseconds < $1.localReceiveMicroseconds }
        let drift: Double
        if let first = chronological.first, let last = chronological.last,
           last.localReceiveMicroseconds > first.localReceiveMicroseconds {
            let offsetDelta = last.estimatedRemoteMinusLocalOffsetMicroseconds
                - first.estimatedRemoteMinusLocalOffsetMicroseconds
            drift = Double(offsetDelta) / Double(last.localReceiveMicroseconds - first.localReceiveMicroseconds) * 1_000_000
        } else {
            drift = 0
        }
        return RemoteClockEstimate(
            roundTripTimeMilliseconds: roundTrip,
            estimatedClockOffsetMilliseconds: offset,
            jitterMilliseconds: jitter,
            driftPartsPerMillion: drift,
            lastSyncTime: lastSyncTime,
            sampleCount: samples.count,
            quality: quality(roundTrip: roundTrip, jitter: jitter)
        )
    }

    func mapRemoteTimeToMaster(remoteMicroseconds: Int64) -> Int64? {
        let current = estimate()
        guard current.quality != .unsynchronized else { return nil }
        return remoteMicroseconds - Int64((current.estimatedClockOffsetMilliseconds * 1_000).rounded())
    }

    func metrics() -> SyncQualityMetrics {
        let current = estimate()
        return SyncQualityMetrics(
            estimatedOffsetMilliseconds: current.estimatedClockOffsetMilliseconds,
            roundTripTimeMilliseconds: current.roundTripTimeMilliseconds,
            jitterMilliseconds: current.jitterMilliseconds,
            driftPartsPerMillion: current.driftPartsPerMillion,
            lastSyncTime: current.lastSyncTime,
            sampleCount: current.sampleCount,
            quality: current.quality
        )
    }

    func reset() {
        samples = []
        lastSyncTime = nil
    }

    private func quality(roundTrip: Double, jitter: Double) -> SyncQuality {
        guard samples.count >= configuration.minimumRounds,
              let lastSyncTime,
              now().timeIntervalSince(lastSyncTime) <= configuration.maximumAgeSeconds
        else { return .unsynchronized }
        if roundTrip <= configuration.excellentMaximumRoundTripMilliseconds,
           jitter <= configuration.excellentMaximumJitterMilliseconds {
            return .excellent
        }
        if roundTrip <= configuration.goodMaximumRoundTripMilliseconds,
           jitter <= configuration.goodMaximumJitterMilliseconds {
            return .good
        }
        return .degraded
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }
}

struct SyncQualityMetrics: Codable, Equatable, Sendable {
    let estimatedOffsetMilliseconds: Double
    let roundTripTimeMilliseconds: Double
    let jitterMilliseconds: Double
    let driftPartsPerMillion: Double
    let lastSyncTime: Date?
    let sampleCount: Int
    let quality: SyncQuality
}

struct CameraSourceClock: Codable, Equatable, Sendable {
    let cameraSourceID: String
    let clockOffsetMilliseconds: Double?
    let roundTripTimeMilliseconds: Double?
    let jitterMilliseconds: Double?
    let syncQuality: SyncQuality
    let lastSyncTime: Date?
}

enum RemotePreviewConnectionState: String, Codable, CaseIterable, Sendable {
    case disconnected
    case connecting
    case connected
    case failed
}

struct RemotePreviewMetadata: Codable, Equatable, Sendable {
    let cameraSourceID: String
    let width: Int
    let height: Int
    let framesPerSecond: Int
    let codec: String
    let transport: String
    let isSimulator: Bool
}

struct RemotePreviewSignalingContract: Codable, Equatable, Sendable {
    let protocolVersion: String
    let sessionID: String
    let offerSDP: String?
    let answerSDP: String?
    let iceCandidates: [String]
}

protocol RemotePreviewProvider: Sendable {
    func connectionState() async -> RemotePreviewConnectionState
    func previewMetadata() async throws -> RemotePreviewMetadata
    func connect() async throws
    func disconnect() async
}

enum KwilsEdgeSimulatorError: Error, Equatable {
    case offline
    case disconnected
    case alreadyRecording
    case notRecording
}

enum KwilsEdgeSimulatorAvailability: Equatable, Sendable {
    case online
    case offline
    case disconnected
}

actor KwilsEdgeSimulator: CameraSourceProvider, RemotePreviewProvider, EdgeControlTransport, EdgeClockExchangeProviding {
    struct Configuration: Equatable, Sendable {
        var oneWayLatencyMilliseconds: Double
        var jitterMilliseconds: Double
        var clockOffsetMilliseconds: Double
        var clockDriftPartsPerMillion: Double
        var batteryLevel: Int
        var storageAvailableBytes: Int64
        var thermalWarning: Bool
        var disconnectEveryCommandCount: Int?

        static let standard = Configuration(
            oneWayLatencyMilliseconds: 12,
            jitterMilliseconds: 1,
            clockOffsetMilliseconds: 18,
            clockDriftPartsPerMillion: 8,
            batteryLevel: 82,
            storageAvailableBytes: 32_000_000_000,
            thermalWarning: false,
            disconnectEveryCommandCount: nil
        )
    }

    private let sourceID = "kwils-edge-simulator-camera"
    private var configuration: Configuration
    private var connected = true
    private var offline = false
    private var recording = false
    private var heartbeatCount = 0
    private var commandCount = 0
    private var commandResponses: [UUID: EdgeCommandResponse] = [:]
    private let originLocalMicroseconds: Int64

    init(
        configuration: Configuration = .standard,
        availability: KwilsEdgeSimulatorAvailability = .online
    ) {
        self.configuration = configuration
        switch availability {
        case .online:
            connected = true
            offline = false
        case .offline:
            connected = false
            offline = true
        case .disconnected:
            connected = false
            offline = false
        }
        originLocalMicroseconds = Self.monotonicMicroseconds
    }

    func availableSources() async -> [CameraSource] {
        [CameraSource(
            id: sourceID,
            name: "Kwils Edge Simulator",
            type: .mock,
            role: .auxiliary,
            connectionState: offline ? .failed : (connected ? .ready : .disconnected)
        )]
    }

    func connectionState() async -> RemotePreviewConnectionState {
        offline ? .failed : (connected ? .connected : .disconnected)
    }

    func previewMetadata() async throws -> RemotePreviewMetadata {
        guard !offline else { throw KwilsEdgeSimulatorError.offline }
        guard connected else { throw KwilsEdgeSimulatorError.disconnected }
        return RemotePreviewMetadata(
            cameraSourceID: sourceID,
            width: 1280,
            height: 720,
            framesPerSecond: 30,
            codec: "H264",
            transport: "simulated-metadata-only",
            isSimulator: true
        )
    }

    func connect() async throws {
        guard !offline else { throw KwilsEdgeSimulatorError.offline }
        connected = true
    }

    func connect(host: String, port: UInt16) async throws {
        try await connect()
    }

    func disconnect() async {
        connected = false
        recording = false
    }

    func heartbeat() throws -> Int {
        guard !offline else { throw KwilsEdgeSimulatorError.offline }
        guard connected else { throw KwilsEdgeSimulatorError.disconnected }
        heartbeatCount += 1
        return heartbeatCount
    }

    func startRecording() throws {
        guard !offline else { throw KwilsEdgeSimulatorError.offline }
        guard connected else { throw KwilsEdgeSimulatorError.disconnected }
        guard !recording else { throw KwilsEdgeSimulatorError.alreadyRecording }
        recording = true
    }

    func stopRecording() throws {
        guard !offline else { throw KwilsEdgeSimulatorError.offline }
        guard connected else { throw KwilsEdgeSimulatorError.disconnected }
        guard recording else { throw KwilsEdgeSimulatorError.notRecording }
        recording = false
    }

    func status() -> RemoteDeviceStatus {
        RemoteDeviceStatus(
            deviceId: sourceID,
            name: "Kwils Edge Simulator",
            firmwareVersion: "simulator-1",
            capabilities: ["preview_metadata", "record_control", "clock_exchange", "heartbeat"],
            connectionState: offline ? .failed : (connected ? .ready : .disconnected),
            isRecording: recording,
            batteryLevel: configuration.batteryLevel,
            temperatureCelsius: configuration.thermalWarning ? 80 : 42,
            storageAvailableBytes: configuration.storageAvailableBytes,
            signalStrength: nil,
            resolution: "1280x720",
            framesPerSecond: 30,
            latencyMilliseconds: Int(configuration.oneWayLatencyMilliseconds * 2),
            clockOffsetMilliseconds: nil,
            lastSeen: Date()
        )
    }

    func exchangeClock(localSendMicroseconds: Int64) throws -> RemoteClockExchange {
        guard !offline else { throw KwilsEdgeSimulatorError.offline }
        guard connected else { throw KwilsEdgeSimulatorError.disconnected }
        let jitter = configuration.jitterMilliseconds
        let firstDelay = max(0, configuration.oneWayLatencyMilliseconds + jitter) * 1_000
        let secondDelay = max(0, configuration.oneWayLatencyMilliseconds - jitter) * 1_000
        let remoteReceiveLocalTime = localSendMicroseconds + Int64(firstDelay.rounded())
        let remoteReceive = remoteTime(forLocalMicroseconds: remoteReceiveLocalTime)
        let remoteSend = remoteReceive + 500
        let localReceive = remoteReceiveLocalTime + 500 + Int64(secondDelay.rounded())
        return RemoteClockExchange(
            localSendMicroseconds: localSendMicroseconds,
            remoteReceiveMicroseconds: remoteReceive,
            remoteSendMicroseconds: remoteSend,
            localReceiveMicroseconds: localReceive
        )
    }

    func send(_ command: EdgeCommand) throws -> EdgeCommandResponse {
        guard !offline else { throw KwilsEdgeSimulatorError.offline }
        guard connected else { throw KwilsEdgeSimulatorError.disconnected }
        if let existing = commandResponses[command.commandId] { return existing }
        commandCount += 1
        if let interval = configuration.disconnectEveryCommandCount,
           interval > 0, commandCount.isMultiple(of: interval) {
            connected = false
            throw KwilsEdgeSimulatorError.disconnected
        }
        switch command.name {
        case .startCapture:
            recording = true
        case .stopCapture:
            recording = false
        default:
            break
        }
        let response = EdgeCommandResponse(
            commandId: command.commandId,
            status: .completed,
            errorCode: nil,
            deviceTimestampMicroseconds: remoteTime(forLocalMicroseconds: Self.monotonicMicroseconds)
        )
        commandResponses[command.commandId] = response
        return response
    }

    func updateConfiguration(_ configuration: Configuration) {
        self.configuration = configuration
    }

    func setAvailability(_ availability: KwilsEdgeSimulatorAvailability) {
        switch availability {
        case .online:
            offline = false
            connected = true
        case .offline:
            offline = true
            connected = false
            recording = false
        case .disconnected:
            offline = false
            connected = false
            recording = false
        }
    }

    func availability() -> KwilsEdgeSimulatorAvailability {
        if offline { return .offline }
        return connected ? .online : .disconnected
    }

    private func remoteTime(forLocalMicroseconds local: Int64) -> Int64 {
        let elapsed = local - originLocalMicroseconds
        let drift = Double(elapsed) * configuration.clockDriftPartsPerMillion / 1_000_000
        return local
            + Int64((configuration.clockOffsetMilliseconds * 1_000).rounded())
            + Int64(drift.rounded())
    }

    static var monotonicMicroseconds: Int64 {
        Int64((ProcessInfo.processInfo.systemUptime * 1_000_000).rounded())
    }
}
