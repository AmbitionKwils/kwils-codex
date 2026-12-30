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

        // 后端缺失的四个入口必须显式标注「暂未开放」
        XCTAssertEqual(ProfileBlockedEntryKind.games.badgeText, "暂未开放")
        XCTAssertEqual(ProfileBlockedEntryKind.orders.badgeText, "暂未开放")
        XCTAssertEqual(ProfileBlockedEntryKind.activities.badgeText, "暂未开放")
        XCTAssertEqual(ProfileBlockedEntryKind.helpFeedback.badgeText, "暂未开放")
    }

    func testServerActivityJobTypeCommunityTranscodeRemainsUnmapped() {
        // 说明活动记录暂不直连 /activity/jobs 的真实类型缺口：
        // main/server/src/db/database.ts 会写入 job_type = 'community_transcode'。
        XCTAssertNil(ProcessingJobType(rawValue: "community_transcode"))
    }

    // MARK: - 2. Local Disk Cache Scan & Safe Clearing

    func testCacheScanHandlesMissingDirectoriesWithoutError() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let locations = ProfileLocalCacheLocations(
            communityImagesDirectory: root.appendingPathComponent("missing-images", isDirectory: true),
            temporaryDirectory: root.appendingPathComponent("missing-tmp", isDirectory: true),
            protectedDirectories: [root.appendingPathComponent("missing-media", isDirectory: true)]
        )
        let service = ProfileLocalCacheService(
            locations: locations,
            urlCacheDiskBytesProvider: { 0 },
            urlCacheClearAction: {}
        )

        let summary = service.scan()
        XCTAssertEqual(summary.totalPurgeableBytes, 0)
        XCTAssertEqual(summary.totalFileCount, 0)
        XCTAssertEqual(summary.protectedMediaBytes, 0)
        XCTAssertFalse(summary.canClear)
    }

    func testCacheScanSeparatesPurgeableAndProtectedDirectories() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let imagesDir = root.appendingPathComponent("KwilsCommunityImages", isDirectory: true)
        let tmpDir = root.appendingPathComponent("tmp", isDirectory: true)
        let mediaDir = root.appendingPathComponent("KwilsMedia", isDirectory: true)
        let sessionsDir = root.appendingPathComponent("Kwils/Sessions", isDirectory: true)

        try writeBytes(count: 2_048, to: imagesDir.appendingPathComponent("thumb.jpg"))
        try writeBytes(count: 1_024, to: tmpDir.appendingPathComponent("preview.mp4"))
        try writeBytes(count: 8_192, to: mediaDir.appendingPathComponent("media-state.json"))
        try writeBytes(count: 4_096, to: sessionsDir.appendingPathComponent("s1/metadata/analysis.json"))

        let locations = ProfileLocalCacheLocations(
            communityImagesDirectory: imagesDir,
            temporaryDirectory: tmpDir,
            protectedDirectories: [mediaDir, sessionsDir]
        )
        let service = ProfileLocalCacheService(
            locations: locations,
            urlCacheDiskBytesProvider: { 512 },
            urlCacheClearAction: {}
        )

        let summary = service.scan()
        XCTAssertTrue(summary.canClear)
        XCTAssertGreaterThan(summary.totalPurgeableBytes, 0)
        XCTAssertGreaterThan(summary.protectedMediaBytes, 0)
        XCTAssertEqual(summary.totalFileCount, 3)

        let imageItem = summary.items.first { $0.category == .communityImages }
        let urlItem = summary.items.first { $0.category == .urlCache }
        let tempItem = summary.items.first { $0.category == .temporaryFiles }
        XCTAssertEqual(imageItem?.fileCount, 1)
        XCTAssertEqual(urlItem?.bytes, 512)
        XCTAssertEqual(tempItem?.fileCount, 1)
    }

    func testClearPurgeableRemovesOnlyCacheAndPreservesProtectedRecordings() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let imagesDir = root.appendingPathComponent("KwilsCommunityImages", isDirectory: true)
        let tmpDir = root.appendingPathComponent("tmp", isDirectory: true)
        let protectedNestedInTmp = tmpDir.appendingPathComponent("KwilsMedia", isDirectory: true)
        let originalFile = protectedNestedInTmp.appendingPathComponent("original.mov")
        let cachedImage = imagesDir.appendingPathComponent("a.jpg")
        let tempExport = tmpDir.appendingPathComponent("export.mp4")

        try writeBytes(count: 4_096, to: cachedImage)
        try writeBytes(count: 2_048, to: tempExport)
        try writeBytes(count: 16_384, to: originalFile)

        var urlCacheCleared = false
        var simulatedURLCacheBytes: Int64 = 1_024

        let locations = ProfileLocalCacheLocations(
            communityImagesDirectory: imagesDir,
            temporaryDirectory: tmpDir,
            protectedDirectories: [protectedNestedInTmp]
        )
        let service = ProfileLocalCacheService(
            locations: locations,
            urlCacheDiskBytesProvider: { simulatedURLCacheBytes },
            urlCacheClearAction: {
                urlCacheCleared = true
                simulatedURLCacheBytes = 0
            }
        )

        let result = service.clearPurgeable()

        XCTAssertTrue(urlCacheCleared)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cachedImage.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempExport.path))
        // 受保护的录像文件必须完整保留
        XCTAssertTrue(FileManager.default.fileExists(atPath: originalFile.path))
        XCTAssertEqual(result.failedItemCount, 0)
        XCTAssertEqual(result.removedFileCount, 2)
        XCTAssertEqual(result.afterBytes, 0)
        XCTAssertEqual(result.freedBytes, result.beforeBytes)
        XCTAssertGreaterThan(result.freedBytes, 0)
        XCTAssertGreaterThan(result.updatedSummary.protectedMediaBytes, 0)
        XCTAssertTrue(result.statusMessage.contains("实际释放"))
    }

    func testClearPurgeableOnEmptyCacheReportsZeroFreedHonestly() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let locations = ProfileLocalCacheLocations(
            communityImagesDirectory: root.appendingPathComponent("images", isDirectory: true),
            temporaryDirectory: root.appendingPathComponent("tmp", isDirectory: true),
            protectedDirectories: []
        )
        let service = ProfileLocalCacheService(
            locations: locations,
            urlCacheDiskBytesProvider: { 0 },
            urlCacheClearAction: {}
        )

        let result = service.clearPurgeable()
        XCTAssertEqual(result.beforeBytes, 0)
        XCTAssertEqual(result.afterBytes, 0)
        XCTAssertEqual(result.freedBytes, 0)
        XCTAssertEqual(result.failedItemCount, 0)
        XCTAssertEqual(result.statusMessage, "当前没有可清理的磁盘缓存。")
    }

    func testByteFormattingCoversUnits() {
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(0), "0 B")
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(-10), "0 B")
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(512), "512 B")
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(1_024), "1 KB")
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(1_572_864), "1.5 MB")
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(1_610_612_736), "1.50 GB")
    }

    // MARK: - 3. Shared Recording Preferences Persistence

    func testRecordingPreferencesShareStoreAndRecoverFromCorruptData() {
        let suiteName = "kwils.profile.honest-empty.prefs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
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

    // MARK: - 4. Secret-Free Diagnostics Snapshot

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

    // MARK: - Helpers

    private func makeTempRoot() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-profile-cache-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func writeBytes(count: Int, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(repeating: 0x41, count: count).write(to: url, options: .atomic)
    }
}
