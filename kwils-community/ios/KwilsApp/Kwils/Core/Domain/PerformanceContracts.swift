import Foundation

struct PerformanceBudget: Codable, Equatable, Sendable {
    let identifier: String
    let version: String
    let minimumCaptureFPS: Double?
    let maximumRecordingDroppedFrames: Int?
    let minimumAIInferenceFPS: Double?
    let maximumAIInferenceLatencyMilliseconds: Double?
    let maximumPreviewLatencyMilliseconds: Double?
    let maximumRemoteClockOffsetMilliseconds: Double?
    let maximumRemoteClockJitterMilliseconds: Double?
    let maximumCPUPercent: Double?
    let maximumMemoryBytes: Int64?
    let minimumUploadThroughputMbps: Double?
}

struct PerformanceReport: Codable, Equatable, Sendable {
    let sessionId: UUID?
    let measuredFrom: Date
    let measuredUntil: Date
    let captureFPS: Double
    let recordingDroppedFrames: Int
    let aiInducedRecordingDroppedFrames: Int
    let aiInferenceFPS: Double
    let aiInferenceLatencyMilliseconds: Double
    let previewLatencyMilliseconds: Double
    let remoteClockOffsetMilliseconds: Double
    let remoteClockJitterMilliseconds: Double
    let cpuPercent: Double
    let memoryBytes: Int64
    let thermalState: PerceptionThermalState
    let uploadThroughputMbps: Double

    var hasP0CaptureRegression: Bool {
        aiInducedRecordingDroppedFrames > 0
    }

    func evaluate(against budget: PerformanceBudget) -> [PerformanceBreach] {
        var breaches: [PerformanceBreach] = []
        if hasP0CaptureRegression {
            breaches.append(.init(metric: .aiInducedRecordingDroppedFrames, severity: .p0))
        }
        if let minimum = budget.minimumCaptureFPS, captureFPS < minimum {
            breaches.append(.init(metric: .captureFPS, severity: .warning))
        }
        if let maximum = budget.maximumRecordingDroppedFrames, recordingDroppedFrames > maximum {
            breaches.append(.init(metric: .recordingDroppedFrames, severity: .warning))
        }
        if let minimum = budget.minimumAIInferenceFPS, aiInferenceFPS < minimum {
            breaches.append(.init(metric: .aiInferenceFPS, severity: .warning))
        }
        if let maximum = budget.maximumAIInferenceLatencyMilliseconds, aiInferenceLatencyMilliseconds > maximum {
            breaches.append(.init(metric: .aiInferenceLatency, severity: .warning))
        }
        if let maximum = budget.maximumPreviewLatencyMilliseconds, previewLatencyMilliseconds > maximum {
            breaches.append(.init(metric: .previewLatency, severity: .warning))
        }
        if let maximum = budget.maximumRemoteClockOffsetMilliseconds, abs(remoteClockOffsetMilliseconds) > maximum {
            breaches.append(.init(metric: .remoteClockOffset, severity: .warning))
        }
        if let maximum = budget.maximumRemoteClockJitterMilliseconds, remoteClockJitterMilliseconds > maximum {
            breaches.append(.init(metric: .remoteClockJitter, severity: .warning))
        }
        if let maximum = budget.maximumCPUPercent, cpuPercent > maximum {
            breaches.append(.init(metric: .cpu, severity: .warning))
        }
        if let maximum = budget.maximumMemoryBytes, memoryBytes > maximum {
            breaches.append(.init(metric: .memory, severity: .warning))
        }
        if let minimum = budget.minimumUploadThroughputMbps, uploadThroughputMbps < minimum {
            breaches.append(.init(metric: .uploadThroughput, severity: .warning))
        }
        return breaches
    }
}

enum PerformanceMetric: String, Codable, Hashable, Sendable {
    case captureFPS = "capture_fps"
    case recordingDroppedFrames = "recording_dropped_frames"
    case aiInducedRecordingDroppedFrames = "ai_induced_recording_dropped_frames"
    case aiInferenceFPS = "ai_inference_fps"
    case aiInferenceLatency = "ai_inference_latency"
    case previewLatency = "preview_latency"
    case remoteClockOffset = "remote_clock_offset"
    case remoteClockJitter = "remote_clock_jitter"
    case cpu
    case memory
    case uploadThroughput = "upload_throughput"
}

enum PerformanceBreachSeverity: String, Codable, Hashable, Sendable {
    case warning
    case p0
}

struct PerformanceBreach: Codable, Hashable, Sendable {
    let metric: PerformanceMetric
    let severity: PerformanceBreachSeverity
}
