import XCTest
@testable import Kwils

final class ProfilePhase3Tests: XCTestCase {
    func testPrivacySafeDefaultKeepsRecordingPrivateAndAnalysisOff() {
        let value = PrivacyPreferences.safeDefault
        XCTAssertEqual(value.defaultRecordingVisibility, .private)
        XCTAssertFalse(value.autoCloudUpload)
        XCTAssertFalse(value.allowAnalysis)
        XCTAssertFalse(value.allowCommunityReuse)
        XCTAssertFalse(value.locationSharing)
        XCTAssertFalse(value.analyticsConsent)
    }

    @MainActor
    func testMediaDeletionRequiresExplicitPostDependencyConfirmation() async throws {
        let backend = ProfilePhase3BackendStub()
        let localMedia = LocalMediaDeletionSpy()
        let coordinator = MediaDeletionCoordinator(
            repository: DataLifecycleRepository(backend: backend),
            localMedia: localMedia
        )
        let id = UUID()

        do {
            try await coordinator.delete(videoId: id, confirmedDependentPosts: false)
            XCTFail("Expected dependency confirmation")
        } catch {
            XCTAssertEqual(error as? MediaDeletionError, .dependencyConfirmationRequired(1))
        }
        let deletedBeforeConfirmation = await backend.wasMediaDeleted()
        XCTAssertFalse(deletedBeforeConfirmation)

        try await coordinator.delete(videoId: id, confirmedDependentPosts: true)
        let deletedAfterConfirmation = await backend.wasMediaDeleted()
        XCTAssertTrue(deletedAfterConfirmation)
        XCTAssertEqual(localMedia.deletedVideoIDs, [id])
    }

    func testAnalysisConsentCacheDefaultsOffAndPersistsExplicitChoice() {
        let suite = "kwils-profile-phase3-consent-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = AnalysisConsentStore(defaults: defaults)
        XCTAssertFalse(first.allowsAutomaticAnalysis)

        first.update(true)
        XCTAssertTrue(AnalysisConsentStore(defaults: defaults).allowsAutomaticAnalysis)

        first.update(false)
        XCTAssertFalse(AnalysisConsentStore(defaults: defaults).allowsAutomaticAnalysis)
    }

    @MainActor
    func testGuestProfileDoesNotLoadAccountDataAndForcesSafeConsent() async {
        AnalysisConsentStore.shared.update(true)
        let model = ProfilePhase3ViewModel(backend: ProfilePhase3BackendStub())

        await model.load(authenticated: false)

        XCTAssertTrue(model.deviceBindings.isEmpty)
        XCTAssertNil(model.sportsSummary)
        XCTAssertEqual(model.privacyPreferences.defaultRecordingVisibility, .private)
        XCTAssertFalse(AnalysisConsentStore.shared.allowsAutomaticAnalysis)
    }

    func testAdvancedAIEntitlementsRemainCentralizedValues() {
        let entitlements: Set<AppEntitlement> = [.advancedAnalytics, .cloudAI, .multiCamera]
        XCTAssertTrue(entitlements.contains(.advancedAnalytics))
        XCTAssertTrue(entitlements.contains(.cloudAI))
        XCTAssertTrue(entitlements.contains(.multiCamera))
    }
}

@MainActor
private final class LocalMediaDeletionSpy: LocalMediaDeleting {
    private(set) var deletedVideoIDs: [UUID] = []

    func deleteLocalMediaIfPresent(videoId: UUID) {
        deletedVideoIDs.append(videoId)
    }
}

private actor ProfilePhase3BackendStub: ProfilePhase3BackendServing {
    private var deleted = false

    func deviceBindings() async throws -> [DeviceBinding] { [] }

    func pairDevice(deviceId: String, code: String, nickname: String?) async throws -> DeviceBinding {
        DeviceBinding(
            id: UUID(),
            userId: UUID(),
            deviceId: deviceId,
            role: .owner,
            pairedAt: .now,
            lastSeenAt: .now,
            status: .paired,
            nickname: nickname ?? "",
            device: BoundDeviceDetail(
                name: "Test Edge",
                model: nil,
                firmware: nil,
                battery: nil,
                temperature: nil,
                storagePercent: nil,
                connection: "online",
                capabilities: []
            )
        )
    }

    func renameDevice(bindingId: UUID, nickname: String) async throws -> DeviceBinding {
        try await pairDevice(deviceId: "test-device", code: "123456", nickname: nickname)
    }

    func revokeDevice(bindingId: UUID) async throws -> DeviceBinding {
        let value = try await pairDevice(deviceId: "test-device", code: "123456", nickname: nil)
        return DeviceBinding(
            id: value.id,
            userId: value.userId,
            deviceId: value.deviceId,
            role: value.role,
            pairedAt: value.pairedAt,
            lastSeenAt: value.lastSeenAt,
            status: .revoked,
            nickname: value.nickname,
            device: value.device
        )
    }

    func sportProfile() async throws -> UserSportProfile {
        UserSportProfile(
            userId: UUID(),
            primarySport: "badminton",
            preferredHand: nil,
            skillLevel: nil,
            homeCity: nil,
            trainingGoal: nil,
            updatedAt: .now
        )
    }

    func updateSportProfile(_ profile: UserSportProfile) async throws -> UserSportProfile { profile }

    func sportsSummary(range: SportsAnalyticsRange) async throws -> UserSportsSummary {
        UserSportsSummary(
            range: range,
            sessionCount: 0,
            totalDuration: 0,
            highlightCount: 0,
            recentActivity: [],
            trend: [],
            movementMetrics: nil,
            rallyMetrics: nil
        )
    }

    func privacyPreferences() async throws -> PrivacyPreferences { .safeDefault }
    func updatePrivacyPreferences(_ preferences: PrivacyPreferences) async throws -> PrivacyPreferences { preferences }

    func mediaDeletionImpact(videoId: UUID) async throws -> MediaDeletionImpact {
        MediaDeletionImpact(
            videoId: videoId,
            postCount: 1,
            derivedHighlightCount: 2,
            analysisCount: 1,
            requiresConfirmation: true
        )
    }

    func deleteMedia(videoId: UUID, deletePosts: Bool) async throws { deleted = true }

    func requestDataExport(scopes: [DataExportScope]) async throws -> DataExportJob {
        DataExportJob(
            id: UUID(),
            scopes: scopes,
            state: .notImplemented,
            downloadPath: nil,
            message: "not implemented",
            createdAt: .now,
            updatedAt: .now
        )
    }

    func requestAccountDeletion() async throws -> AccountDeletionJob {
        AccountDeletionJob(id: UUID(), state: .completed)
    }

    func wasMediaDeleted() -> Bool { deleted }
}
