import Foundation
import XCTest
@testable import Kwils

final class ProfileHonestEmptyTests: XCTestCase {

    // MARK: - 1. Six Blocked Entry Metadata

    func testAllSixBlockedEntriesExposeHonestMetadataWithoutMockClaims() {
        let kinds = ProfileBlockedEntryKind.allCases
        XCTAssertEqual(kinds.count, 6)
        let expectedIDs: Set<String> = [
            "profile.games",
            "profile.orders",
            "profile.activities",
            "settings.recording",
            "settings.cache",
            "settings.feedback",
        ]
        XCTAssertEqual(Set(kinds.map(\.controlID)), expectedIDs)

        for kind in kinds {
            XCTAssertFalse(kind.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(kind.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(kind.badgeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(kind.icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }

        // 标注尚未开放的后端入口和可用的反馈交接路径
        XCTAssertEqual(ProfileBlockedEntryKind.games.badgeText, "暂未开放")
        XCTAssertEqual(ProfileBlockedEntryKind.orders.badgeText, "暂未开放")
        XCTAssertEqual(ProfileBlockedEntryKind.activities.badgeText, "暂未开放")
        XCTAssertEqual(ProfileBlockedEntryKind.helpFeedback.badgeText, "系统分享")
    }

    func testServerActivityJobTypeCommunityTranscodeRemainsUnmapped() {
        // 说明活动记录暂不直连 /activity/jobs 的真实类型缺口：
        // main/server/src/db/database.ts 会写入 job_type = 'community_transcode'。
        XCTAssertNil(ProcessingJobType(rawValue: "community_transcode"))
    }

    // MARK: - 2. Shared Recording Preferences Persistence

    func testRecordingPreferencesShareStoreAndRecoverFromCorruptData() throws {
        let suiteName = "kwils.profile.honest-empty.prefs.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = CaptureFramingGuidePreferencesStore(defaults: defaults, key: "prefs.key")
        let initial = ProfileRecordingPreferencesSummary.current(store: store)
        XCTAssertEqual(initial.preferences, .default)
        XCTAssertEqual(initial.rowSummaryText, "双打 · 1080p60")
        XCTAssertEqual(initial.videoProfileTitle, "1080p60（回退 1080p30）")

        var updated = initial.preferences
        updated.isGuideVisible = false
        updated.courtLineMode = .singles
        updated.mountPerspective = .sideline
        updated.showsSafeZone = false
        store.save(updated)

        let reloaded = ProfileRecordingPreferencesSummary.current(store: store)
        XCTAssertEqual(reloaded.preferences, updated)
        XCTAssertEqual(reloaded.rowSummaryText, "参考线关 · 1080p60")
        XCTAssertEqual(reloaded.detailSummaryText, "参考线已关闭 · 目标 1080p60")

        // 损坏 JSON 必须安全回退默认值，不能崩溃
        defaults.set(Data("not-json".utf8), forKey: "prefs.key")
        let recovered = ProfileRecordingPreferencesSummary.current(store: store)
        XCTAssertEqual(recovered.preferences, .default)

        // 重置后恢复默认
        store.reset()
        let afterReset = ProfileRecordingPreferencesSummary.current(store: store)
        XCTAssertEqual(afterReset.preferences, .default)
    }

    // MARK: - 3. Secret-Free Diagnostics Snapshot

    func testDiagnosticSnapshotOmitsSensitiveCredentials() {
        let snapshot = ProfileDiagnosticSnapshot(
            bundleID: "com.kwils.app",
            appVersion: "1.2.3",
            buildNumber: "45",
            isAuthenticated: true,
            localRecordingsCount: 7,
            environmentLabel: "staging"
        )
        let text = snapshot.formattedText
        XCTAssertTrue(text.contains("com.kwils.app"))
        XCTAssertTrue(text.contains("1.2.3 (45)"))
        XCTAssertTrue(text.contains("已登录"))
        XCTAssertTrue(text.contains("本机录像数: 7"))
        XCTAssertTrue(text.contains("staging"))
        XCTAssertFalse(text.lowercased().contains("bearer "))
        XCTAssertFalse(text.lowercased().contains("password="))
        XCTAssertFalse(text.lowercased().contains("secret="))
        XCTAssertFalse(text.lowercased().contains("token="))
    }
}
