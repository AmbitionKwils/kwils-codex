import Foundation

enum AppRouteDestination: String, Codable, CaseIterable, Hashable, Sendable {
    case today
    case community
    case record
    case arena
    case profile
    case post
    case venue
    case match
    case session
    case sessionDetail = "session_detail"
    case replay
}

struct AppRoute: Codable, Hashable, Sendable {
    let destination: AppRouteDestination
    let resourceId: UUID?
    let captureContext: CaptureContext?

    init(destination: AppRouteDestination, resourceId: UUID?, captureContext: CaptureContext?) {
        self.destination = destination
        self.resourceId = resourceId
        self.captureContext = captureContext
    }

    static func record(context: CaptureContext) -> AppRoute {
        AppRoute(destination: .record, resourceId: nil, captureContext: context)
    }

    static func sessionDetail(id: UUID) -> AppRoute {
        session(id: id)
    }

    static func post(id: UUID) -> AppRoute {
        AppRoute(destination: .post, resourceId: id, captureContext: nil)
    }

    static func venue(id: UUID) -> AppRoute {
        AppRoute(destination: .venue, resourceId: id, captureContext: nil)
    }

    static func match(id: UUID) -> AppRoute {
        AppRoute(destination: .match, resourceId: id, captureContext: nil)
    }

    static func session(id: UUID) -> AppRoute {
        AppRoute(destination: .session, resourceId: id, captureContext: nil)
    }

    init?(url: URL) {
        if let route = Self.universalLinkRoute(url) {
            self = route
            return
        }
        guard url.scheme?.lowercased() == "kwils",
              let destinationName = url.host?.lowercased(),
              let destination = AppRouteDestination(rawValue: destinationName),
              [.post, .venue, .match, .session].contains(destination),
              let idText = url.pathComponents.dropFirst().first,
              let id = UUID(uuidString: idText)
        else { return nil }
        self.init(destination: destination, resourceId: id, captureContext: nil)
    }

    /// 社区分享用的 HTTPS Universal Link。只接受
    /// `https://kwils.app/community/posts/{UUID}`（允许结尾斜杠），其他 host、路径一律拒绝。
    /// 真正从系统唤起还依赖 Associated Domains 授权和 kwils.app 上的
    /// apple-app-site-association 文件，未完成真机验证前状态为 PARTIAL。
    static let universalLinkHost = "kwils.app"

    private static func universalLinkRoute(_ url: URL) -> AppRoute? {
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == universalLinkHost,
              url.user == nil, url.password == nil
        else { return nil }
        let segments = url.pathComponents.filter { $0 != "/" }
        guard segments.count == 3,
              segments[0] == "community",
              segments[1] == "posts",
              let id = UUID(uuidString: segments[2])
        else { return nil }
        return .post(id: id)
    }
}

// MARK: - Creator 组合契约（CommunityInteractions.md · Creator Boundary Contract）

/// 社区发起的 Creator Studio 请求。社区只拥有请求本身，Creator Studio 由组合根（AppShell）弹出。
struct CommunityCreatorRequest: Hashable, Sendable {
    let sourceAssetID: UUID
    let sourceSessionID: UUID?
    let sourceHighlightID: UUID?
    let requestedType: PostType
}

/// Creator Studio 交回给社区的结果。社区只消费 `CommunityMediaReference`。
enum CommunityCreatorResult: Hashable, Sendable {
    case rendered(CommunityMediaReference)
    case cancelled
}

/// 组合根注入给社区的打开 Creator Studio 的闭包。完成回调保证恰好调用一次。
typealias OpenCommunityCreator = (
    CommunityCreatorRequest,
    @escaping (CommunityCreatorResult) -> Void
) -> Void
