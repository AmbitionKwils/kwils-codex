import SwiftUI

struct ReferenceCaptureView: View {
    let onExit: () -> Void
    let openReplay: (Recording.ID) -> Void
    let openLibrary: () -> Void
    let openAIJobs: () -> Void
    var featureFlags: FeatureFlagConfiguration = .releaseDefault
    var captureContext: CaptureContext? = nil
    var captureAccessToken: CaptureAccessToken? = nil
    var validateCaptureAccess: CaptureAccessValidator? = nil
    var onSessionStarted: (UUID, CaptureContext) -> Void = { _, _ in }
    var onSessionSaved: (CaptureSessionReference) -> Void = { _ in }

    var body: some View {
        RecordView(
            onExit: onExit,
            openReplay: openReplay,
            featureFlags: featureFlags,
            captureContext: captureContext,
            captureAccessToken: captureAccessToken,
            validateCaptureAccess: validateCaptureAccess,
            onSessionStarted: onSessionStarted,
            onSessionSaved: onSessionSaved
        )
    }
}
