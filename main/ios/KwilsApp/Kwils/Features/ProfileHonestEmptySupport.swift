import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// ============================================================================
// M5 我的页 BLOCKED 入口诚实空状态第一批
// ----------------------------------------------------------------------------
// 覆盖 6 个既有 BLOCKED 入口：
// 1. profile.games        我的球局（后端无 /games / /matches，诚实空状态 + 跳转生涯/录制）
// 2. profile.orders       我的订单（后端无 /orders，真实支付不在范围内，诚实空状态 + 跳转会员）
// 3. profile.activities   活动记录（后端仅 /activity/jobs 且 job_type 含未映射值，诚实空状态）
// 4. settings.recording   录制偏好（复用真实本地 CaptureFramingGuidePreferencesStore + 只读 1080p60 默认）
// 5. settings.cache       缓存（真实磁盘缓存统计与安全清理，严禁触碰录像原片与分析目录）
// 6. settings.feedback    帮助反馈（后端无工单提交路由，诚实空状态 + 无敏诊断信息复制）
// ============================================================================

enum ProfileBlockedEntryKind: String, CaseIterable, Identifiable, Sendable {
    case games
    case orders
    case activities
    case recordingPreferences
    case cache
    case helpFeedback

    var id: String { rawValue }

    var controlID: String {
        switch self {
        case .games: "profile.games"
        case .orders: "profile.orders"
        case .activities: "profile.activities"
        case .recordingPreferences: "settings.recording"
        case .cache: "settings.cache"
        case .helpFeedback: "settings.feedback"
        }
    }

    var badgeText: String {
        switch self {
        case .games, .orders, .activities, .helpFeedback:
            "暂未开放"
        case .recordingPreferences:
            "本地偏好"
        case .cache:
            "本地磁盘"
        }
    }

    var icon: String {
        switch self {
        case .games: "figure.badminton"
        case .orders: "bag"
        case .activities: "clock.arrow.circlepath"
        case .recordingPreferences: "dial.medium"
        case .cache: "internaldrive"
        case .helpFeedback: "questionmark.circle"
        }
    }

    var title: String {
        switch self {
        case .games: "我的球局暂未开放"
        case .orders: "我的订单暂未开放"
        case .activities: "活动记录暂未开放"
        case .recordingPreferences: "录制偏好"
        case .cache: "本地缓存管理"
        case .helpFeedback: "帮助反馈暂未开放"
        }
    }

    var reason: String {
        switch self {
        case .games:
            "账号球局与约球报名后端接口尚未建设完成，这里不会展示虚构球局或报名记录。你可以先在「羽毛球生涯」查看本机真实录像与记分聚合数据。"
        case .orders:
            "支付与订单服务尚未开放，当前版本不接入真实支付，也不会生成伪造订单、金额或发票记录。你可以在「Kwils Pro」查看当前真实会员状态。"
        case .activities:
            "统一的赛事报名、签到与回放活动流尚未接入。服务端虽有媒体处理任务接口（/activity/jobs），但不覆盖活动记录且部分任务类型（如 community_transcode）尚未与客户端映射对齐，因此这里暂不混显或伪造记录。"
        case .recordingPreferences:
            "以下架机位参考线偏好已与录像工作区共享本机持久化存储，修改后立即生效；视频规格与音频降级保护当前为只读系统默认策略。"
        case .cache:
            "仅统计可安全清理的本机磁盘缓存（社区图片、网络请求缓存、临时文件），不含内存缓存。本地录像原片、记分分析与导出文件均受保护，不会被清理。"
        case .helpFeedback:
            "应用内反馈工单提交接口尚未开放，这里不会假装已发送。你可以先复制不含账号密码与令牌的基础诊断信息，用于离线反馈与问题排查。"
        }
    }

    var menuValue: String {
        switch self {
        case .games, .orders, .activities, .helpFeedback:
            "暂未开放"
        case .recordingPreferences:
            "本地"
        case .cache:
            "磁盘"
        }
    }
}

// MARK: - Local Disk Cache Inspection & Safe Clearing

enum ProfileLocalCacheCategory: String, CaseIterable, Identifiable, Sendable {
    case communityImages
    case urlCache
    case temporaryFiles

    var id: String { rawValue }

    var title: String {
        switch self {
        case .communityImages: "社区图片缓存"
        case .urlCache: "网络请求缓存"
        case .temporaryFiles: "临时文件"
        }
    }

    var subtitle: String {
        switch self {
        case .communityImages: "Caches/KwilsCommunityImages（磁盘缩略图与详情图）"
        case .urlCache: "URLCache 磁盘响应缓存"
        case .temporaryFiles: "系统 tmp 目录下的临时导出与预览文件"
        }
    }
}

struct ProfileLocalCacheItem: Identifiable, Equatable, Sendable {
    let category: ProfileLocalCacheCategory
    let bytes: Int64
    let fileCount: Int

    var id: ProfileLocalCacheCategory { category }
}

struct ProfileLocalCacheSummary: Equatable, Sendable {
    let items: [ProfileLocalCacheItem]
    let protectedMediaBytes: Int64
    let scannedAt: Date

    static let empty = ProfileLocalCacheSummary(
        items: ProfileLocalCacheCategory.allCases.map {
            ProfileLocalCacheItem(category: $0, bytes: 0, fileCount: 0)
        },
        protectedMediaBytes: 0,
        scannedAt: .distantPast
    )

    var totalPurgeableBytes: Int64 {
        items.reduce(0) { $0 + max($1.bytes, 0) }
    }

    var totalFileCount: Int {
        items.reduce(0) { $0 + max($1.fileCount, 0) }
    }

    var canClear: Bool {
        totalPurgeableBytes > 0 || totalFileCount > 0
    }
}

struct ProfileLocalCacheClearResult: Equatable, Sendable {
    let beforeBytes: Int64
    let afterBytes: Int64
    let removedFileCount: Int
    let failedItemCount: Int
    let updatedSummary: ProfileLocalCacheSummary

    var freedBytes: Int64 {
        max(0, beforeBytes - afterBytes)
    }

    var statusMessage: String {
        let freedText = ProfileLocalCacheService.formatBytes(freedBytes)
        if failedItemCount > 0 {
            return "已释放 \(freedText)，另有 \(failedItemCount) 项文件暂时无法删除（可能正在使用中）。"
        }
        if freedBytes == 0 && removedFileCount == 0 {
            return "当前没有可清理的磁盘缓存。"
        }
        return "已清理磁盘缓存，实际释放 \(freedText)。"
    }
}

struct ProfileLocalCacheLocations: Sendable {
    let communityImagesDirectory: URL
    let temporaryDirectory: URL
    let protectedDirectories: [URL]

    static func current(fileManager: FileManager = .default) -> Self {
        let cachesBase = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let communityImages = cachesBase.appendingPathComponent("KwilsCommunityImages", isDirectory: true)
        let tempDir = fileManager.temporaryDirectory

        var protected: [URL] = []
        if let appSupport = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        ) {
            protected.append(appSupport.appendingPathComponent("KwilsMedia", isDirectory: true))
            protected.append(appSupport.appendingPathComponent("Kwils/Sessions", isDirectory: true))
            protected.append(appSupport.appendingPathComponent("KwilsMediaExports", isDirectory: true))
        }

        return Self(
            communityImagesDirectory: communityImages,
            temporaryDirectory: tempDir,
            protectedDirectories: protected
        )
    }
}

struct ProfileLocalCacheService: Sendable {
    private let locations: ProfileLocalCacheLocations
    private let urlCacheDiskBytesProvider: @Sendable () -> Int64
    private let urlCacheClearAction: @Sendable () -> Void

    init(
        locations: ProfileLocalCacheLocations = .current(),
        urlCacheDiskBytesProvider: @escaping @Sendable () -> Int64 = {
            Int64(max(URLCache.shared.currentDiskUsage, 0))
        },
        urlCacheClearAction: @escaping @Sendable () -> Void = {
            URLCache.shared.removeAllCachedResponses()
        }
    ) {
        self.locations = locations
        self.urlCacheDiskBytesProvider = urlCacheDiskBytesProvider
        self.urlCacheClearAction = urlCacheClearAction
    }

    func scan(referenceDate: Date = .now) -> ProfileLocalCacheSummary {
        let imageMetrics = Self.directoryMetrics(at: locations.communityImagesDirectory)
        let tempMetrics = Self.directoryMetrics(
            at: locations.temporaryDirectory,
            excluding: locations.protectedDirectories + [locations.communityImagesDirectory]
        )
        let urlDiskBytes = max(urlCacheDiskBytesProvider(), 0)
        let protectedBytes = locations.protectedDirectories.reduce(Int64(0)) { partial, dir in
            partial + Self.directoryMetrics(at: dir).bytes
        }

        return ProfileLocalCacheSummary(
            items: [
                ProfileLocalCacheItem(
                    category: .communityImages,
                    bytes: imageMetrics.bytes,
                    fileCount: imageMetrics.fileCount
                ),
                ProfileLocalCacheItem(
                    category: .urlCache,
                    bytes: urlDiskBytes,
                    fileCount: urlDiskBytes > 0 ? 1 : 0
                ),
                ProfileLocalCacheItem(
                    category: .temporaryFiles,
                    bytes: tempMetrics.bytes,
                    fileCount: tempMetrics.fileCount
                ),
            ],
            protectedMediaBytes: protectedBytes,
            scannedAt: referenceDate
        )
    }

    func clearPurgeable(referenceDate: Date = .now) -> ProfileLocalCacheClearResult {
        let before = scan(referenceDate: referenceDate)
        let fileManager = FileManager.default
        var removedCount = 0
        var failedCount = 0

        let imageClear = Self.clearDirectoryContents(
            at: locations.communityImagesDirectory,
            excluding: locations.protectedDirectories,
            recreateIfMissing: false,
            fileManager: fileManager
        )
        removedCount += imageClear.removedCount
        failedCount += imageClear.failedCount

        urlCacheClearAction()

        let tempClear = Self.clearDirectoryContents(
            at: locations.temporaryDirectory,
            excluding: locations.protectedDirectories + [locations.communityImagesDirectory],
            recreateIfMissing: false,
            fileManager: fileManager
        )
        removedCount += tempClear.removedCount
        failedCount += tempClear.failedCount

        let after = scan(referenceDate: referenceDate)
        return ProfileLocalCacheClearResult(
            beforeBytes: before.totalPurgeableBytes,
            afterBytes: after.totalPurgeableBytes,
            removedFileCount: removedCount,
            failedItemCount: failedCount,
            updatedSummary: after
        )
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let clamped = max(bytes, 0)
        if clamped >= 1_073_741_824 {
            return String(format: "%.2f GB", Double(clamped) / 1_073_741_824)
        }
        if clamped >= 1_048_576 {
            return String(format: "%.1f MB", Double(clamped) / 1_048_576)
        }
        if clamped >= 1024 {
            return String(format: "%.0f KB", Double(clamped) / 1024)
        }
        return "\(clamped) B"
    }

    private struct DirectoryMetrics {
        let bytes: Int64
        let fileCount: Int
    }

    private struct DirectoryClearStats {
        let removedCount: Int
        let failedCount: Int
    }

    private static func directoryMetrics(at directory: URL, excluding excludedURLs: [URL] = []) -> DirectoryMetrics {
        let fileManager = FileManager.default
        let standardizedRoot = directory.resolvingSymlinksInPath().standardizedFileURL
        guard fileManager.fileExists(atPath: standardizedRoot.path) else {
            return DirectoryMetrics(bytes: 0, fileCount: 0)
        }
        let excludedPaths = excludedURLs.map { $0.resolvingSymlinksInPath().standardizedFileURL.path }
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = fileManager.enumerator(
            at: standardizedRoot,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return DirectoryMetrics(bytes: 0, fileCount: 0)
        }

        var totalBytes: Int64 = 0
        var count = 0
        for case let fileURL as URL in enumerator {
            let path = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
            if excludedPaths.contains(where: { isSameOrDescendant(path: path, rootPath: $0) }) {
                enumerator.skipDescendants()
                continue
            }
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else {
                continue
            }
            let size = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0
            totalBytes += Int64(max(size, 0))
            count += 1
        }
        return DirectoryMetrics(bytes: totalBytes, fileCount: count)
    }

    private static func clearDirectoryContents(
        at directory: URL,
        excluding excludedURLs: [URL],
        recreateIfMissing: Bool,
        fileManager: FileManager
    ) -> DirectoryClearStats {
        let standardizedRoot = directory.resolvingSymlinksInPath().standardizedFileURL
        guard fileManager.fileExists(atPath: standardizedRoot.path) else {
            if recreateIfMissing {
                try? fileManager.createDirectory(at: standardizedRoot, withIntermediateDirectories: true)
            }
            return DirectoryClearStats(removedCount: 0, failedCount: 0)
        }
        let excludedPaths = excludedURLs.map { $0.resolvingSymlinksInPath().standardizedFileURL.path }
        guard let entries = try? fileManager.contentsOfDirectory(
            at: standardizedRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return DirectoryClearStats(removedCount: 0, failedCount: 1)
        }

        var removed = 0
        var failed = 0
        for entry in entries {
            let entryPath = entry.resolvingSymlinksInPath().standardizedFileURL.path
            if excludedPaths.contains(where: { isSameOrDescendant(path: entryPath, rootPath: $0) || isSameOrDescendant(path: $0, rootPath: entryPath) }) {
                continue
            }
            do {
                try fileManager.removeItem(at: entry)
                removed += 1
            } catch {
                failed += 1
            }
        }
        return DirectoryClearStats(removedCount: removed, failedCount: failed)
    }

    private static func isSameOrDescendant(path: String, rootPath: String) -> Bool {
        if path == rootPath { return true }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return path.hasPrefix(prefix)
    }
}

// MARK: - Shared Recording Preferences Summary & Adapter

struct ProfileRecordingPreferencesSummary: Equatable, Sendable {
    let preferences: CaptureFramingGuidePreferences
    let targetProfile: CaptureVideoTargetProfile

    var videoProfileTitle: String {
        let heightLabel = targetProfile.height == 1080 ? "1080p" : "\(targetProfile.width)×\(targetProfile.height)"
        return "\(heightLabel)\(targetProfile.preferredFPS)（回退 \(heightLabel)\(targetProfile.fallbackFPS)）"
    }

    var rowSummaryText: String {
        let guideLabel = preferences.isGuideVisible ? preferences.courtLineMode.shortLabel : "参考线关"
        let heightLabel = targetProfile.height == 1080 ? "1080p" : "\(targetProfile.height)p"
        return "\(guideLabel) · \(heightLabel)\(targetProfile.preferredFPS)"
    }

    var detailSummaryText: String {
        if !preferences.isGuideVisible {
            return "参考线已关闭 · 目标 \(targetProfile.height)p\(targetProfile.preferredFPS)"
        }
        return "\(preferences.courtLineMode.shortLabel) · \(preferences.mountPerspective.shortLabel) · \(targetProfile.height)p\(targetProfile.preferredFPS)"
    }

    static func current(
        store: CaptureFramingGuidePreferencesStore = CaptureFramingGuidePreferencesStore()
    ) -> Self {
        Self(
            preferences: store.load(),
            targetProfile: .badmintonDefault1080p60
        )
    }
}

// MARK: - Secret-Free Help & Feedback Diagnostics Snapshot

struct ProfileDiagnosticSnapshot: Equatable, Sendable {
    let bundleID: String
    let appVersion: String
    let buildNumber: String
    let isAuthenticated: Bool
    let localRecordingsCount: Int
    let environmentLabel: String?

    var formattedText: String {
        var lines = [
            "Kwils 基础诊断信息（不含账号密码、令牌或私有媒体地址）",
            "Bundle ID: \(bundleID)",
            "版本: \(appVersion) (\(buildNumber))",
            "登录状态: \(isAuthenticated ? "已登录" : "游客")",
            "本机录像数: \(max(localRecordingsCount, 0))",
        ]
        if let environmentLabel, !environmentLabel.isEmpty {
            lines.append("环境: \(environmentLabel)")
        }
        return lines.joined(separator: "\n")
    }

    static func current(
        bundle: Bundle = .main,
        isAuthenticated: Bool,
        localRecordingsCount: Int
    ) -> Self {
        let envLabel: String?
        #if DEBUG
        envLabel = BackendRuntimeConfiguration.environment.rawValue
        #else
        envLabel = nil
        #endif
        return Self(
            bundleID: bundle.bundleIdentifier ?? "com.kwils.app",
            appVersion: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知",
            buildNumber: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "未知",
            isAuthenticated: isAuthenticated,
            localRecordingsCount: localRecordingsCount,
            environmentLabel: envLabel
        )
    }
}

// MARK: - Reusable Honest Empty State Card (No Line-Limit Clipping)

struct ProfileHonestEmptyCard<Actions: View>: View {
    let kind: ProfileBlockedEntryKind
    var subtitle: String? = nil
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: kind.icon)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(ReferenceDesign.ink)
                        .frame(width: 46, height: 46)
                        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(kind.title)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(ReferenceDesign.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(kind.badgeText)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(ReferenceDesign.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(ReferenceDesign.canvas, in: Capsule())
                    }
                    Spacer(minLength: 0)
                }

                Text(subtitle ?? kind.reason)
                    .font(.system(size: 13))
                    .foregroundStyle(ReferenceDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 10) {
                    actions()
                }
                .padding(.top, 2)
            }
            .padding(16)
        }
    }
}

struct ProfilePasteboardHelper {
    static func copy(_ text: String) -> Bool {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        return true
        #else
        return false
        #endif
    }
}
