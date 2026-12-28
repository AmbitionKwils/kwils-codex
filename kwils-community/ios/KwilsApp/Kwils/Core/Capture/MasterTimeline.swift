import CoreMedia
import Foundation

typealias SessionTime = SessionTimelineTimestamp

enum SessionTimeConversionError: Error, Equatable {
    case unknownClock(String)
    case invalidSourceTime
    case timeBeforeSessionOrigin
}

struct SessionClockMapping: Codable, Hashable, Sendable {
    let sourceClockId: String
    let sourceOriginMicroseconds: Int64
    let masterOrigin: SessionTime
    let rate: Double

    init(
        sourceClockId: String,
        sourceOriginMicroseconds: Int64,
        masterOrigin: SessionTime,
        rate: Double = 1
    ) {
        self.sourceClockId = sourceClockId
        self.sourceOriginMicroseconds = sourceOriginMicroseconds
        self.masterOrigin = masterOrigin
        self.rate = rate > 0 && rate.isFinite ? rate : 1
    }

    func masterTime(for sourceMicroseconds: Int64) throws -> SessionTime {
        let sourceDelta = sourceMicroseconds - sourceOriginMicroseconds
        let scaledDelta = Int64((Double(sourceDelta) * rate).rounded())
        let result = masterOrigin.microseconds + scaledDelta
        guard result >= 0 else { throw SessionTimeConversionError.timeBeforeSessionOrigin }
        return SessionTime(microseconds: result)
    }

    func sourceTime(for masterTime: SessionTime) throws -> Int64 {
        guard rate > 0, rate.isFinite else { throw SessionTimeConversionError.invalidSourceTime }
        let masterDelta = masterTime.microseconds - masterOrigin.microseconds
        let source = sourceOriginMicroseconds + Int64((Double(masterDelta) / rate).rounded())
        guard source >= 0 else { throw SessionTimeConversionError.timeBeforeSessionOrigin }
        return source
    }
}

struct MasterTimeline: Codable, Hashable, Sendable {
    let sessionId: UUID
    let clocks: [SessionClockMapping]

    init(sessionId: UUID, clocks: [SessionClockMapping]) {
        self.sessionId = sessionId
        var seen = Set<String>()
        self.clocks = clocks.filter { seen.insert($0.sourceClockId).inserted }
    }

    func time(sourceClockId: String, sourceMicroseconds: Int64) throws -> SessionTime {
        guard let clock = clocks.first(where: { $0.sourceClockId == sourceClockId }) else {
            throw SessionTimeConversionError.unknownClock(sourceClockId)
        }
        return try clock.masterTime(for: sourceMicroseconds)
    }
}

struct SessionWallClockOrigin: Codable, Hashable, Sendable {
    let sessionStartedAt: Date
    let sessionTimeAtOrigin: SessionTime
}

enum SessionTimeConverter {
    static func fromWallClock(_ date: Date, origin: SessionWallClockOrigin) throws -> SessionTime {
        let delta = date.timeIntervalSince(origin.sessionStartedAt)
        guard delta.isFinite else { throw SessionTimeConversionError.invalidSourceTime }
        let microseconds = origin.sessionTimeAtOrigin.microseconds + Int64((delta * 1_000_000).rounded())
        guard microseconds >= 0 else { throw SessionTimeConversionError.timeBeforeSessionOrigin }
        return SessionTime(microseconds: microseconds)
    }

    static func fromPresentationTime(
        _ presentationTime: CMTime,
        sourceStart: CMTime,
        sessionStart: SessionTime
    ) throws -> SessionTime {
        guard presentationTime.isNumeric, sourceStart.isNumeric else {
            throw SessionTimeConversionError.invalidSourceTime
        }
        let seconds = CMTimeSubtract(presentationTime, sourceStart).seconds
        guard seconds.isFinite else { throw SessionTimeConversionError.invalidSourceTime }
        let microseconds = sessionStart.microseconds + Int64((seconds * 1_000_000).rounded())
        guard microseconds >= 0 else { throw SessionTimeConversionError.timeBeforeSessionOrigin }
        return SessionTime(microseconds: microseconds)
    }
}

struct CameraFrameMetadata: Codable, Hashable, Sendable {
    let sessionId: UUID
    let cameraSourceId: String
    let frameIndex: Int64
    let timestamp: SessionTime
}

struct ReplayCameraAngle: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let displayName: String
    let clock: SessionClockMapping
    let duration: SessionTime
    let isAvailable: Bool
}

enum MultiAngleReplayError: Error, Equatable {
    case unknownCamera(String)
    case unavailableCamera(String)
}

struct MultiAngleReplayCoordinator: Sendable {
    private(set) var selectedCameraID: String
    private(set) var position: SessionTime
    private(set) var isPlaying = false
    let angles: [ReplayCameraAngle]

    init(angles: [ReplayCameraAngle], initialCameraID: String? = nil) throws {
        guard let first = angles.first else { throw MultiAngleReplayError.unknownCamera("primary") }
        self.angles = angles
        selectedCameraID = initialCameraID.flatMap { id in angles.contains(where: { $0.id == id }) ? id : nil } ?? first.id
        position = .zero
    }

    mutating func play() { isPlaying = true }
    mutating func pause() { isPlaying = false }

    mutating func seek(to requested: SessionTime) {
        let maximum = angles.map(\.duration.microseconds).max() ?? 0
        position = SessionTime(microseconds: min(requested.microseconds, maximum))
    }

    mutating func selectCamera(_ cameraID: String) throws {
        guard let angle = angles.first(where: { $0.id == cameraID }) else {
            throw MultiAngleReplayError.unknownCamera(cameraID)
        }
        guard angle.isAvailable else { throw MultiAngleReplayError.unavailableCamera(cameraID) }
        selectedCameraID = cameraID
    }

    func selectedSourceTimeMicroseconds() throws -> Int64 {
        guard let angle = angles.first(where: { $0.id == selectedCameraID }) else {
            throw MultiAngleReplayError.unknownCamera(selectedCameraID)
        }
        return try angle.clock.sourceTime(for: position)
    }
}
