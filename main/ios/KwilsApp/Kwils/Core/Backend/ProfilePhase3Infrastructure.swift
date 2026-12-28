import Foundation
import Observation

enum DeviceBindingStatus: String, Codable, CaseIterable, Sendable {
    case unpaired
    case pairing
    case paired
    case revoked
    case offline
}

enum DeviceBindingRole: String, Codable, Sendable {
    case owner
    case operatorRole = "operator"
    case viewer
}

struct BoundDeviceDetail: Codable, Equatable, Sendable {
    let name: String
    let model: String?
    let firmware: String?
    let battery: Int?
    let temperature: Double?
    let storagePercent: Int?
    let connection: String
    let capabilities: [String]
    var protocolVersion: String? = nil
    var network: String? = nil
    var health: String? = nil
}

enum DeviceDiagnosticCheckStatus: String, Codable, Sendable {
    case ok
    case issue
    case unavailable
}

struct DeviceDiagnosticCheck: Identifiable, Codable, Equatable, Sendable {
    let name: String
    let status: DeviceDiagnosticCheckStatus
    let detail: String
    var id: String { name }
}

struct DeviceDiagnosticReport: Codable, Equatable, Sendable {
    let bindingId: UUID
    let deviceId: String
    let generatedAt: Date
    let overallStatus: String
    let checks: [DeviceDiagnosticCheck]

    var issueCount: Int { checks.filter { $0.status == .issue }.count }
}

struct DeviceBinding: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let userId: UUID
    let deviceId: String
    let role: DeviceBindingRole
    let pairedAt: Date
    let lastSeenAt: Date?
    let status: DeviceBindingStatus
    let nickname: String
    let device: BoundDeviceDetail

    var displayName: String { nickname.isEmpty ? device.name : nickname }
    var supportsFirmwareUpdate: Bool { device.capabilities.contains("firmware_update") }
    var supportsDiagnostics: Bool { device.capabilities.contains("diagnostics") }
}

struct UserSportProfile: Codable, Equatable, Sendable {
    let userId: UUID
    var primarySport: String
    var preferredHand: String?
    var skillLevel: String?
    var homeCity: String?
    var trainingGoal: String?
    let updatedAt: Date
}

enum SportsAnalyticsRange: String, Codable, CaseIterable, Sendable {
    case sevenDays = "7d"
    case thirtyDays = "30d"
    case ninetyDays = "90d"
    case all

    var title: String {
        switch self {
        case .sevenDays: "7天"
        case .thirtyDays: "30天"
        case .ninetyDays: "90天"
        case .all: "全部"
        }
    }
}

struct SportsActivitySummary: Identifiable, Codable, Equatable, Sendable {
    let sessionId: UUID
    let title: String
    let duration: TimeInterval
    let highlightCount: Int
    let createdAt: Date
    var id: UUID { sessionId }
}

struct SportsTrendPoint: Codable, Equatable, Sendable {
    let date: String
    let sessionCount: Int
    let duration: TimeInterval
    let highlightCount: Int
}

struct UserSportsSummary: Codable, Equatable, Sendable {
    let range: SportsAnalyticsRange
    let sessionCount: Int
    let totalDuration: TimeInterval
    let highlightCount: Int
    let recentActivity: [SportsActivitySummary]
    let trend: [SportsTrendPoint]
    let movementMetrics: [String: Double]?
    let rallyMetrics: [String: Double]?

    var isEmpty: Bool { sessionCount == 0 }
}

enum MediaVisibility: String, Codable, CaseIterable, Sendable {
    case `private`
    case unlisted
    case `public`

    var title: String {
        switch self {
        case .private: "仅自己"
        case .unlisted: "仅链接可见"
        case .public: "公开"
        }
    }
}

struct PrivacyPreferences: Codable, Equatable, Sendable {
    var defaultRecordingVisibility: MediaVisibility
    var autoCloudUpload: Bool
    var allowAnalysis: Bool
    var allowCommunityReuse: Bool
    var locationSharing: Bool
    var analyticsConsent: Bool
    let updatedAt: Date

    static let safeDefault = Self(
        defaultRecordingVisibility: .private,
        autoCloudUpload: false,
        allowAnalysis: false,
        allowCommunityReuse: false,
        locationSharing: false,
        analyticsConsent: false,
        updatedAt: .distantPast
    )
}

struct MediaDeletionImpact: Codable, Equatable, Sendable {
    let videoId: UUID
    let postCount: Int
    let derivedHighlightCount: Int
    let analysisCount: Int
    let requiresConfirmation: Bool
}

enum DataExportJobState: String, Codable, Sendable {
    case queued
    case preparing
    case ready
    case failed
    case notImplemented = "not_implemented"
}

enum DataExportScope: String, Codable, CaseIterable, Sendable {
    case profile
    case sessionsMetadata = "sessions_metadata"
    case posts
    case analyticsMetadata = "analytics_metadata"
}

struct DataExportJob: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let scopes: [DataExportScope]
    let state: DataExportJobState
    let downloadPath: String?
    let message: String?
    let createdAt: Date
    let updatedAt: Date
}

enum AccountDeletionState: String, Codable, Sendable {
    case pending
    case cleaning
    case completed
    case failed
}

struct AccountDeletionJob: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let state: AccountDeletionState
}

private struct PairDeviceRequest: Codable, Sendable {
    let deviceId: String
    let code: String
    let nickname: String?
}

private struct RenameDeviceRequest: Codable, Sendable { let nickname: String }
private struct AccountDeletionRequest: Codable, Sendable { let confirm: Bool }
private struct DataExportRequest: Codable, Sendable { let scopes: [DataExportScope] }

protocol ProfilePhase3BackendServing: Sendable {
    func deviceBindings() async throws -> [DeviceBinding]
    func pairDevice(deviceId: String, code: String, nickname: String?) async throws -> DeviceBinding
    func renameDevice(bindingId: UUID, nickname: String) async throws -> DeviceBinding
    func revokeDevice(bindingId: UUID) async throws -> DeviceBinding
    func deviceDiagnostics(bindingId: UUID) async throws -> DeviceDiagnosticReport
    func sportProfile() async throws -> UserSportProfile
    func updateSportProfile(_ profile: UserSportProfile) async throws -> UserSportProfile
    func sportsSummary(range: SportsAnalyticsRange) async throws -> UserSportsSummary
    func privacyPreferences() async throws -> PrivacyPreferences
    func updatePrivacyPreferences(_ preferences: PrivacyPreferences) async throws -> PrivacyPreferences
    func mediaDeletionImpact(videoId: UUID) async throws -> MediaDeletionImpact
    func deleteMedia(videoId: UUID, deletePosts: Bool) async throws
    func requestDataExport(scopes: [DataExportScope]) async throws -> DataExportJob
    func requestAccountDeletion() async throws -> AccountDeletionJob
}

extension ProfilePhase3BackendServing {
    func deviceDiagnostics(bindingId: UUID) async throws -> DeviceDiagnosticReport {
        throw ProfilePhase4UnavailableError.deviceDiagnostics
    }
}

private enum ProfilePhase4UnavailableError: LocalizedError {
    case deviceDiagnostics
    var errorDescription: String? { "设备诊断服务当前不可用。" }
}

actor ProfilePhase3BackendClient: ProfilePhase3BackendServing {
    private let client: APIClient

    init(client: APIClient = APIClient()) { self.client = client }

    func deviceBindings() async throws -> [DeviceBinding] { try await client.get("/devices") }

    func pairDevice(deviceId: String, code: String, nickname: String?) async throws -> DeviceBinding {
        try await client.post("/devices/pair", body: PairDeviceRequest(deviceId: deviceId, code: code, nickname: nickname))
    }

    func renameDevice(bindingId: UUID, nickname: String) async throws -> DeviceBinding {
        try await client.put("/devices/\(bindingId.uuidString.lowercased())", body: RenameDeviceRequest(nickname: nickname))
    }

    func revokeDevice(bindingId: UUID) async throws -> DeviceBinding {
        let result: DeviceBinding = try await client.delete("/devices/\(bindingId.uuidString.lowercased())")
        return result
    }

    func deviceDiagnostics(bindingId: UUID) async throws -> DeviceDiagnosticReport {
        try await client.get("/devices/\(bindingId.uuidString.lowercased())/diagnostics")
    }

    func sportProfile() async throws -> UserSportProfile { try await client.get("/user/sport-profile") }

    func updateSportProfile(_ profile: UserSportProfile) async throws -> UserSportProfile {
        try await client.put("/user/sport-profile", body: profile)
    }

    func sportsSummary(range: SportsAnalyticsRange) async throws -> UserSportsSummary {
        try await client.get("/user/sports-summary?range=\(range.rawValue)")
    }

    func privacyPreferences() async throws -> PrivacyPreferences { try await client.get("/user/privacy-preferences") }

    func updatePrivacyPreferences(_ preferences: PrivacyPreferences) async throws -> PrivacyPreferences {
        try await client.put("/user/privacy-preferences", body: preferences)
    }

    func mediaDeletionImpact(videoId: UUID) async throws -> MediaDeletionImpact {
        try await client.get("/media/\(videoId.uuidString.lowercased())/deletion-impact")
    }

    func deleteMedia(videoId: UUID, deletePosts: Bool) async throws {
        let suffix = deletePosts ? "?deletePosts=true" : ""
        let _: DeletedResponse = try await client.delete("/media/\(videoId.uuidString.lowercased())\(suffix)")
    }

    func requestDataExport(scopes: [DataExportScope]) async throws -> DataExportJob {
        try await client.post("/user/data-exports", body: DataExportRequest(scopes: scopes))
    }

    func requestAccountDeletion() async throws -> AccountDeletionJob {
        try await client.post("/user/account/deletion", body: AccountDeletionRequest(confirm: true))
    }
}

struct DeviceBindingRepository: Sendable {
    let backend: any ProfilePhase3BackendServing
    func list() async throws -> [DeviceBinding] { try await backend.deviceBindings() }
    func pair(deviceId: String, code: String, nickname: String? = nil) async throws -> DeviceBinding {
        try await backend.pairDevice(deviceId: deviceId, code: code, nickname: nickname)
    }
    func rename(bindingId: UUID, nickname: String) async throws -> DeviceBinding {
        try await backend.renameDevice(bindingId: bindingId, nickname: nickname)
    }
    func revoke(bindingId: UUID) async throws -> DeviceBinding { try await backend.revokeDevice(bindingId: bindingId) }
    func diagnostics(bindingId: UUID) async throws -> DeviceDiagnosticReport {
        try await backend.deviceDiagnostics(bindingId: bindingId)
    }
}

struct SportsAnalyticsRepository: Sendable {
    let backend: any ProfilePhase3BackendServing
    func summary(range: SportsAnalyticsRange) async throws -> UserSportsSummary {
        try await backend.sportsSummary(range: range)
    }
    func profile() async throws -> UserSportProfile { try await backend.sportProfile() }
    func update(_ profile: UserSportProfile) async throws -> UserSportProfile {
        try await backend.updateSportProfile(profile)
    }
}

struct PrivacyRepository: Sendable {
    let backend: any ProfilePhase3BackendServing
    func fetch() async throws -> PrivacyPreferences { try await backend.privacyPreferences() }
    func update(_ preferences: PrivacyPreferences) async throws -> PrivacyPreferences {
        try await backend.updatePrivacyPreferences(preferences)
    }
}

struct DataLifecycleRepository: Sendable {
    let backend: any ProfilePhase3BackendServing
    func deletionImpact(videoId: UUID) async throws -> MediaDeletionImpact {
        try await backend.mediaDeletionImpact(videoId: videoId)
    }
    func deleteMedia(videoId: UUID, deletingDependentPosts: Bool) async throws {
        try await backend.deleteMedia(videoId: videoId, deletePosts: deletingDependentPosts)
    }
    func requestExport() async throws -> DataExportJob {
        try await backend.requestDataExport(scopes: DataExportScope.allCases)
    }
    func deleteAccount() async throws -> AccountDeletionJob { try await backend.requestAccountDeletion() }
}

@MainActor
protocol LocalMediaDeleting: AnyObject {
    func deleteLocalMediaIfPresent(videoId: UUID)
}

extension MediaStore: LocalMediaDeleting {
    func deleteLocalMediaIfPresent(videoId: UUID) {
        _ = removeAsset(videoId)
    }
}

@MainActor
struct MediaDeletionCoordinator {
    let repository: DataLifecycleRepository
    let localMedia: any LocalMediaDeleting

    func impact(for videoId: UUID) async throws -> MediaDeletionImpact {
        try await repository.deletionImpact(videoId: videoId)
    }

    func delete(videoId: UUID, confirmedDependentPosts: Bool) async throws {
        let impact = try await impact(for: videoId)
        guard !impact.requiresConfirmation || confirmedDependentPosts else {
            throw MediaDeletionError.dependencyConfirmationRequired(impact.postCount)
        }
        try await repository.deleteMedia(videoId: videoId, deletingDependentPosts: confirmedDependentPosts)
        localMedia.deleteLocalMediaIfPresent(videoId: videoId)
    }
}

enum MediaDeletionError: LocalizedError, Equatable {
    case dependencyConfirmationRequired(Int)

    var errorDescription: String? {
        switch self {
        case .dependencyConfirmationRequired(let count):
            "这条录像被 \(count) 条动态使用。确认后将同时删除相关动态；取消不会改变录像。"
        }
    }
}

final class AnalysisConsentStore: @unchecked Sendable {
    static let shared = AnalysisConsentStore()
    private let defaults: UserDefaults
    private let key = "kwils.privacy.allow-analysis"
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var allowsAutomaticAnalysis: Bool {
        lock.lock()
        defer { lock.unlock() }
        return defaults.bool(forKey: key)
    }

    func update(_ allowed: Bool) {
        lock.lock()
        defaults.set(allowed, forKey: key)
        lock.unlock()
    }
}

enum DevicePairingPresentationState: Equatable {
    case idle
    case searching
    case discovered
    case verifying
    case success
    case failed(String)
}

@MainActor
@Observable
final class ProfilePhase3ViewModel {
    private let devicesRepository: DeviceBindingRepository
    private let sportsRepository: SportsAnalyticsRepository
    private let privacyRepository: PrivacyRepository
    private let lifecycleRepository: DataLifecycleRepository

    var deviceBindings: [DeviceBinding] = []
    var sportsSummary: UserSportsSummary?
    var sportProfile: UserSportProfile?
    var privacyPreferences: PrivacyPreferences = .safeDefault
    var selectedRange: SportsAnalyticsRange = .thirtyDays
    var pairingState: DevicePairingPresentationState = .idle
    var isLoading = false
    var errorMessage: String?
    var exportJob: DataExportJob?
    var accountDeletionJob: AccountDeletionJob?
    var diagnosticReports: [UUID: DeviceDiagnosticReport] = [:]
    var activeOperation: String?
    var successMessage: String?

    private func begin(_ operation: String) -> Bool {
        guard activeOperation == nil else { return false }
        activeOperation = operation
        errorMessage = nil
        successMessage = nil
        return true
    }

    init(backend: any ProfilePhase3BackendServing = ProfilePhase3BackendClient()) {
        devicesRepository = DeviceBindingRepository(backend: backend)
        sportsRepository = SportsAnalyticsRepository(backend: backend)
        privacyRepository = PrivacyRepository(backend: backend)
        lifecycleRepository = DataLifecycleRepository(backend: backend)
    }

    func load(authenticated: Bool) async {
        guard authenticated else {
            deviceBindings = []
            sportsSummary = nil
            sportProfile = nil
            privacyPreferences = .safeDefault
            AnalysisConsentStore.shared.update(false)
            return
        }
        isLoading = true
        errorMessage = nil
        do {
            async let devices = devicesRepository.list()
            async let summary = sportsRepository.summary(range: selectedRange)
            async let profile = sportsRepository.profile()
            async let privacy = privacyRepository.fetch()
            let values = try await (devices, summary, profile, privacy)
            deviceBindings = values.0
            sportsSummary = values.1
            sportProfile = values.2
            privacyPreferences = values.3
            AnalysisConsentStore.shared.update(values.3.allowAnalysis)
        } catch {
            errorMessage = Self.message(for: error)
        }
        isLoading = false
    }

    func refreshSports(range: SportsAnalyticsRange) async {
        selectedRange = range
        do {
            sportsSummary = try await sportsRepository.summary(range: range)
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    @discardableResult
    func pair(deviceId: String, code: String, nickname: String?) async -> DeviceBinding? {
        guard begin("pair") else { return nil }
        defer { activeOperation = nil }
        pairingState = .verifying
        do {
            let binding = try await devicesRepository.pair(deviceId: deviceId, code: code, nickname: nickname)
            deviceBindings.removeAll { $0.id == binding.id }
            deviceBindings.insert(binding, at: 0)
            pairingState = .success
            successMessage = "设备绑定已保存。"
            return binding
        } catch {
            pairingState = .failed(Self.message(for: error))
            return nil
        }
    }

    func rename(_ binding: DeviceBinding, nickname: String) async {
        guard begin("rename") else { return }
        defer { activeOperation = nil }
        do {
            replace(try await devicesRepository.rename(bindingId: binding.id, nickname: nickname))
            successMessage = "设备昵称已保存。"
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func revoke(_ binding: DeviceBinding) async {
        guard begin("revoke") else { return }
        defer { activeOperation = nil }
        do {
            replace(try await devicesRepository.revoke(bindingId: binding.id))
            await EdgeGatewayCredentialStore.shared.removeToken(for: binding.deviceId)
            successMessage = "设备绑定已解除。"
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func runDiagnostics(_ binding: DeviceBinding) async {
        guard begin("diagnostics") else { return }
        defer { activeOperation = nil }
        do {
            diagnosticReports[binding.id] = try await devicesRepository.diagnostics(bindingId: binding.id)
            successMessage = "诊断报告已更新。"
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func savePrivacy(_ preferences: PrivacyPreferences) async -> Bool {
        guard begin("privacy") else { return false }
        defer { activeOperation = nil }
        do {
            let updated = try await privacyRepository.update(preferences)
            privacyPreferences = updated
            AnalysisConsentStore.shared.update(updated.allowAnalysis)
            successMessage = "隐私偏好已保存。"
            return true
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
    }

    func requestDataExport() async {
        guard begin("export") else { return }
        defer { activeOperation = nil }
        do {
            exportJob = try await lifecycleRepository.requestExport()
            switch exportJob?.state {
            case .notImplemented: errorMessage = exportJob?.message ?? "服务器尚未实现数据导出。"
            case .failed: errorMessage = exportJob?.message ?? "导出失败，请稍后重试。"
            case .queued, .preparing, .ready: successMessage = "导出任务状态已更新。"
            case nil: break
            }
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func deleteAccount() async {
        guard begin("deleteAccount") else { return }
        defer { activeOperation = nil }
        do {
            accountDeletionJob = try await lifecycleRepository.deleteAccount()
            if accountDeletionJob?.state == .failed {
                errorMessage = "账户删除失败，请稍后重试。"
            } else {
                successMessage = "账户删除任务状态已更新。"
            }
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    private func replace(_ binding: DeviceBinding) {
        guard let index = deviceBindings.firstIndex(where: { $0.id == binding.id }) else {
            deviceBindings.insert(binding, at: 0)
            return
        }
        deviceBindings[index] = binding
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "请求失败，请稍后重试。"
    }
}
