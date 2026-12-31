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
// 5. settings.cache       缓存（统计和清理可重建的图片与网络缓存）
// 6. settings.feedback    帮助反馈（后端无工单提交路由，系统分享与复制基础诊断信息）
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
        case .games, .orders, .activities:
            "暂未开放"
        case .helpFeedback:
            "系统分享"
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
        case .helpFeedback: "反馈诊断信息"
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
            "参考线设置保存在此设备。打开录像即可查看效果。视频规格与麦克风降级策略由录像工作区管理。"
        case .cache:
            "统计可重建的社区图片和网络响应的磁盘占用。清理后，社区图片和响应可能需要重新下载。"
        case .helpFeedback:
            "应用内工单暂未开放。你可以复制基础诊断信息，或通过系统分享选择其他 App 与接收方，自行发送。"
        }
    }

    var menuValue: String {
        switch self {
        case .games, .orders, .activities:
            "暂未开放"
        case .helpFeedback:
            "诊断与分享"
        case .recordingPreferences:
            "本地"
        case .cache:
            "磁盘"
        }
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
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(ReferenceDesign.ink)
                        .frame(width: 46, height: 46)
                        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(kind.title)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(ReferenceDesign.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(kind.badgeText)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(ReferenceDesign.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(ReferenceDesign.canvas, in: Capsule())
                    }
                    Spacer(minLength: 0)
                }

                Text(subtitle ?? kind.reason)
                    .font(.footnote)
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
