import Foundation

enum CaptureSessionIntent: String, Codable, CaseIterable, Hashable, Sendable {
    case freeRecording = "free_recording"
    case training
    case match
    case venueSession = "venue_session"
    case event
}

enum SportType: String, Codable, CaseIterable, Hashable, Sendable {
    case badminton
}

enum CaptureContextSource: String, Codable, CaseIterable, Hashable, Sendable {
    case today
    case arena
    case record
    case deepLink = "deep_link"
    case system
}

enum CaptureDevicePreference: String, Codable, CaseIterable, Hashable, Sendable {
    case automatic
    case venueCamera = "venue_camera"
    case phone
}

enum CaptureAccessScope: String, Hashable, Sendable {
    case discover
    case preview
    case record
}

/// Non-secret handle that can cross the Arena -> Record navigation boundary.
struct CaptureAccessReference: Codable, Hashable, Sendable {
    let grantId: UUID
    let reservationId: UUID
}

/// Runtime-only credential. It is intentionally not Codable so it cannot be
/// persisted with navigation state or a recording manifest.
struct CaptureAccessGrant: Hashable, Sendable {
    let id: UUID
    let reservationId: UUID
    let userId: UUID
    let venueId: UUID
    let courtId: UUID
    let deviceId: String
    let issuedAt: Date
    let expiresAt: Date
    let scopes: Set<CaptureAccessScope>
    let nonce: String

    var reference: CaptureAccessReference {
        CaptureAccessReference(grantId: id, reservationId: reservationId)
    }

    var validFrom: Date { issuedAt }
    var validUntil: Date { expiresAt }

    func allowsNewControlSession(at date: Date) -> Bool {
        issuedAt <= date && date < expiresAt
    }
}

typealias CaptureAccessToken = CaptureAccessGrant

enum CaptureAccessValidation: Equatable, Sendable {
    case venueCamera(cameraCount: Int)
    case phone
}

enum CaptureAccessError: Error, Equatable, Sendable {
    case reservationMissing
    case reservationNotReady
    case unauthorized
    case tokenExpired
    case deviceOffline
    case deviceDisconnected
    case deviceMaintenance
    case captureReserved
    case checkInExpired
    case checkInAlreadyUsed
}

extension CaptureAccessError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .reservationMissing:
            return "没有有效 Capture Reservation，请返回 Arena。"
        case .reservationNotReady:
            return "Capture Reservation 尚未 ready，请返回 Arena Check In。"
        case .unauthorized:
            return "Capture Access 无效，当前账号不能控制场馆设备。"
        case .tokenExpired:
            return "短期 Capture Access 已过期，请返回 Arena 重新验证。"
        case .deviceOffline:
            return "场馆 Camera offline，请返回 Arena 重连或使用手机录像。"
        case .deviceDisconnected:
            return "场馆 Camera disconnected，请返回 Arena 重连或使用手机录像。"
        case .deviceMaintenance:
            return "场馆录像设备正在维护，当前不能发起新的控制会话。"
        case .captureReserved:
            return "该场地时段的 Kwils Capture 已被预留。"
        case .checkInExpired:
            return "Check-In Code 已过期，请返回 Arena 重新获取。"
        case .checkInAlreadyUsed:
            return "Check-In Code 已使用，请勿重复提交。"
        }
    }
}

struct CaptureContext: Codable, Hashable, Sendable {
    let sessionIntent: CaptureSessionIntent
    let sportType: SportType
    let venueId: UUID?
    let courtId: UUID?
    let matchId: UUID?
    let bookingId: UUID?
    let captureReservationId: UUID?
    let captureAccessReference: CaptureAccessReference?
    let requestedCameraMode: RecordingCaptureMode?
    let devicePreference: CaptureDevicePreference
    let source: CaptureContextSource

    init(
        sessionIntent: CaptureSessionIntent,
        sportType: SportType,
        venueId: UUID?,
        courtId: UUID?,
        matchId: UUID?,
        bookingId: UUID?,
        captureReservationId: UUID? = nil,
        captureAccessReference: CaptureAccessReference? = nil,
        requestedCameraMode: RecordingCaptureMode?,
        devicePreference: CaptureDevicePreference = .automatic,
        source: CaptureContextSource
    ) {
        self.sessionIntent = sessionIntent
        self.sportType = sportType
        self.venueId = venueId
        self.courtId = courtId
        self.matchId = matchId
        self.bookingId = bookingId
        self.captureReservationId = captureReservationId
        self.captureAccessReference = captureAccessReference
        self.requestedCameraMode = requestedCameraMode
        self.devicePreference = devicePreference
        self.source = source
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionIntent = try container.decode(CaptureSessionIntent.self, forKey: .sessionIntent)
        sportType = try container.decode(SportType.self, forKey: .sportType)
        venueId = try container.decodeIfPresent(UUID.self, forKey: .venueId)
        courtId = try container.decodeIfPresent(UUID.self, forKey: .courtId)
        matchId = try container.decodeIfPresent(UUID.self, forKey: .matchId)
        bookingId = try container.decodeIfPresent(UUID.self, forKey: .bookingId)
        captureReservationId = try container.decodeIfPresent(UUID.self, forKey: .captureReservationId)
        captureAccessReference = try container.decodeIfPresent(CaptureAccessReference.self, forKey: .captureAccessReference)
        requestedCameraMode = try container.decodeIfPresent(RecordingCaptureMode.self, forKey: .requestedCameraMode)
        devicePreference = try container.decodeIfPresent(CaptureDevicePreference.self, forKey: .devicePreference) ?? .automatic
        source = try container.decode(CaptureContextSource.self, forKey: .source)
    }
}

struct CaptureSessionReference: Codable, Hashable, Sendable {
    let recordingSessionId: UUID
    let recordingId: UUID
    let context: CaptureContext
}
