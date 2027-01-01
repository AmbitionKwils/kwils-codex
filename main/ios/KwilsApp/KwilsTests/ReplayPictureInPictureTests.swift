import XCTest
@testable import Kwils

final class ReplayPictureInPictureTests: XCTestCase {
    private func state(_ phase: ReplayPiPState.Phase = .inline, supported: Bool = true,
                       source: Bool = true, failed: Bool = false, ready: Bool = true,
                       possible: Bool = true) -> ReplayPiPState {
        .resolve(phase: phase, supported: supported, hasSource: source,
                 failed: failed, ready: ready, possible: possible)
    }

    func testUnavailableReasons() {
        XCTAssertEqual(state(supported: false), .unavailable("设备不支持画中画"))
        XCTAssertEqual(state(source: false), .unavailable("没有可播放的视频"))
        XCTAssertEqual(state(failed: true, ready: false), .unavailable("视频加载失败"))
        XCTAssertEqual(state(ready: false), .unavailable("视频画面尚未就绪"))
        XCTAssertEqual(state(possible: false), .unavailable("系统当前无法启动画中画"))
        XCTAssertFalse(state(possible: false).enabled)
    }

    func testReadyAndTransitions() {
        XCTAssertEqual(state(), .ready)
        XCTAssertTrue(state().enabled)
        XCTAssertFalse(state(.starting).enabled)
        XCTAssertFalse(state(.stopping).enabled)
    }

    func testActiveCanAlwaysStopEvenWhenSourceChanges() {
        let active = state(.active, source: false, ready: false, possible: false)
        XCTAssertEqual(active, .active)
        XCTAssertTrue(active.enabled)
        XCTAssertEqual(active.title, "退出画中画")
    }
}
