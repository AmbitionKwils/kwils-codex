import Foundation

struct SessionTimelineTimestamp: Codable, Hashable, Comparable, Sendable {
    static let zero = SessionTimelineTimestamp(microseconds: 0)

    let microseconds: Int64

    init(microseconds: Int64) {
        self.microseconds = max(0, microseconds)
    }

    init(seconds: TimeInterval) {
        self.init(microseconds: Int64((max(0, seconds) * 1_000_000).rounded()))
    }

    var seconds: TimeInterval {
        TimeInterval(microseconds) / 1_000_000
    }

    static func < (lhs: SessionTimelineTimestamp, rhs: SessionTimelineTimestamp) -> Bool {
        lhs.microseconds < rhs.microseconds
    }
}

enum SessionEventType: String, Codable, CaseIterable, Hashable, Sendable {
    case sessionStarted = "session_started"
    case sessionEnded = "session_ended"
    case rallyStarted = "rally_started"
    case rallyEnded = "rally_ended"
    case manualHighlight = "manual_highlight"
    case playerDetected = "player_detected"
    case playerLost = "player_lost"
    case shuttleDetected = "shuttle_detected"
    case shuttleLost = "shuttle_lost"
    case scoreChanged = "score_changed"
    case smashCandidate = "smash_candidate"
    case deviceConnected = "device_connected"
    case deviceDisconnected = "device_disconnected"
    case recordingInterrupted = "recording_interrupted"
}

enum SessionEventSource: String, Codable, CaseIterable, Hashable, Sendable {
    case capture
    case user
    case device
    case poseProvider = "pose_provider"
    case shuttleProvider = "shuttle_provider"
    case actionClassifier = "action_classifier"
    case scorekeeper
    case backend
    case system
}

struct SessionEvent: Identifiable, Codable, Hashable, Sendable {
    let sessionId: UUID
    let eventId: UUID
    let timestamp: SessionTimelineTimestamp
    let type: SessionEventType
    let source: SessionEventSource
    let confidence: Double?
    let metadata: [String: String]

    var id: UUID { eventId }

    init(
        sessionId: UUID,
        eventId: UUID = UUID(),
        timestamp: SessionTimelineTimestamp,
        type: SessionEventType,
        source: SessionEventSource,
        confidence: Double? = nil,
        metadata: [String: String] = [:]
    ) {
        self.sessionId = sessionId
        self.eventId = eventId
        self.timestamp = timestamp
        self.type = type
        self.source = source
        self.confidence = confidence
        self.metadata = metadata
    }
}
