import Foundation

struct KwilsDeviceProtocolVersion: Codable, Hashable, Comparable, Sendable {
    let major: Int
    let minor: Int

    init(major: Int, minor: Int) {
        self.major = max(0, major)
        self.minor = max(0, minor)
    }

    init?(_ wireValue: String) {
        let components = wireValue.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count == 2,
              let major = Int(components[0]),
              let minor = Int(components[1]),
              major >= 0,
              minor >= 0 else { return nil }
        self.init(major: major, minor: minor)
    }

    var wireValue: String { "\(major).\(minor)" }

    static func < (lhs: KwilsDeviceProtocolVersion, rhs: KwilsDeviceProtocolVersion) -> Bool {
        (lhs.major, lhs.minor) < (rhs.major, rhs.minor)
    }
}

enum DeviceCapability: String, Codable, CaseIterable, Hashable, Sendable {
    case record
    case preview
    case pause
    case clockSync = "clock_sync"
    case multiCamera = "multi_camera"
    case remoteSettings = "remote_settings"
    case healthTelemetry = "health_telemetry"
    case opticalZoom = "optical_zoom"
    case onDeviceStorage = "on_device_storage"
    case remoteControl = "remote_control"
    case timecode
}

struct DeviceCapabilities: Codable, Hashable, Sendable {
    let values: [DeviceCapability]

    init(_ values: some Sequence<DeviceCapability>) {
        self.values = Array(Set(values)).sorted { $0.rawValue < $1.rawValue }
    }

    init(wireValues: [String]) {
        self.init(wireValues.compactMap { value in
            switch value.trimmingCharacters(in: .whitespacesAndNewlines) {
            case "clockSync", "timecode": .clockSync
            case "multiCamera": .multiCamera
            case "remoteControl", "remoteSettings": .remoteSettings
            case "healthTelemetry": .healthTelemetry
            case "opticalZoom": .opticalZoom
            case "onDeviceStorage": .onDeviceStorage
            default: DeviceCapability(rawValue: value)
            }
        })
    }

    func supports(_ capability: DeviceCapability) -> Bool {
        values.contains(capability)
    }

    var wireValues: [String] { values.map(\.rawValue) }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(wireValues: try container.decode([String].self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wireValues)
    }
}

enum DeviceProtocolCompatibility: String, Codable, Hashable, Sendable {
    case compatible
    case unsupportedMajor = "unsupported_major"

    static func evaluate(
        client: KwilsDeviceProtocolVersion,
        device: KwilsDeviceProtocolVersion
    ) -> DeviceProtocolCompatibility {
        client.major == device.major ? .compatible : .unsupportedMajor
    }
}

enum DeviceHandshakePhase: String, Codable, CaseIterable, Hashable, Sendable {
    case discovered
    case protocolNegotiated = "protocol_negotiated"
    case capabilitiesReceived = "capabilities_received"
    case authenticating
    case ready
    case incompatible

    func canTransition(to next: DeviceHandshakePhase) -> Bool {
        switch (self, next) {
        case (.discovered, .protocolNegotiated),
             (.discovered, .incompatible),
             (.protocolNegotiated, .capabilitiesReceived),
             (.protocolNegotiated, .incompatible),
             (.capabilitiesReceived, .authenticating),
             (.capabilitiesReceived, .ready),
             (.authenticating, .ready):
            true
        default:
            false
        }
    }
}

enum DeviceAuthenticationRequirement: String, Codable, Hashable, Sendable {
    case required
    case notRequired = "not_required"
}

struct DeviceHandshake: Codable, Hashable, Sendable {
    let deviceId: String
    let protocolVersion: KwilsDeviceProtocolVersion
    let capabilities: DeviceCapabilities
    let authentication: DeviceAuthenticationRequirement
    let phase: DeviceHandshakePhase
}

enum RemoteDeviceConnectionState: String, Codable, CaseIterable, Sendable {
    case discovered
    case connecting
    case authenticating
    case synchronizingClock = "synchronizing_clock"
    case ready
    case degraded
    case reconnecting
    case offline
    case incompatible
    case failed
}

enum EdgeCommandName: String, Codable, CaseIterable, Sendable {
    case getStatus = "get_status"
    case prepareCapture = "prepare_capture"
    case startCapture = "start_capture"
    case pauseCapture = "pause_capture"
    case resumeCapture = "resume_capture"
    case stopCapture = "stop_capture"
    case markHighlight = "mark_highlight"
    case setCaptureProfile = "set_capture_profile"
    case setCameraRole = "set_camera_role"
    case ping
    case syncClock = "sync_clock"

    var requiresIdempotency: Bool {
        switch self {
        case .prepareCapture, .startCapture, .pauseCapture, .resumeCapture,
             .stopCapture, .markHighlight, .setCaptureProfile, .setCameraRole:
            true
        case .getStatus, .ping, .syncClock:
            false
        }
    }
}

struct EdgeCommand: Codable, Equatable, Sendable {
    let commandId: UUID
    let sessionId: UUID?
    let timestamp: SessionTime
    let name: EdgeCommandName
    let payload: [String: String]

    init(
        commandId: UUID = UUID(),
        sessionId: UUID? = nil,
        timestamp: SessionTime,
        name: EdgeCommandName,
        payload: [String: String] = [:]
    ) {
        self.commandId = commandId
        self.sessionId = sessionId
        self.timestamp = timestamp
        self.name = name
        self.payload = payload
    }
}

enum EdgeCommandResponseStatus: String, Codable, Sendable {
    case accepted
    case completed
    case rejected
    case failed
}

struct EdgeCommandResponse: Codable, Equatable, Sendable {
    let commandId: UUID
    let status: EdgeCommandResponseStatus
    let errorCode: String?
    let deviceTimestampMicroseconds: Int64
}

protocol EdgeControlTransport: Sendable {
    func connect(host: String, port: UInt16) async throws
    func disconnect() async
    func send(_ command: EdgeCommand) async throws -> EdgeCommandResponse
}

protocol EdgeAuthenticationService: Sendable {
    func authenticate(deviceId: String, using transport: any EdgeControlTransport) async throws
}
