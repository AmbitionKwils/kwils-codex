import AVFoundation
import CryptoKit
import Foundation

struct RecordingSegmentValidation: Equatable, Sendable {
    let isPlayable: Bool
    let duration: TimeInterval

    static let unplayable = RecordingSegmentValidation(isPlayable: false, duration: 0)
}

typealias RecordingSegmentValidator = @Sendable (URL) async -> RecordingSegmentValidation

enum RecordSessionStatus: String, Codable, Sendable {
    case preparing
    case recording
    case paused
    case finishing
    case saved
    case interrupted
    case failed
}

enum RecordSegmentStatus: String, Codable, Sendable {
    case writing
    case complete
    case failed
}

enum RecordLocalState: String, Codable, Sendable {
    case pending
    case available
    case failed
}

enum RecordPipelineState: String, Codable, Sendable {
    case notRequested
    case pending
    case complete
    case failed
}

struct RecordingSegmentManifest: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let sessionId: UUID
    let cameraId: String
    let sequence: Int
    let startTime: Date
    var duration: TimeInterval
    let fileURL: URL
    var fileSize: Int64
    var checksum: String?
    var status: RecordSegmentStatus
}

struct RecordingSessionManifest: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    var startedAt: Date?
    var endedAt: Date?
    var sportType: String
    var mode: String
    var venueId: String?
    var courtId: String?
    var matchId: String?
    var bookingId: String?
    var captureReservationId: String?
    var captureSource: String?
    var status: RecordSessionStatus
    var duration: TimeInterval
    var primaryCameraId: String
    var cameraIds: [String]
    var segments: [RecordingSegmentManifest]
    var highlights: [Int]
    var localState: RecordLocalState
    var uploadState: RecordPipelineState
    var aiState: RecordPipelineState
    var playbackURL: URL?
    var audioMode: CaptureAudioMode? = nil
    var audioDegradationReason: CaptureAudioDegradationReason? = nil
    var videoProfile: CaptureVideoProfileMetadata? = nil
    var recoveryDiscarded: Bool? = nil

    var effectiveAudioMode: CaptureAudioMode {
        audioMode ?? .withAudio
    }

    var isSilentRecording: Bool {
        effectiveAudioMode.isSilent
    }
}

struct RecordingRecoveryCandidate: Sendable {
    let manifest: RecordingSessionManifest
    let notice: RecordingRecoveryNotice
    let segmentURLs: [URL]
    let expectedPlaybackDuration: TimeInterval
}

actor RecordingSessionManager {
    enum SessionError: Error {
        case noActiveSession
        case activeSessionExists
        case missingSegment(URL)
        case invalidPlaybackFile(URL)
        case recoveryUnavailable
    }

    private let fileManager: FileManager
    private let rootURL: URL
    private let now: @Sendable () -> Date
    private let segmentValidator: RecordingSegmentValidator
    private var activeSession: RecordingSessionManifest?

    init(
        rootURL: URL? = nil,
        fileManager: FileManager = .default,
        now: @escaping @Sendable () -> Date = { Date() },
        segmentValidator: @escaping RecordingSegmentValidator = {
            await RecordingSessionManager.defaultSegmentValidator(for: $0)
        }
    ) {
        self.fileManager = fileManager
        self.rootURL = rootURL ?? Self.defaultRootURL(fileManager: fileManager)
        self.now = now
        self.segmentValidator = segmentValidator
    }

    func recoverInterruptedSessions() async throws -> [RecordingSessionManifest] {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let directories = try fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        var recovered: [RecordingSessionManifest] = []
        for directory in directories {
            let manifestURL = directory.appendingPathComponent("manifest.json")
            guard let original = try? readManifest(at: manifestURL) else { continue }
            guard original.id != activeSession?.id else { continue }
            var manifest = original
            guard
                manifest.status == .preparing
                || manifest.status == .recording
                || manifest.status == .finishing
                || manifest.status == .paused
            else {
                continue
            }
            for index in manifest.segments.indices {
                var segment = manifest.segments[index]
                switch segment.status {
                case .complete:
                    if !fileManager.fileExists(atPath: segment.fileURL.path) {
                        segment.status = .failed
                        segment.fileSize = 0
                        segment.checksum = nil
                    }
                case .writing:
                    let exists = fileManager.fileExists(atPath: segment.fileURL.path)
                    let fileSize = exists
                        ? ((try? fileManager.attributesOfItem(atPath: segment.fileURL.path)[.size] as? NSNumber)?.int64Value ?? 0)
                        : 0
                    if exists && fileSize > 0 {
                        let validation = await segmentValidator(segment.fileURL)
                        if validation.isPlayable {
                            segment.status = .complete
                            segment.fileSize = fileSize
                            segment.duration = max(segment.duration, max(0, validation.duration))
                            segment.checksum = try? checksum(for: segment.fileURL)
                        } else {
                            segment.status = .failed
                            segment.fileSize = fileSize
                            segment.checksum = nil
                        }
                    } else {
                        segment.status = .failed
                        segment.fileSize = 0
                        segment.checksum = nil
                    }
                case .failed:
                    break
                }
                manifest.segments[index] = segment
            }
            let completedDuration = manifest.segments
                .filter { $0.status == .complete }
                .reduce(0.0) { $0 + max(0, $1.duration) }
            if manifest.duration <= 0, completedDuration > 0 {
                manifest.duration = completedDuration
            }
            manifest.status = .interrupted
            manifest.endedAt = manifest.endedAt ?? now()
            manifest.localState = manifest.segments.contains(where: { $0.status == .complete }) ? .available : .failed
            guard try readManifest(at: manifestURL) == original else { continue }
            try writeManifest(manifest)
            recovered.append(manifest)
        }
        return recovered.sorted { $0.createdAt < $1.createdAt }
    }

    func pendingInterruptedSessions() throws -> [RecordingSessionManifest] {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let directories = try fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        return directories.compactMap { directory in
            let url = directory.appendingPathComponent("manifest.json")
            guard let manifest = try? readManifest(at: url), isPendingRecovery(manifest) else { return nil }
            return manifest
        }.sorted { $0.createdAt > $1.createdAt }
    }

    func recoveryCandidate(for sessionID: UUID) async throws -> RecordingRecoveryCandidate {
        let manifest = try loadManifest(sessionID: sessionID)
        guard isPendingRecovery(manifest) else { throw SessionError.recoveryUnavailable }

        // Sequence numbers are scoped to a camera. Never stitch different angles as consecutive segments.
        let primary = manifest.segments.filter { $0.cameraId == manifest.primaryCameraId }
        let cameraID = primary.isEmpty ? manifest.segments.first?.cameraId : manifest.primaryCameraId
        let segments = manifest.segments.filter { $0.cameraId == cameraID }
        var inputs: [RecordingSegmentIntegrityInput] = []
        for segment in segments {
            let size = (try? fileManager.attributesOfItem(atPath: segment.fileURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            let validation = size > 0 ? await segmentValidator(segment.fileURL) : .unplayable
            inputs.append(RecordingSegmentIntegrityInput(
                sequence: segment.sequence,
                duration: validation.duration,
                fileSize: size,
                isReadable: validation.isPlayable
            ))
        }
        guard isPendingRecovery(try loadManifest(sessionID: sessionID)) else {
            throw SessionError.recoveryUnavailable
        }
        let plan = RecordingRecoveryPlan.make(
            segments: inputs,
            expectedDuration: manifest.duration > 0 ? manifest.duration : .nan
        )
        let notice = RecordingRecoveryNotice(sessionID: sessionID, createdAt: manifest.createdAt, plan: plan)
        let urls = notice.keptSegmentIndices.map { segments[$0].fileURL }
        let duration = notice.keptSegmentIndices.reduce(0.0) { $0 + inputs[$1].duration }
        return RecordingRecoveryCandidate(
            manifest: manifest,
            notice: notice,
            segmentURLs: urls,
            expectedPlaybackDuration: duration
        )
    }

    func discardRecovery(sessionID: UUID) throws {
        var manifest = try loadManifest(sessionID: sessionID)
        guard isPendingRecovery(manifest) else { throw SessionError.recoveryUnavailable }
        manifest.recoveryDiscarded = true
        try writeManifest(manifest)
    }

    func recoveryExportURL(for sessionID: UUID) -> URL {
        exportURL(for: sessionID).deletingLastPathComponent().appendingPathComponent("recovered-primary.mov")
    }

    private func isPendingRecovery(_ manifest: RecordingSessionManifest) -> Bool {
        manifest.id != activeSession?.id
            && manifest.status == .interrupted
            && manifest.playbackURL == nil
            && manifest.recoveryDiscarded != true
    }

    func createSession(
        primaryCameraId: String,
        cameraIds: [String],
        sportType: String = "badminton",
        mode: String = "record",
        venueId: String? = nil,
        courtId: String? = nil,
        matchId: String? = nil,
        bookingId: String? = nil,
        captureReservationId: String? = nil,
        captureSource: String? = nil,
        audioMode: CaptureAudioMode = .withAudio,
        audioDegradationReason: CaptureAudioDegradationReason? = nil,
        videoProfile: CaptureVideoProfileMetadata? = nil
    ) throws -> RecordingSessionManifest {
        guard activeSession == nil else { throw SessionError.activeSessionExists }
        let date = now()
        let session = RecordingSessionManifest(
            id: UUID(),
            createdAt: date,
            startedAt: date,
            endedAt: nil,
            sportType: sportType,
            mode: mode,
            venueId: venueId,
            courtId: courtId,
            matchId: matchId,
            bookingId: bookingId,
            captureReservationId: captureReservationId,
            captureSource: captureSource,
            status: .recording,
            duration: 0,
            primaryCameraId: primaryCameraId,
            cameraIds: Array(Set(cameraIds + [primaryCameraId])).sorted(),
            segments: [],
            highlights: [],
            localState: .pending,
            uploadState: .notRequested,
            aiState: .notRequested,
            playbackURL: nil,
            audioMode: audioMode,
            audioDegradationReason: audioMode.isSilent ? audioDegradationReason : nil,
            videoProfile: videoProfile
        )
        try createDirectories(for: session.id)
        try writeManifest(session)
        activeSession = session
        return session
    }

    func reserveNextSegment(cameraId: String) throws -> URL {
        guard var session = activeSession else { throw SessionError.noActiveSession }
        let sequence = session.segments.filter { $0.cameraId == cameraId }.count + 1
        let cameraDirectory = cameraDirectoryURL(session: session, cameraID: cameraId)
        try fileManager.createDirectory(at: cameraDirectory, withIntermediateDirectories: true)
        let url = cameraDirectory.appendingPathComponent(String(format: "segment-%04d.mov", sequence))
        let segment = RecordingSegmentManifest(
            id: UUID(),
            sessionId: session.id,
            cameraId: cameraId,
            sequence: sequence,
            startTime: now(),
            duration: 0,
            fileURL: url,
            fileSize: 0,
            checksum: nil,
            status: .writing
        )
        session.status = .recording
        session.segments.append(segment)
        try writeManifest(session)
        activeSession = session
        return url
    }

    func completeSegment(at url: URL, duration: TimeInterval, succeeded: Bool) throws {
        guard var session = activeSession else { throw SessionError.noActiveSession }
        guard let index = session.segments.firstIndex(where: { $0.fileURL == url }) else {
            throw SessionError.missingSegment(url)
        }
        let exists = fileManager.fileExists(atPath: url.path)
        let successful = succeeded && exists
        let attributes = successful ? try fileManager.attributesOfItem(atPath: url.path) : [:]
        session.segments[index].duration = max(0, duration)
        session.segments[index].fileSize = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        session.segments[index].checksum = successful ? try checksum(for: url) : nil
        session.segments[index].status = successful ? .complete : .failed
        session.localState = session.segments.contains(where: { $0.status == .complete }) ? .available : .failed
        try writeManifest(session)
        activeSession = session
    }

    func markPaused() throws {
        try updateActiveStatus(.paused)
    }

    func markFinishing() throws {
        guard activeSession?.status != .interrupted else { return }
        try updateActiveStatus(.finishing)
    }

    func exportURL() throws -> URL {
        guard let session = activeSession else { throw SessionError.noActiveSession }
        return exportURL(for: session.id)
    }

    func exportURL(for sessionID: UUID) -> URL {
        sessionDirectoryURL(sessionID)
            .appendingPathComponent("exports", isDirectory: true)
            .appendingPathComponent("primary.mov")
    }

    func markRecoveredPlayback(
        sessionID: UUID,
        playbackURL: URL,
        duration: TimeInterval
    ) throws -> RecordingSessionManifest {
        guard
            fileManager.fileExists(atPath: playbackURL.path),
            let size = try fileManager.attributesOfItem(atPath: playbackURL.path)[.size] as? NSNumber,
            size.int64Value > 0
        else {
            throw SessionError.invalidPlaybackFile(playbackURL)
        }
        var manifest = try loadManifest(sessionID: sessionID)
        guard isPendingRecovery(manifest) || manifest.playbackURL == playbackURL else {
            throw SessionError.recoveryUnavailable
        }
        manifest.status = .interrupted
        manifest.endedAt = manifest.endedAt ?? now()
        manifest.duration = max(0, duration)
        manifest.localState = .available
        manifest.playbackURL = playbackURL
        try writeManifest(manifest)
        return manifest
    }

    func markSaved(playbackURL: URL, duration: TimeInterval, highlights: [Int]) throws -> RecordingSessionManifest {
        guard var session = activeSession else { throw SessionError.noActiveSession }
        guard
            fileManager.fileExists(atPath: playbackURL.path),
            let size = try fileManager.attributesOfItem(atPath: playbackURL.path)[.size] as? NSNumber,
            size.int64Value > 0
        else {
            throw SessionError.invalidPlaybackFile(playbackURL)
        }
        if session.status != .interrupted {
            session.status = .saved
        }
        session.endedAt = now()
        session.duration = max(0, duration)
        session.highlights = highlights
        session.localState = .available
        session.playbackURL = playbackURL
        try writeManifest(session)
        activeSession = nil
        return session
    }

    func markInterrupted() throws {
        guard var session = activeSession else { return }
        session.status = .interrupted
        session.endedAt = now()
        session.localState = session.segments.contains(where: { $0.status == .complete }) ? .available : .failed
        try writeManifest(session)
        activeSession = nil
    }

    func noteInterruption() throws {
        guard var session = activeSession else { return }
        session.status = .interrupted
        session.endedAt = now()
        session.localState = session.segments.contains(where: { $0.status == .complete }) ? .available : .pending
        try writeManifest(session)
        activeSession = session
    }

    func hasActiveSession() -> Bool {
        activeSession != nil
    }

    func currentSession() -> RecordingSessionManifest? {
        activeSession
    }

    func loadManifest(sessionID: UUID) throws -> RecordingSessionManifest {
        try readManifest(at: sessionDirectoryURL(sessionID).appendingPathComponent("manifest.json"))
    }

    @discardableResult
    func writeAnalysisData(_ data: Data, sessionID: UUID) throws -> URL {
        let directory = sessionDirectoryURL(sessionID).appendingPathComponent("metadata", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("analysis.json")
        try data.write(to: url, options: .atomic)
        return url
    }

    func analysisURL(sessionID: UUID) -> URL {
        sessionDirectoryURL(sessionID)
            .appendingPathComponent("metadata", isDirectory: true)
            .appendingPathComponent("analysis.json")
    }

    func loadAnalysis(sessionID: UUID) -> SessionAnalysis? {
        let url = analysisURL(sessionID: sessionID)
        guard fileManager.fileExists(atPath: url.path), let data = try? Data(contentsOf: url) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SessionAnalysis.self, from: data)
    }

    nonisolated static func defaultSegmentValidator(for url: URL) async -> RecordingSegmentValidation {
        guard
            FileManager.default.fileExists(atPath: url.path),
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value,
            size > 0
        else {
            return .unplayable
        }
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration)
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            guard duration.isNumeric, duration.seconds > 0, !videoTracks.isEmpty else {
                return .unplayable
            }
            return RecordingSegmentValidation(isPlayable: true, duration: duration.seconds)
        } catch {
            return .unplayable
        }
    }

    private func updateActiveStatus(_ status: RecordSessionStatus) throws {
        guard var session = activeSession else { throw SessionError.noActiveSession }
        session.status = status
        try writeManifest(session)
        activeSession = session
    }

    private func createDirectories(for sessionID: UUID) throws {
        let sessionURL = sessionDirectoryURL(sessionID)
        try fileManager.createDirectory(at: sessionURL, withIntermediateDirectories: true)
        for name in ["thumbnails", "metadata", "exports"] {
            try fileManager.createDirectory(
                at: sessionURL.appendingPathComponent(name, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
    }

    private func writeManifest(_ manifest: RecordingSessionManifest) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        let url = sessionDirectoryURL(manifest.id).appendingPathComponent("manifest.json")
        try data.write(to: url, options: .atomic)
    }

    private func readManifest(at url: URL) throws -> RecordingSessionManifest {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(RecordingSessionManifest.self, from: Data(contentsOf: url))
    }

    private func checksum(for url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func sessionDirectoryURL(_ id: UUID) -> URL {
        rootURL.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func cameraDirectoryURL(session: RecordingSessionManifest, cameraID: String) -> URL {
        let sanitized = cameraID.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "-", options: .regularExpression)
        let name = cameraID == session.primaryCameraId ? "camera-primary" : "camera-\(sanitized)"
        return sessionDirectoryURL(session.id).appendingPathComponent(name, isDirectory: true)
    }

    private static func defaultRootURL(fileManager: FileManager) -> URL {
        let support = (try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fileManager.temporaryDirectory
        return support
            .appendingPathComponent("Kwils", isDirectory: true)
            .appendingPathComponent("Sessions", isDirectory: true)
    }
}
