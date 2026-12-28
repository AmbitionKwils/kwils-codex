import Foundation

enum AnalysisStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case notRequested = "not_requested"
    case queued
    case processing
    case partial
    case completed
    case failed
}

struct SessionAnalysisSummary: Codable, Hashable, Sendable {
    let rallyCount: Int?
    let highlightCount: Int
    let scoreline: String?
    let notes: [String]
}

struct SessionHighlight: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let start: SessionTimelineTimestamp
    let end: SessionTimelineTimestamp
    let title: String
    let score: Double
    let sourceEventIds: [UUID]
}

struct PlayerMetric: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let playerId: String
    let name: String
    let value: Double
    let unit: String
    let confidence: Double?
}

struct AnalysisQuality: Codable, Hashable, Sendable {
    let analyzedDuration: SessionTimelineTimestamp
    let coverage: Double?
    let calibrationConfidence: Double?
    let warnings: [String]
}

struct SessionAnalysis: Codable, Hashable, Sendable {
    let sessionId: UUID
    let analysisVersion: String
    let modelVersions: [String: String]
    let status: AnalysisStatus
    let startedAt: Date?
    let completedAt: Date?
    let summary: SessionAnalysisSummary
    let events: [SessionEvent]
    let highlights: [SessionHighlight]
    let playerMetrics: [PlayerMetric]
    let quality: AnalysisQuality
}
