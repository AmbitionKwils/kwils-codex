import Foundation
import MetricKit
import OSLog

enum AppLogCategory: String, Codable, CaseIterable, Hashable, Sendable {
    case capture
    case device
    case ai
    case media
    case network
    case community
    case arena
    case account
}

struct AppLogEvent: Hashable, Sendable {
    let name: String

    init?(_ name: String) {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789._-")
        let normalized = name.lowercased()
        guard !normalized.isEmpty,
              normalized.count <= 80,
              normalized.unicodeScalars.allSatisfy(allowed.contains),
              !Self.forbiddenFragments.contains(where: normalized.contains) else { return nil }
        self.name = normalized
    }

    private static let forbiddenFragments = ["token", "password", "authorization", "private_url"]
}

struct AppLogContext: Sendable {
    let sessionId: UUID?
    let deviceId: String?
    let jobId: UUID?
    let requestId: String?
    let errorCode: String?

    init(
        sessionId: UUID? = nil,
        deviceId: String? = nil,
        jobId: UUID? = nil,
        requestId: String? = nil,
        errorCode: String? = nil
    ) {
        self.sessionId = sessionId
        self.deviceId = deviceId
        self.jobId = jobId
        self.requestId = requestId
        self.errorCode = errorCode
    }
}

struct AppLogger: Sendable {
    private let logger: Logger

    init(category: AppLogCategory, subsystem: String = "com.kwils.app") {
        logger = Logger(subsystem: subsystem, category: category.rawValue)
    }

    func info(_ event: AppLogEvent, context: AppLogContext = AppLogContext()) {
        log(level: .info, event: event, context: context)
    }

    func warning(_ event: AppLogEvent, context: AppLogContext = AppLogContext()) {
        log(level: .default, event: event, context: context)
    }

    func error(_ event: AppLogEvent, context: AppLogContext = AppLogContext()) {
        log(level: .error, event: event, context: context)
    }

    private func log(level: OSLogType, event: AppLogEvent, context: AppLogContext) {
        let sessionId = context.sessionId?.uuidString ?? "-"
        let deviceId = context.deviceId ?? "-"
        let jobId = context.jobId?.uuidString ?? "-"
        let requestId = context.requestId ?? "-"
        let errorCode = Self.safeErrorCode(context.errorCode)
        logger.log(
            level: level,
            "\(event.name, privacy: .public) session_id=\(sessionId, privacy: .private(mask: .hash)) device_id=\(deviceId, privacy: .private(mask: .hash)) job_id=\(jobId, privacy: .private(mask: .hash)) request_id=\(requestId, privacy: .private(mask: .hash)) error_code=\(errorCode, privacy: .public)"
        )
    }

    private static func safeErrorCode(_ value: String?) -> String {
        guard let value, let safe = AppLogEvent(value) else { return value == nil ? "-" : "redacted" }
        return safe.name
    }
}

enum TelemetryEventName: String, Codable, CaseIterable, Hashable, Sendable {
    case captureStarted = "capture_started"
    case captureCompleted = "capture_completed"
    case captureFailed = "capture_failed"
    case deviceConnected = "device_connected"
    case deviceDisconnected = "device_disconnected"
    case analysisStarted = "analysis_started"
    case analysisCompleted = "analysis_completed"
    case analysisFailed = "analysis_failed"
    case uploadStarted = "upload_started"
    case uploadCompleted = "upload_completed"
    case uploadFailed = "upload_failed"
    case postPublished = "post_published"
    case arenaCaptureStarted = "arena_capture_started"
}

struct TelemetryEvent: Identifiable, Codable, Hashable, Sendable {
    let eventId: UUID
    let schemaVersion: Int
    let name: TelemetryEventName
    let occurredAt: Date
    let environment: BackendEnvironment
    let sessionId: UUID?
    let resourceId: String?
    let errorCode: String?
    let durationMilliseconds: Int?

    var id: UUID { eventId }

    init(
        eventId: UUID = UUID(),
        schemaVersion: Int,
        name: TelemetryEventName,
        occurredAt: Date,
        environment: BackendEnvironment,
        sessionId: UUID? = nil,
        resourceId: String? = nil,
        errorCode: String? = nil,
        durationMilliseconds: Int? = nil
    ) {
        self.eventId = eventId
        self.schemaVersion = max(1, schemaVersion)
        self.name = name
        self.occurredAt = occurredAt
        self.environment = environment
        self.sessionId = sessionId
        self.resourceId = resourceId
        self.errorCode = errorCode
        self.durationMilliseconds = durationMilliseconds.map { max(0, $0) }
    }
}

protocol TelemetrySink: Sendable {
    func send(_ event: TelemetryEvent) async throws
}

private struct TelemetryReceipt: Decodable, Sendable {
    let accepted: Bool
    let duplicate: Bool
}

actor BackendTelemetrySink: TelemetrySink {
    private let client: APIClient

    init(client: APIClient = APIClient()) {
        self.client = client
    }

    func send(_ event: TelemetryEvent) async throws {
        let _: TelemetryReceipt = try await client.post("/telemetry/events", body: event)
    }
}

actor TelemetryClient {
    static let shared = TelemetryClient(sink: BackendTelemetrySink())
    private let sink: any TelemetrySink

    init(sink: any TelemetrySink) {
        self.sink = sink
    }

    func record(_ event: TelemetryEvent, analyticsConsent: Bool) async {
        guard analyticsConsent else { return }
        try? await sink.send(event)
    }
}

enum PerformanceSignpostPath: String, CaseIterable, Sendable {
    case appLaunch = "AppLaunch"
    case startCapture = "StartCapture"
    case stopCapture = "StopCapture"
    case aiInference = "AIInference"
    case highlightRender = "HighlightRender"
    case upload = "Upload"
    case communityFirstFrame = "CommunityFirstFrame"
    case communityBuffering = "CommunityBuffering"
}

struct PerformanceSignpostToken: Sendable {
    fileprivate let state: OSSignpostIntervalState
    fileprivate let path: PerformanceSignpostPath
}

final class PerformanceSignposter: @unchecked Sendable {
    static let shared = PerformanceSignposter()
    private let signposter = OSSignposter(subsystem: "com.kwils.app", category: "performance")

    func begin(_ path: PerformanceSignpostPath) -> PerformanceSignpostToken {
        PerformanceSignpostToken(state: signposter.beginInterval(name(path)), path: path)
    }

    func end(_ token: PerformanceSignpostToken) {
        signposter.endInterval(name(token.path), token.state)
    }

    private func name(_ path: PerformanceSignpostPath) -> StaticString {
        switch path {
        case .appLaunch: "AppLaunch"
        case .startCapture: "StartCapture"
        case .stopCapture: "StopCapture"
        case .aiInference: "AIInference"
        case .highlightRender: "HighlightRender"
        case .upload: "Upload"
        case .communityFirstFrame: "CommunityFirstFrame"
        case .communityBuffering: "CommunityBuffering"
        }
    }
}

@MainActor
final class AppLaunchSignpostTracker {
    static let shared = AppLaunchSignpostTracker()
    private var token: PerformanceSignpostToken?

    func start() {
        guard token == nil else { return }
        token = PerformanceSignposter.shared.begin(.appLaunch)
    }

    func finish() {
        guard let token else { return }
        PerformanceSignposter.shared.end(token)
        self.token = nil
    }
}

final class MetricKitDiagnostics: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = MetricKitDiagnostics()
    private let logger = Logger(subsystem: "com.kwils.app", category: "metrickit")
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        MXMetricManager.shared.add(self)
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        logger.info("metrickit_metrics_received count=\(payloads.count, privacy: .public)")
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        logger.error("metrickit_diagnostics_received count=\(payloads.count, privacy: .public)")
    }
}
