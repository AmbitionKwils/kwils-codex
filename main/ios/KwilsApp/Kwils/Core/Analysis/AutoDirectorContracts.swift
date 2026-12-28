import Foundation

enum DirectorTransition: String, Codable, CaseIterable, Hashable, Sendable {
    case cut
    case smoothCrop = "smooth_crop"
    case hold
}

enum DirectorDecisionReason: String, Codable, CaseIterable, Hashable, Sendable {
    case courtOverview = "court_overview"
    case rallyTracking = "rally_tracking"
    case playerAction = "player_action"
    case shuttleTrajectory = "shuttle_trajectory"
    case primaryCameraUnavailable = "primary_camera_unavailable"
    case operatorOverride = "operator_override"
}

struct DirectorDecision: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let timestamp: SessionTime
    let sourceCameraId: String
    let cropRect: NormalizedRect?
    let reason: DirectorDecisionReason
    let confidence: Double
    let transition: DirectorTransition

    init(
        id: UUID = UUID(),
        timestamp: SessionTime,
        sourceCameraId: String,
        cropRect: NormalizedRect? = nil,
        reason: DirectorDecisionReason,
        confidence: Double,
        transition: DirectorTransition
    ) {
        self.id = id
        self.timestamp = timestamp
        self.sourceCameraId = sourceCameraId
        self.cropRect = cropRect
        self.reason = reason
        self.confidence = min(max(confidence, 0), 1)
        self.transition = transition
    }
}

struct DirectorTimeline: Codable, Hashable, Sendable {
    let sessionId: UUID
    let version: String
    let decisions: [DirectorDecision]

    init(sessionId: UUID, version: String, decisions: [DirectorDecision]) {
        self.sessionId = sessionId
        self.version = version
        self.decisions = decisions.sorted {
            if $0.timestamp == $1.timestamp { return $0.id.uuidString < $1.id.uuidString }
            return $0.timestamp < $1.timestamp
        }
    }
}

protocol AutoDirector: Sendable {
    func decide(
        at timestamp: SessionTime,
        court: CourtCalibration?,
        players: [TrackedPlayerPose],
        shuttle: TrackedShuttleObservation?,
        cameras: [CameraSourceState]
    ) async -> DirectorDecision?
}
