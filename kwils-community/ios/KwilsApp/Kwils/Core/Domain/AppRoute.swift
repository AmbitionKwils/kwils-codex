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
        guard url.scheme?.lowercased() == "kwils",
              let destinationName = url.host?.lowercased(),
              let destination = AppRouteDestination(rawValue: destinationName),
              [.post, .venue, .match, .session].contains(destination),
              let idText = url.pathComponents.dropFirst().first,
              let id = UUID(uuidString: idText)
        else { return nil }
        self.init(destination: destination, resourceId: id, captureContext: nil)
    }
}
