import CoreImage
import CoreML
import Foundation
import UIKit
import Vision

protocol PerceptionFrameEncoding: Sendable {
    func encode(_ frame: PerceptionFrame, compressionQuality: CGFloat) throws -> AIFrameInput
}

protocol MultiPlayerPoseProviding: PoseProvider {
    func detectPlayerPoses(in frame: AIFrameInput) async throws -> [PlayerPoseObservation]
}

final class VisionPoseProvider: MultiPlayerPoseProviding, @unchecked Sendable {
    static let modelVersion = "apple-vision-human-body-pose-v1"

    func detectPose(in frame: AIFrameInput) async throws -> PoseObservation? {
        guard let first = try await detectPlayerPoses(in: frame).first else { return nil }
        return PoseObservation(
            timestamp: first.timestamp,
            joints: first.joints,
            confidence: first.confidence,
            modelVersion: first.modelVersion
        )
    }

    func detectPlayerPoses(in frame: AIFrameInput) async throws -> [PlayerPoseObservation] {
        let request = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(data: frame.encodedFrame, orientation: .up)
        try handler.perform([request])
        return try (request.results ?? []).prefix(4).compactMap { observation in
            let points = try observation.recognizedPoints(.all)
            let joints = Self.jointMap.compactMap { joint, name -> PoseJoint? in
                guard let point = points[joint], point.confidence >= 0.2 else { return nil }
                return PoseJoint(
                    name: name,
                    position: NormalizedPoint(x: Double(point.location.x), y: Double(1 - point.location.y)),
                    confidence: Double(point.confidence)
                )
            }
            guard joints.count >= 5 else { return nil }
            let xs = joints.map(\.position.x)
            let ys = joints.map(\.position.y)
            let padding = 0.025
            let minX = max(0, (xs.min() ?? 0) - padding)
            let minY = max(0, (ys.min() ?? 0) - padding)
            let maxX = min(1, (xs.max() ?? 1) + padding)
            let maxY = min(1, (ys.max() ?? 1) + padding)
            let confidence = joints.map(\.confidence).reduce(0, +) / Double(joints.count)
            return PlayerPoseObservation(
                timestamp: frame.timestamp,
                boundingBox: NormalizedRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY),
                joints: joints,
                confidence: confidence,
                modelVersion: Self.modelVersion
            )
        }
    }

    private static let jointMap: [(VNHumanBodyPoseObservation.JointName, String)] = [
        (.nose, "nose"),
        (.neck, "neck"),
        (.root, "root"),
        (.leftShoulder, "left_shoulder"),
        (.leftElbow, "left_elbow"),
        (.leftWrist, "left_wrist"),
        (.rightShoulder, "right_shoulder"),
        (.rightElbow, "right_elbow"),
        (.rightWrist, "right_wrist"),
        (.leftHip, "left_hip"),
        (.leftKnee, "left_knee"),
        (.leftAnkle, "left_ankle"),
        (.rightHip, "right_hip"),
        (.rightKnee, "right_knee"),
        (.rightAnkle, "right_ankle"),
    ]
}

struct ShuttleModelValidationManifest: Codable, Equatable, Sendable {
    let identifier: String
    let version: String
    let validationStatus: String
    let acceptedLabels: [String]

    var isApproved: Bool {
        validationStatus == "approved" && !version.isEmpty && !acceptedLabels.isEmpty
    }
}

enum ShuttleDetectionProviderError: LocalizedError {
    case modelUnavailable
    case modelNotApproved
    case invalidFrame

    var errorDescription: String? {
        switch self {
        case .modelUnavailable: "羽毛球检测模型未安装。"
        case .modelNotApproved: "羽毛球检测模型尚未通过正式验收。"
        case .invalidFrame: "当前视频帧无法用于羽毛球检测。"
        }
    }
}

final class CoreMLShuttleDetectionProvider: ShuttleDetectionProvider, @unchecked Sendable {
    let descriptor: AIModelDescriptor
    private let visionModel: VNCoreMLModel
    private let acceptedLabels: Set<String>

    init(bundle: Bundle = .main) throws {
        guard let modelURL = bundle.url(forResource: "ShuttleDetector", withExtension: "mlmodelc") else {
            throw ShuttleDetectionProviderError.modelUnavailable
        }
        guard let manifestURL = bundle.url(forResource: "ShuttleDetector", withExtension: "validation.json") else {
            throw ShuttleDetectionProviderError.modelNotApproved
        }
        let manifest = try JSONDecoder().decode(
            ShuttleModelValidationManifest.self,
            from: Data(contentsOf: manifestURL)
        )
        guard manifest.isApproved else { throw ShuttleDetectionProviderError.modelNotApproved }

        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        let model = try MLModel(contentsOf: modelURL, configuration: configuration)
        visionModel = try VNCoreMLModel(for: model)
        descriptor = AIModelDescriptor(identifier: manifest.identifier, version: manifest.version)
        acceptedLabels = Set(manifest.acceptedLabels.map { $0.lowercased() })
    }

    func detectShuttle(in frame: AIFrameInput) async throws -> ShuttleObservation? {
        let request = VNCoreMLRequest(model: visionModel)
        request.imageCropAndScaleOption = .scaleFit
        let handler = VNImageRequestHandler(data: frame.encodedFrame, orientation: .up)
        try handler.perform([request])
        let candidates = (request.results as? [VNRecognizedObjectObservation]) ?? []
        let best = candidates
            .filter { observation in
                guard let label = observation.labels.first?.identifier.lowercased() else { return false }
                return acceptedLabels.contains(label)
            }
            .max { $0.confidence < $1.confidence }
        guard let best else { return nil }
        return ShuttleObservation(
            timestamp: frame.timestamp,
            position: NormalizedPoint(x: Double(best.boundingBox.midX), y: Double(1 - best.boundingBox.midY)),
            confidence: Double(best.confidence),
            modelVersion: descriptor.version
        )
    }
}

/// One-shot court framing assist on a live preview frame. Bounding boxes use
/// Vision's normalized, bottom-left-origin space, matching the overlays that
/// already consume `CourtStatus.box`.
struct CourtRegionObservation: Equatable, Sendable {
    let boundingBox: CGRect
    let confidence: Double
}

/// Vision and Core ML stay behind these adapters (Phase 3 AI pipeline rule).
/// Callers must treat a thrown error as "no assist available": it can never
/// fail, pause, or stop capture.
protocol CourtRegionProviding: Sendable {
    func detectCourtRegion(in pixelBuffer: CVPixelBuffer) throws -> CourtRegionObservation?
}

protocol PersonRegionProviding: Sendable {
    func detectPersonRegions(in pixelBuffer: CVPixelBuffer) throws -> [CGRect]
}

final class VisionCourtRegionProvider: CourtRegionProviding, @unchecked Sendable {
    static let modelVersion = "apple-vision-rectangles-v1"

    func detectCourtRegion(in pixelBuffer: CVPixelBuffer) throws -> CourtRegionObservation? {
        let request = VNDetectRectanglesRequest()
        request.minimumConfidence = 0.45
        request.minimumAspectRatio = 0.3
        request.maximumObservations = 6
        try VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up).perform([request])
        let largest = (request.results ?? []).max {
            $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
        }
        guard let largest else { return nil }
        return CourtRegionObservation(boundingBox: largest.boundingBox, confidence: Double(largest.confidence))
    }
}

final class VisionPersonRegionProvider: PersonRegionProviding, @unchecked Sendable {
    static let modelVersion = "apple-vision-human-rectangles-v1"

    func detectPersonRegions(in pixelBuffer: CVPixelBuffer) throws -> [CGRect] {
        let request = VNDetectHumanRectanglesRequest()
        request.upperBodyOnly = false
        try VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up).perform([request])
        return (request.results ?? []).map(\.boundingBox)
    }
}

final class PerceptionFrameEncoder: PerceptionFrameEncoding, @unchecked Sendable {
    enum EncodingError: Error {
        case unableToEncode
    }

    private let context = CIContext(options: [.useSoftwareRenderer: false])

    func encode(_ frame: PerceptionFrame, compressionQuality: CGFloat = 0.82) throws -> AIFrameInput {
        let orientation = frame.captured.orientation.cgImageOrientation(mirrored: frame.captured.mirrored)
        let image = CIImage(cvPixelBuffer: frame.captured.pixelBuffer).oriented(orientation)
        guard let cgImage = context.createCGImage(image, from: image.extent),
              let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: compressionQuality)
        else {
            throw EncodingError.unableToEncode
        }
        return AIFrameInput(
            encodedFrame: data,
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            encoding: "jpeg",
            timestamp: frame.timestamp
        )
    }
}

struct PlayerTracker: Sendable {
    struct Configuration: Equatable, Sendable {
        let maximumPlayers: Int
        let maximumCenterDistance: Double
        let maximumGapSeconds: TimeInterval

        static let standard = Configuration(
            maximumPlayers: 4,
            maximumCenterDistance: 0.25,
            maximumGapSeconds: 1
        )
    }

    private struct Track: Sendable {
        let id: String
        var observation: PlayerPoseObservation
    }

    let configuration: Configuration
    private var tracks: [Track] = []
    private var nextIdentifier = 1

    init(configuration: Configuration = .standard) {
        self.configuration = configuration
    }

    mutating func reset() {
        tracks = []
        nextIdentifier = 1
    }

    mutating func update(
        observations: [PlayerPoseObservation],
        timestamp: SessionTimelineTimestamp
    ) -> [TrackedPlayerPose] {
        tracks.removeAll {
            timestamp.seconds - $0.observation.timestamp.seconds > configuration.maximumGapSeconds
        }

        var unmatchedTrackIndices = Set(tracks.indices)
        for observation in observations.sorted(by: { $0.confidence > $1.confidence }).prefix(configuration.maximumPlayers) {
            let match = unmatchedTrackIndices
                .map { index -> (index: Int, score: Double) in
                    let track = tracks[index]
                    let distance = Self.distance(track.observation.boundingBox.center, observation.boundingBox.center)
                    let overlapPenalty = 1 - track.observation.boundingBox.intersectionOverUnion(with: observation.boundingBox)
                    return (index, distance + overlapPenalty * 0.08)
                }
                .filter { $0.score <= configuration.maximumCenterDistance }
                .min { $0.score < $1.score }

            if let match {
                tracks[match.index].observation = observation
                unmatchedTrackIndices.remove(match.index)
            } else if tracks.count < configuration.maximumPlayers {
                tracks.append(Track(id: "player-\(nextIdentifier)", observation: observation))
                nextIdentifier += 1
            }
        }

        return tracks
            .filter { timestamp.seconds - $0.observation.timestamp.seconds <= configuration.maximumGapSeconds }
            .map {
                TrackedPlayerPose(
                    id: $0.id,
                    timestamp: $0.observation.timestamp,
                    boundingBox: $0.observation.boundingBox,
                    joints: $0.observation.joints,
                    confidence: $0.observation.confidence
                )
            }
            .sorted { $0.id < $1.id }
    }

    private static func distance(_ first: NormalizedPoint, _ second: NormalizedPoint) -> Double {
        hypot(first.x - second.x, first.y - second.y)
    }
}

struct ShuttleTracker: Sendable {
    struct Configuration: Equatable, Sendable {
        let detectionThreshold: Double
        let weakThreshold: Double
        let maximumWeakFrames: Int
        let maximumTrailPoints: Int

        static let standard = Configuration(
            detectionThreshold: 0.55,
            weakThreshold: 0.3,
            maximumWeakFrames: 2,
            maximumTrailPoints: 18
        )
    }

    let configuration: Configuration
    private var previousObservation: ShuttleObservation?
    private var weakFrames = 0
    private var trail: [NormalizedPoint] = []

    init(configuration: Configuration = .standard) {
        self.configuration = configuration
    }

    mutating func reset() {
        previousObservation = nil
        weakFrames = 0
        trail = []
    }

    mutating func update(
        observation: ShuttleObservation?,
        timestamp: SessionTimelineTimestamp
    ) -> TrackedShuttleObservation {
        guard let observation else {
            weakFrames += 1
            if weakFrames <= configuration.maximumWeakFrames, let previousObservation {
                return TrackedShuttleObservation(
                    timestamp: timestamp,
                    position: previousObservation.position,
                    velocity: nil,
                    confidence: previousObservation.confidence * 0.5,
                    state: .weak,
                    trail: trail
                )
            }
            previousObservation = nil
            trail = []
            return TrackedShuttleObservation(
                timestamp: timestamp,
                position: nil,
                velocity: nil,
                confidence: 0,
                state: .lost,
                trail: []
            )
        }

        guard observation.confidence >= configuration.weakThreshold else {
            return update(observation: nil, timestamp: timestamp)
        }
        let prior = previousObservation
        let delta = prior.map { max(0.000_001, observation.timestamp.seconds - $0.timestamp.seconds) }
        let velocity: NormalizedPoint?
        if let prior, let delta {
            velocity = NormalizedPoint(
                x: (observation.position.x - prior.position.x) / delta,
                y: (observation.position.y - prior.position.y) / delta
            )
        } else {
            velocity = nil
        }
        weakFrames = 0
        previousObservation = observation
        trail.append(observation.position)
        if trail.count > configuration.maximumTrailPoints {
            trail.removeFirst(trail.count - configuration.maximumTrailPoints)
        }
        return TrackedShuttleObservation(
            timestamp: timestamp,
            position: observation.position,
            velocity: velocity,
            confidence: observation.confidence,
            state: prior == nil || observation.confidence < configuration.detectionThreshold ? .detected : .tracking,
            trail: trail
        )
    }
}
