import CoreMedia
import CoreVideo
import Foundation
import ImageIO

enum PerceptionImageOrientation: String, Codable, CaseIterable, Sendable {
    case up
    case right
    case down
    case left

    init(rotationAngle: CGFloat) {
        let normalized = Int(rotationAngle.rounded()).quotientAndRemainder(dividingBy: 360).remainder
        switch normalized < 0 ? normalized + 360 : normalized {
        case 45..<135: self = .right
        case 135..<225: self = .down
        case 225..<315: self = .left
        default: self = .up
        }
    }

    func cgImageOrientation(mirrored: Bool) -> CGImagePropertyOrientation {
        switch (self, mirrored) {
        case (.up, false): .up
        case (.up, true): .upMirrored
        case (.right, false): .right
        case (.right, true): .rightMirrored
        case (.down, false): .down
        case (.down, true): .downMirrored
        case (.left, false): .left
        case (.left, true): .leftMirrored
        }
    }
}

struct CapturedVideoFrame: @unchecked Sendable {
    let pixelBuffer: CVPixelBuffer
    let presentationTime: CMTime
    let orientation: PerceptionImageOrientation
    let mirrored: Bool
    let cameraID: String

    var pixelWidth: Int { CVPixelBufferGetWidth(pixelBuffer) }
    var pixelHeight: Int { CVPixelBufferGetHeight(pixelBuffer) }
}

struct PerceptionFrame: @unchecked Sendable {
    let captured: CapturedVideoFrame
    let timestamp: SessionTimelineTimestamp
}

struct PerceptionFeatureConfiguration: Equatable, Sendable {
    var playerTrackingEnabled = false
    var poseEnabled = false
    var shuttleEnabled = false
    var overlayEnabled = true
    var captureFramesPerSecond = 30

    var hasInferenceWork: Bool {
        playerTrackingEnabled || poseEnabled || shuttleEnabled
    }
}

enum PerceptionThermalState: String, Codable, CaseIterable, Sendable {
    case nominal
    case fair
    case serious
    case critical
}

enum DevicePerformanceTier: String, Codable, Sendable {
    case constrained
    case standard
    case high
}

struct InferenceBudget: Equatable, Sendable {
    let poseFramesPerSecond: Double
    let shuttleFramesPerSecond: Double
    let overlayFramesPerSecond: Double
    let thermalState: PerceptionThermalState
    let isReduced: Bool
    let statusMessage: String

    var maximumInferenceFramesPerSecond: Double {
        max(poseFramesPerSecond, shuttleFramesPerSecond)
    }

    static let inactive = InferenceBudget(
        poseFramesPerSecond: 0,
        shuttleFramesPerSecond: 0,
        overlayFramesPerSecond: 0,
        thermalState: .nominal,
        isReduced: false,
        statusMessage: "AI 已关闭"
    )
}

struct FrameInferenceMetrics: Codable, Equatable, Sendable {
    let captureFramesPerSecond: Double
    let requestedInferenceFramesPerSecond: Double
    let actualInferenceFramesPerSecond: Double
    let averageLatencyMilliseconds: Double
    let p95LatencyMilliseconds: Double
    let droppedInferenceFrames: Int
    let completedInferenceFrames: Int

    static let zero = FrameInferenceMetrics(
        captureFramesPerSecond: 0,
        requestedInferenceFramesPerSecond: 0,
        actualInferenceFramesPerSecond: 0,
        averageLatencyMilliseconds: 0,
        p95LatencyMilliseconds: 0,
        droppedInferenceFrames: 0,
        completedInferenceFrames: 0
    )
}

struct NormalizedRect: Codable, Equatable, Hashable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init(_ rect: CGRect) {
        self.init(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.width),
            height: Double(rect.height)
        )
    }

    var cgRect: CGRect {
        CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
    }

    var center: NormalizedPoint {
        NormalizedPoint(x: x + width / 2, y: y + height / 2)
    }

    var area: Double { max(0, width) * max(0, height) }

    func intersectionOverUnion(with other: NormalizedRect) -> Double {
        let intersection = cgRect.intersection(other.cgRect)
        guard !intersection.isNull else { return 0 }
        let intersectionArea = Double(intersection.width * intersection.height)
        let union = area + other.area - intersectionArea
        return union > 0 ? intersectionArea / union : 0
    }
}

struct PlayerPoseObservation: Codable, Equatable, Sendable {
    let timestamp: SessionTimelineTimestamp
    let boundingBox: NormalizedRect
    let joints: [PoseJoint]
    let confidence: Double
    let modelVersion: String
}

struct TrackedPlayerPose: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let timestamp: SessionTimelineTimestamp
    let boundingBox: NormalizedRect
    let joints: [PoseJoint]
    let confidence: Double
}

enum ShuttleTrackingState: String, Codable, CaseIterable, Sendable {
    case searching
    case detected
    case tracking
    case weak
    case lost
}

struct TrackedShuttleObservation: Codable, Equatable, Sendable {
    let timestamp: SessionTimelineTimestamp
    let position: NormalizedPoint?
    let velocity: NormalizedPoint?
    let confidence: Double
    let state: ShuttleTrackingState
    let trail: [NormalizedPoint]

    var hasReliablePosition: Bool {
        (state == .detected || state == .tracking) && position != nil
    }

    static func searching(at timestamp: SessionTimelineTimestamp = .zero) -> TrackedShuttleObservation {
        TrackedShuttleObservation(
            timestamp: timestamp,
            position: nil,
            velocity: nil,
            confidence: 0,
            state: .searching,
            trail: []
        )
    }
}

struct PoseOverlaySegment: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let playerID: String
    let start: NormalizedPoint
    let end: NormalizedPoint
}

struct PerceptionOverlayState: Equatable, Sendable {
    let timestamp: SessionTimelineTimestamp
    let imageWidth: Int
    let imageHeight: Int
    let players: [TrackedPlayerPose]
    let poseSegments: [PoseOverlaySegment]
    let shuttle: TrackedShuttleObservation
    let calibration: CourtCalibration?

    static let empty = PerceptionOverlayState(
        timestamp: .zero,
        imageWidth: 1,
        imageHeight: 1,
        players: [],
        poseSegments: [],
        shuttle: .searching(),
        calibration: nil
    )
}

enum PerceptionRuntimeStatus: Equatable, Sendable {
    case inactive
    case ready
    case running
    case reduced(String)
    case unavailable(String)
    case failed(String)

    var displayText: String {
        switch self {
        case .inactive: "AI 关闭"
        case .ready: "AI 就绪"
        case .running: "AI 运行中"
        case .reduced: "AI 性能已降低 · 录像不受影响"
        case .unavailable(let message), .failed(let message): message
        }
    }
}

struct CourtCalibrationFrame: Identifiable, Sendable {
    let id = UUID()
    let imageURL: URL
    let cameraID: String
    let imageWidth: Int
    let imageHeight: Int
}
