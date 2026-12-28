import Foundation

struct AIModelDescriptor: Codable, Hashable, Sendable {
    let identifier: String
    let version: String
}

struct AIFrameInput: Codable, Hashable, Sendable {
    let encodedFrame: Data
    let pixelWidth: Int
    let pixelHeight: Int
    let encoding: String
    let timestamp: SessionTimelineTimestamp
}

struct AIModelOutput: Codable, Hashable, Sendable {
    let modelVersion: String
    let confidence: Double?
    let metadata: [String: String]
}

protocol AIModelRuntime: Sendable {
    func infer(model: AIModelDescriptor, input: AIFrameInput) async throws -> AIModelOutput
}

struct NormalizedPoint: Codable, Hashable, Sendable {
    let x: Double
    let y: Double
}

struct PoseJoint: Codable, Hashable, Sendable {
    let name: String
    let position: NormalizedPoint
    let confidence: Double
}

struct PoseObservation: Codable, Hashable, Sendable {
    let timestamp: SessionTimelineTimestamp
    let joints: [PoseJoint]
    let confidence: Double
    let modelVersion: String
}

struct ShuttleObservation: Codable, Hashable, Sendable {
    let timestamp: SessionTimelineTimestamp
    let position: NormalizedPoint
    let confidence: Double
    let modelVersion: String
}

struct ActionClassification: Codable, Hashable, Sendable {
    let timestamp: SessionTimelineTimestamp
    let label: String
    let confidence: Double
    let modelVersion: String
}

protocol PoseProvider: Sendable {
    func detectPose(in frame: AIFrameInput) async throws -> PoseObservation?
}

protocol ShuttleDetectionProvider: Sendable {
    func detectShuttle(in frame: AIFrameInput) async throws -> ShuttleObservation?
}

protocol ActionClassifierProvider: Sendable {
    func classifyAction(in frame: AIFrameInput) async throws -> ActionClassification?
}
