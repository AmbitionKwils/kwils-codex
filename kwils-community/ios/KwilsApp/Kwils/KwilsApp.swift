import SwiftUI

@main
struct KwilsApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: AppStore
    @State private var media: MediaStore

    init() {
        AppLaunchSignpostTracker.shared.start()
        let appStore = AppStore()
        #if DEBUG
        let mediaStore = MediaStore(
            seedIfEmpty: ProcessInfo.processInfo.environment["KWILS_PREVIEW"] == "1"
        )
        let uiScenario = ProcessInfo.processInfo.environment["KWILS_UI_SCENARIO"]
        if uiScenario == "replay-upload-failure" {
            let recording = Recording(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
                title: "UI 验收 · 上传失败",
                courtName: "自动化测试球场",
                duration: 42,
                createdAt: .now,
                tags: ["测试"],
                source: .camera,
                localURLString: nil,
                isHighlight: false,
                aiStatus: "兼容字段",
                scoreline: "待复盘",
                reviewNotes: "",
                syncState: .failed,
                syncOwner: .mediaPipeline
            )
            appStore.snapshot.recordings = [recording]
            mediaStore.prepareReplayFailureUITest(recording: recording)
            appStore.applyMediaPipelineStates(mediaStore.recordingPipelineStates)
        } else if uiScenario == "ai-job-activity" {
            mediaStore.prepareAIActivityUITest()
        } else if uiScenario == "remote-cleanup-failure" {
            mediaStore.prepareRemoteTerminationUITest()
        }
        #else
        let mediaStore = MediaStore(seedIfEmpty: false)
        #endif
        _store = State(initialValue: appStore)
        _media = State(initialValue: mediaStore)
    }

    var body: some Scene {
        WindowGroup {
            AppShell()
                .environment(store)
                .environment(media)
                .environment(\.aiService, .live)
                .preferredColorScheme(.light)
                .task(id: scenePhase) {
                    #if DEBUG
                    guard ProcessInfo.processInfo.environment["KWILS_UI_SCENARIO"] == nil else { return }
                    #endif
                    if scenePhase == .active {
                        await media.beginJobStatusUpdates()
                    } else {
                        media.stopJobStatusUpdates()
                        if scenePhase == .background {
                            media.flushPersistence()
                        }
                    }
                }
        }
    }
}
