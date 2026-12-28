import Foundation

enum FeatureFlag: String, Codable, CaseIterable, Hashable, Sendable {
    case poseOverlay = "pose_overlay"
    case courtCalibration = "court_calibration"
    case shuttleTracking = "shuttle_tracking"
    case autoHighlight = "auto_highlight"
    case remoteCamera = "remote_camera"
    case multiCameraSync = "multi_camera_sync"
    case venueCapture = "venue_capture"
    case advancedAnalytics = "advanced_analytics"
    case autoDirector = "auto_director"
    case mediaRenditions = "media_renditions"
    case hlsCommunityPlayback = "hls_community_playback"
    case cloudProcessing = "cloud_processing"
    case deviceFleetHealth = "device_fleet_health"
    case productionObservability = "production_observability"
    case feedRankingV1 = "feed_ranking_v1"
    case feedRankingV2 = "feed_ranking_v2"
}

struct FeatureFlagConfiguration: Codable, Hashable, Sendable {
    static let releaseDefault = FeatureFlagConfiguration(enabled: [])

    let enabled: [FeatureFlag]

    init(enabled: [FeatureFlag]) {
        self.enabled = Array(Set(enabled)).sorted { $0.rawValue < $1.rawValue }
    }

    func isEnabled(_ flag: FeatureFlag) -> Bool {
        enabled.contains(flag)
    }
}

private struct RemoteFeatureFlagPayload: Decodable, Sendable {
    let environment: BackendEnvironment
    let namespace: String
    let enabled: [FeatureFlag]
    let refreshAfterSeconds: Int
    let fetchedAt: Date
}

private struct CachedFeatureFlagSnapshot: Codable, Sendable {
    let environment: BackendEnvironment
    let namespace: String
    let configuration: FeatureFlagConfiguration
    let fetchedAt: Date
    let refreshAfterSeconds: Int
}

actor RemoteFeatureFlagService {
    static let shared = RemoteFeatureFlagService()

    private let client: APIClient
    private let defaults: UserDefaults
    private let cacheKey: String
    private(set) var configuration: FeatureFlagConfiguration = .releaseDefault

    init(client: APIClient = APIClient(), defaults: UserDefaults = .standard, cacheKey: String = "kwils.feature-flags.v1") {
        self.client = client
        self.defaults = defaults
        self.cacheKey = cacheKey
    }

    func current(forceRefresh: Bool = false, now: Date = Date()) async -> FeatureFlagConfiguration {
        let cached = loadSafeCache()
        if !forceRefresh, let cached,
           now.timeIntervalSince(cached.fetchedAt) < TimeInterval(max(60, cached.refreshAfterSeconds)) {
            configuration = cached.configuration
            return configuration
        }
        do {
            let payload: RemoteFeatureFlagPayload = try await client.get("/config/feature-flags")
            guard payload.environment == BackendEnvironment.current(),
                  payload.namespace.hasPrefix("\(payload.environment.rawValue).") else {
                configuration = cached?.configuration ?? .releaseDefault
                return configuration
            }
            let snapshot = CachedFeatureFlagSnapshot(
                environment: payload.environment,
                namespace: payload.namespace,
                configuration: FeatureFlagConfiguration(enabled: payload.enabled),
                fetchedAt: payload.fetchedAt,
                refreshAfterSeconds: max(60, payload.refreshAfterSeconds)
            )
            defaults.set(try JSONEncoder().encode(snapshot), forKey: cacheKey)
            configuration = snapshot.configuration
        } catch {
            configuration = cached?.configuration ?? .releaseDefault
        }
        return configuration
    }

    private func loadSafeCache() -> CachedFeatureFlagSnapshot? {
        guard let data = defaults.data(forKey: cacheKey),
              let snapshot = try? JSONDecoder().decode(CachedFeatureFlagSnapshot.self, from: data),
              snapshot.environment == BackendEnvironment.current(),
              snapshot.namespace.hasPrefix("\(snapshot.environment.rawValue).") else { return nil }
        return snapshot
    }
}
