import XCTest

@MainActor
final class KwilsReplayUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIApplication().terminate()
    }

    func testCommunityPublishButtonStaysAboveBottomNavigation() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "community"
        app.launch()

        let publish = app.buttons["kwils.community.publish"]
        XCTAssertTrue(waitForHittable(publish, timeout: 8))

        let communityTab = app.buttons.matching(
            NSPredicate(format: "label == %@", "社区")
        ).firstMatch
        XCTAssertTrue(communityTab.waitForExistence(timeout: 2))
        XCTAssertLessThanOrEqual(publish.frame.maxY, communityTab.frame.minY)
    }

    func testRecoverableUploadFailureMovesThroughProgressToTerminalState() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "replay-upload-failure"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "replay"
        app.launch()

        let recording = app.buttons["kwils.replay.asset.10000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(recording.waitForExistence(timeout: 6))
        recording.tap()

        XCTAssertTrue(app.staticTexts["云端同步失败"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["上传连接超时"].exists)

        let retry = app.buttons["重试同步"]
        XCTAssertTrue(retry.exists)
        retry.tap()

        XCTAssertTrue(app.staticTexts["正在同步录像"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["本地处理已完成"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["重试同步"].exists)
    }

    func testCaptureKeepsLocalAndExternalSourcesInsideRecordingWorkspace() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "capture-lifecycle"
        app.launchEnvironment["KWILS_UI_TEST_PRO_CAPTURE"] = "1"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "record"
        app.launch()

        XCTAssertTrue(app.buttons["kwils.capture.record"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["kwils.capture.close"].exists)
        XCTAssertTrue(app.buttons["kwils.capture.settings"].exists)
        XCTAssertTrue(app.scrollViews["kwils.capture.device-selector"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["kwils.capture.snapshot"].exists)
        XCTAssertFalse(app.buttons["kwils.professional.camera.court-01"].exists)
    }

    func testCaptureEntryRoutesDirectlyIntoDeviceSelection() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TODAY_FIXTURE"] = "ready"
        app.launchEnvironment["KWILS_TAB"] = "today"
        app.launch()

        let entry = app.buttons["kwils.home.capture"]
        XCTAssertTrue(entry.waitForExistence(timeout: 6))
        entry.tap()

        XCTAssertTrue(app.buttons["kwils.capture.record"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.scrollViews["kwils.capture.device-selector"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["kwils.professional.camera.court-01"].exists)
    }

    func testRecordSimulatedLifecycleReachesSavedAndPlayback() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "capture-lifecycle"
        app.launchEnvironment["KWILS_UI_TEST_PRO_CAPTURE"] = "1"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "record"
        app.launch()

        let record = app.buttons["kwils.capture.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 6))
        XCTAssertTrue(waitForCaptureStatus("READY", in: app, timeout: 3))

        let readyScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        readyScreenshot.name = "Record Surface Ready"
        readyScreenshot.lifetime = .keepAlways
        add(readyScreenshot)

        record.tap()
        XCTAssertTrue(waitForCaptureStatus("REC", in: app, timeout: 3))
        XCTAssertTrue(app.buttons["kwils.capture.mark"].exists)

        let pause = app.buttons["kwils.capture.pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 2))
        pause.tap()
        XCTAssertTrue(waitForCaptureStatus("PAUSED", in: app, timeout: 3))

        let resume = app.buttons["kwils.capture.pause"]
        XCTAssertTrue(resume.waitForExistence(timeout: 2))
        resume.tap()
        XCTAssertTrue(waitForCaptureStatus("REC", in: app, timeout: 3))

        record.tap()
        XCTAssertTrue(waitForCaptureStatus("SAVED", in: app, timeout: 8))
        let playback = app.buttons["kwils.capture.playback"]
        XCTAssertTrue(waitForHittable(playback, timeout: 3))
        playback.tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["本地录像文件不可用"].exists)

        let recordingScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        recordingScreenshot.name = "Record Surface Saved"
        recordingScreenshot.lifetime = .keepAlways
        add(recordingScreenshot)
    }

    func testRecordingMarkerOpensCreatorRendersAndKeepsPublishPrivate() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "capture-lifecycle"
        app.launchEnvironment["KWILS_UI_TEST_PRO_CAPTURE"] = "1"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "record"
        app.launch()

        let record = app.buttons["kwils.capture.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 6))
        XCTAssertTrue(waitForCaptureStatus("READY", in: app, timeout: 3))
        record.tap()
        XCTAssertTrue(waitForCaptureStatus("REC", in: app, timeout: 3))

        sleep(1)
        let mark = app.buttons["kwils.capture.mark"]
        XCTAssertTrue(mark.waitForExistence(timeout: 2))
        mark.tap()
        record.tap()
        XCTAssertTrue(waitForCaptureStatus("SAVED", in: app, timeout: 12))

        let openReplay = app.buttons["kwils.capture.open-replay"]
        XCTAssertTrue(waitForHittable(openReplay, timeout: 3))
        openReplay.tap()
        XCTAssertTrue(app.navigationBars["素材详情"].waitForExistence(timeout: 6))

        let markerCreator = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "kwils.replay.marker-creator.")
        ).firstMatch
        XCTAssertTrue(scrollUntilHittable(markerCreator, in: app, swipes: 8))
        markerCreator.tap()

        XCTAssertTrue(app.descendants(matching: .any)["kwils.creator.studio"].waitForExistence(timeout: 6))
        let trimStart = app.sliders["kwils.creator.trim.start"]
        XCTAssertTrue(trimStart.waitForExistence(timeout: 3))
        trimStart.adjust(toNormalizedSliderPosition: 0.08)

        let aspect = app.segmentedControls["kwils.creator.aspect"]
        XCTAssertTrue(aspect.waitForExistence(timeout: 2))
        aspect.buttons["9:16"].tap()
        let framing = app.sliders["kwils.creator.framing"]
        XCTAssertTrue(framing.waitForExistence(timeout: 2))
        framing.adjust(toNormalizedSliderPosition: 0.62)

        let coverSource = app.segmentedControls["kwils.creator.cover.source"]
        XCTAssertTrue(coverSource.waitForExistence(timeout: 2))
        coverSource.buttons["手动选帧"].tap()
        let coverTime = app.sliders["kwils.creator.cover.time"]
        XCTAssertTrue(coverTime.waitForExistence(timeout: 2))
        coverTime.adjust(toNormalizedSliderPosition: 0.5)

        let render = app.buttons["kwils.creator.render"]
        XCTAssertTrue(scrollUntilHittable(render, in: app, swipes: 8))
        render.tap()

        let publish = app.buttons["kwils.creator.publish"]
        XCTAssertTrue(publish.waitForExistence(timeout: 35))
        publish.tap()
        XCTAssertTrue(app.descendants(matching: .any)["kwils.community.composer"].waitForExistence(timeout: 5))

        let next = app.buttons["kwils.community.composer.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 2))
        next.tap()
        let body = app.textViews["kwils.community.composer.body"]
        XCTAssertTrue(body.waitForExistence(timeout: 3))
        body.tap()
        body.typeText("真实录像标记生成的社区高光。")
        next.tap()
        XCTAssertTrue(app.textFields["kwils.community.composer.title"].waitForExistence(timeout: 3))
        next.tap()
        XCTAssertTrue(app.textFields["kwils.community.composer.tags"].waitForExistence(timeout: 3))
        next.tap()
        XCTAssertTrue(app.textFields["kwils.community.composer.location"].waitForExistence(timeout: 3))
        next.tap()

        let visibility = app.segmentedControls["kwils.community.composer.visibility"]
        XCTAssertTrue(visibility.waitForExistence(timeout: 3))
        XCTAssertTrue(visibility.buttons["仅自己"].isSelected)
        XCTAssertTrue(app.buttons["kwils.community.composer.publish"].isEnabled)
    }

    func testRecordFanZoomExpandsAndChangesContinuousZoomValue() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "capture-lifecycle"
        app.launchEnvironment["KWILS_UI_TEST_PRO_CAPTURE"] = "1"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "record"
        app.launch()

        let zoom = app.buttons["kwils.capture.zoom.fan"]
        XCTAssertTrue(zoom.waitForExistence(timeout: 6))
        XCTAssertTrue(waitForCaptureStatus("READY", in: app, timeout: 3))
        let initialValue = zoom.value as? String

        zoom.tap()
        let dial = app.otherElements["kwils.capture.zoom.dial"]
        XCTAssertTrue(dial.waitForExistence(timeout: 2))
        XCTAssertFalse(app.scrollViews["kwils.capture.device-selector"].exists)

        let start = dial.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.72))
        let end = dial.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.72))
        start.press(forDuration: 0.1, thenDragTo: end)

        guard let initialValue else {
            return XCTFail("连续变焦按钮没有暴露可验证的倍率值")
        }
        let valueChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", initialValue),
            object: zoom
        )
        XCTAssertEqual(XCTWaiter.wait(for: [valueChanged], timeout: 2), .completed)

        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Record Fan Zoom Expanded"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testRecordAIDrawerReportsMissingShuttleModelHonestly() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "capture-lifecycle"
        app.launchEnvironment["KWILS_UI_TEST_PRO_CAPTURE"] = "1"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "record"
        app.launch()

        let drawer = app.buttons["kwils.capture.ai.drawer"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 6))
        drawer.tap()

        XCTAssertTrue(app.buttons["kwils.capture.ai.pose"].waitForExistence(timeout: 3))
        let shuttle = app.buttons["kwils.capture.ai.shuttle"]
        XCTAssertTrue(shuttle.exists)
        shuttle.tap()

        let banner = app.staticTexts["kwils.capture.banner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 2))
        XCTAssertTrue(banner.label.contains("羽毛球追踪暂不可用"))
        XCTAssertTrue(banner.label.contains("本地录像不受影响"))
    }

    func testReferenceCaptureChoosesModeAndCameraInsideProfessionalWorkspace() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_TEST_PRO_CAPTURE"] = "1"
        app.launchEnvironment["KWILS_REFERENCE_CAPTURE"] = "1"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "record"
        app.launch()

        let record = app.buttons["kwils.capture.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["kwils.capture.mark"].exists)
        XCTAssertTrue(app.buttons["kwils.capture.snapshot"].exists)
        XCTAssertTrue(app.buttons["kwils.capture.settings"].exists)

        let homeScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        homeScreenshot.name = "Record Home Live Preview"
        homeScreenshot.lifetime = .keepAlways
        add(homeScreenshot)

        let aiDrawer = app.buttons["kwils.capture.ai.drawer"]
        XCTAssertTrue(aiDrawer.waitForExistence(timeout: 3))
        aiDrawer.tap()

        XCTAssertTrue(app.buttons["kwils.capture.ai.tracking"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["kwils.capture.ai.pose"].exists)
        XCTAssertTrue(app.buttons["kwils.capture.ai.court"].exists)
        XCTAssertTrue(app.buttons["精彩标记"].exists)
        XCTAssertTrue(app.buttons["kwils.capture.zoom.fan"].exists)
        XCTAssertTrue(app.scrollViews["kwils.capture.device-selector"].waitForExistence(timeout: 3))

        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Recording Fullscreen Workspace"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func waitForCaptureStatus(
        _ status: String,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) -> Bool {
        let statusText = app.staticTexts["kwils.capture.status"]
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", status),
            object: statusText
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitForHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func scrollUntilHittable(
        _ element: XCUIElement,
        in app: XCUIApplication,
        swipes: Int
    ) -> Bool {
        let safeFrame = app.frame.insetBy(dx: 8, dy: 64)
        for _ in 0..<swipes {
            if element.exists,
               element.isHittable,
               safeFrame.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) {
                return true
            }
            app.swipeUp()
        }
        return element.exists
            && element.isHittable
            && safeFrame.contains(CGPoint(x: element.frame.midX, y: element.frame.midY))
    }

    func testTodayRecordingOpensItsAssetDetailDirectly() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "replay-upload-failure"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "today"
        app.launch()

        let recording = app.buttons["kwils.home.recording.10000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(recording.waitForExistence(timeout: 6))

        let homeScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        homeScreenshot.name = "Today Recent Match Card"
        homeScreenshot.lifetime = .keepAlways
        add(homeScreenshot)

        recording.tap()

        XCTAssertTrue(app.navigationBars["素材详情"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["UI 验收 · 上传失败"].exists)
        XCTAssertTrue(app.buttons["播放 UI 验收 · 上传失败"].exists)
        XCTAssertTrue(app.staticTexts["剪辑与导出"].exists)
        XCTAssertTrue(app.staticTexts["源文件不在本机，下载或恢复同步后才能剪辑和导出。"].exists)

        let detailScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        detailScreenshot.name = "Replay Asset Detail Latest Style"
        detailScreenshot.lifetime = .keepAlways
        add(detailScreenshot)
    }

    func testTodayAvatarOpensProfileSurface() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "today"
        app.launch()

        let avatar = app.buttons["kwils.home.profile"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 6))
        XCTAssertTrue(waitForHittable(avatar, timeout: 3))
        avatar.tap()
        XCTAssertTrue(app.buttons["kwils.profile.homepage"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["个人资产"].exists)
        XCTAssertTrue(app.buttons["kwils.profile.cloud"].exists)
    }

    func testTodayActivityCenterShowsFailedUploadAndRetry() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "replay-upload-failure"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "today"
        app.launch()

        let activity = app.buttons["kwils.today.activity"]
        XCTAssertTrue(activity.waitForExistence(timeout: 6))
        activity.tap()

        XCTAssertTrue(app.navigationBars["后台活动"].waitForExistence(timeout: 3))
        XCTAssertTrue(
            app.buttons
                .matching(NSPredicate(format: "identifier BEGINSWITH 'kwils.activity.retry.'"))
                .firstMatch
                .waitForExistence(timeout: 3)
        )
    }

    func testGuestProfileShowsLoginAndHonestCloudState() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_TAB"] = "profile"
        app.launch()

        XCTAssertTrue(app.buttons["kwils.profile.login"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["游客模式"].exists)

        let cloud = app.buttons["kwils.profile.cloud"]
        XCTAssertTrue(cloud.exists)
        bringIntoSafeTapRegion(cloud, in: app)
        XCTAssertTrue(waitForHittable(cloud, timeout: 3))
        cloud.tap()

        XCTAssertTrue(app.scrollViews["kwils.profile.cloud.page"].waitForExistence(timeout: 3))
    }

    func testProfileAuthenticationUsesEightDigitAccountWithoutEmailVerification() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_TAB"] = "profile"
        app.launch()

        let login = app.buttons["kwils.profile.login"]
        XCTAssertTrue(login.waitForExistence(timeout: 6))
        bringIntoSafeTapRegion(login, in: app)
        XCTAssertTrue(waitForHittable(login, timeout: 3))
        login.tap()

        let account = app.textFields["kwils.auth.account-number"]
        XCTAssertTrue(account.waitForExistence(timeout: 3))
        XCTAssertEqual(account.value as? String, "8 位数字账号")
        XCTAssertFalse(app.staticTexts["邮箱"].exists)
        XCTAssertFalse(app.buttons["发送验证码"].exists)
    }

    func testGuestProfilePhase3RoutesShowSafeEmptyStates() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_TAB"] = "profile"
        app.launch()

        let sports = app.buttons["kwils.profile.sports"]
        XCTAssertTrue(sports.waitForExistence(timeout: 6))
        sports.tap()
        XCTAssertTrue(app.scrollViews["kwils.profile.sports.page"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["还没有运动数据"].exists)

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["kwils.profile.login"].waitForExistence(timeout: 6))

        let devices = app.buttons["kwils.profile.devices"]
        bringIntoSafeTapRegion(devices, in: app)
        XCTAssertTrue(waitForHittable(devices, timeout: 3))
        app.staticTexts["我的设备"].tap()
        XCTAssertTrue(app.scrollViews["kwils.profile.devices.page"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["登录后管理设备所有权"].exists)
        XCTAssertFalse(app.buttons["kwils.profile.device.add"].exists)

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["kwils.profile.login"].waitForExistence(timeout: 6))

        let privacy = app.buttons["kwils.profile.privacy"]
        bringIntoSafeTapRegion(privacy, in: app)
        XCTAssertTrue(waitForHittable(privacy, timeout: 3))
        app.staticTexts["隐私"].tap()
        XCTAssertTrue(app.scrollViews["kwils.profile.privacy.page"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["登录后管理隐私"].exists)
        XCTAssertTrue(app.staticTexts["游客模式采用最保守默认值：录像私有、AI 分析关闭。"].exists)
    }

    private func bringIntoSafeTapRegion(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            guard element.exists else {
                app.swipeUp()
                continue
            }
            let midpoint = element.frame.midY
            if midpoint > app.frame.height * 0.68 {
                app.swipeUp()
            } else if midpoint < app.frame.height * 0.18 {
                app.swipeDown()
            } else {
                return
            }
        }
    }

    func testProfileExpiredMembershipAndFullCloudStatesRenderFromOverride() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "profile"
        app.launchEnvironment["KWILS_PROFILE_MEMBERSHIP"] = "expired"
        app.launchEnvironment["KWILS_PROFILE_CLOUD"] = "full"
        app.launch()

        XCTAssertTrue(app.staticTexts["会员已过期"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["云空间满"].exists)
    }

    func testReplayRootPrioritizesTheUserLibrary() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "replay-upload-failure"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "replay"
        app.launch()

        XCTAssertTrue(app.navigationBars["回放"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["比赛与训练回放"].exists)
        XCTAssertTrue(app.buttons["打开最近回放，UI 验收 · 上传失败"].exists)
        XCTAssertTrue(app.segmentedControls["kwils.replay.filter"].exists)
        XCTAssertFalse(app.staticTexts["媒体工作台"].exists)
        XCTAssertFalse(app.staticTexts["现场 QA"].exists)
    }

    func testRemoteTerminationFailureRoutesToVisibleRetry() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "remote-cleanup-failure"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "replay"
        app.launch()

        let banner = app.buttons["kwils.replay.remote-cleanup"]
        XCTAssertTrue(banner.waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["有删除任务需要完成收尾"].exists)
        banner.tap()

        XCTAssertTrue(app.navigationBars["上传同步中心"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["删除任务收尾"].exists)
        XCTAssertTrue(app.staticTexts["UI 验收 · 双打训练"].exists)
        XCTAssertTrue(app.staticTexts["需要重试"].exists)
        XCTAssertTrue(app.staticTexts["云端录像保留"].exists)
        let retry = app.buttons["重试收尾"]
        if !retry.exists { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(retry.waitForExistence(timeout: 2))
    }

    func testReplayDeletionRequiresConfirmationAndRemovesLocalRecord() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "replay-upload-failure"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "replay"
        app.launch()

        let recording = app.buttons["kwils.replay.asset.10000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(recording.waitForExistence(timeout: 6))
        recording.tap()

        let delete = app.buttons["kwils.replay.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()
        let alert = app.alerts["从本机删除这条录像？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 2))
        XCTAssertTrue(
            alert.staticTexts[
                "将移除1 个上传任务。将向服务器请求终止 1 个进行中的上传或 AI 任务；此操作无法撤销。"
            ].exists
        )

        alert.buttons["取消"].tap()
        XCTAssertTrue(app.staticTexts["UI 验收 · 上传失败"].exists)

        delete.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 2))
        alert.buttons["移除本机记录"].tap()

        XCTAssertTrue(app.navigationBars["回放"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["kwils.replay.asset.10000000-0000-0000-0000-000000000001"].exists)
    }

    func testAIActivityOpensAttentionQueueAndShowsRunningWork() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "ai-job-activity"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "today"
        app.launch()

        let activity = app.buttons["kwils.ai.activity"]
        XCTAssertTrue(activity.waitForExistence(timeout: 6))
        XCTAssertEqual(activity.label, "AI 任务需要处理")
        activity.tap()

        XCTAssertTrue(app.navigationBars["AI 任务中心"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["回放生成"].exists)
        XCTAssertTrue(app.staticTexts["模型服务连接超时"].exists)
        XCTAssertTrue(app.buttons["重试任务"].exists)

        app.segmentedControls["kwils.ai.filter"].buttons["进行中"].tap()
        XCTAssertTrue(app.staticTexts["羽球追踪"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["已完成 62%，可以离开此页继续使用 Kwils。"].exists)
        XCTAssertTrue(app.staticTexts["UI 验收 · 羽球追踪素材"].exists)
    }

    func testNotificationCenterShowsUnreadResultAndRoutesToRecovery() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_UI_SCENARIO"] = "ai-job-activity"
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "today"
        app.launch()

        let notifications = app.buttons["kwils.notifications.open"]
        XCTAssertTrue(notifications.waitForExistence(timeout: 6))
        XCTAssertEqual(notifications.value as? String, "2 条未读")
        notifications.tap()

        let failedResult = app.buttons["回放生成失败"]
        XCTAssertTrue(failedResult.waitForExistence(timeout: 3))
        XCTAssertTrue((failedResult.value as? String)?.contains("模型服务连接超时") == true)
        failedResult.tap()

        XCTAssertTrue(app.navigationBars["AI 任务中心"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["重试任务"].exists)
    }

    func testCommunityHotCardOpensSocialDetailLayout() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_COMMUNITY_QA"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "community"
        app.launch()

        let card = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "这次防守反击终于打出来了")
        ).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 6))

        let feedScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        feedScreenshot.name = "Community Hot Feed"
        feedScreenshot.lifetime = .keepAlways
        add(feedScreenshot)

        card.tap()
        XCTAssertTrue(app.otherElements["kwils.community.detail"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["第二个回合的回位特别明显，录像复盘确实有用。"].waitForExistence(timeout: 3))

        let detailScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        detailScreenshot.name = "Community Social Detail"
        detailScreenshot.lifetime = .keepAlways
        add(detailScreenshot)
    }

    func testCommunityScrollOpenLikeBackAndLikeStatePersists() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_COMMUNITY_QA"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "community"
        app.launch()

        let firstCard = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "这次防守反击终于打出来了")
        ).firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 6))

        app.swipeUp()
        app.swipeDown()
        firstCard.tap()

        let likeButton = app.buttons["kwils.community.detail.like"]
        XCTAssertTrue(likeButton.waitForExistence(timeout: 3))
        XCTAssertEqual(likeButton.value as? String, "not liked")
        likeButton.tap()
        XCTAssertEqual(likeButton.value as? String, "liked")

        app.buttons["kwils.community.detail.back"].tap()
        XCTAssertTrue(firstCard.waitForExistence(timeout: 3))
        firstCard.tap()

        let likedButton = app.buttons["kwils.community.detail.like"]
        XCTAssertTrue(likedButton.waitForExistence(timeout: 3))
        XCTAssertEqual(likedButton.value as? String, "liked")
    }

    func testCommunityPerformanceFeedPaginatesThrough120Cards() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_COMMUNITY_QA"] = "1"
        app.launchEnvironment["KWILS_COMMUNITY_PERF_QA"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "community"
        let environment = ProcessInfo.processInfo.environment
        if let hlsURL = environment["KWILS_COMMUNITY_QA_HLS_URL"] {
            app.launchEnvironment["KWILS_COMMUNITY_QA_HLS_URL"] = hlsURL
        }
        if let thumbnailURL = environment["KWILS_COMMUNITY_QA_THUMBNAIL_URL"] {
            app.launchEnvironment["KWILS_COMMUNITY_QA_THUMBNAIL_URL"] = thumbnailURL
        }
        app.launch()

        let first = app.buttons["kwils.community.card.40000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))

        let last = app.buttons["kwils.community.card.40000000-0000-0000-0000-000000000120"]
        var swipeCount = 0
        while !last.exists && swipeCount < 45 {
            app.swipeUp(velocity: .fast)
            Thread.sleep(forTimeInterval: 0.12)
            swipeCount += 1
        }
        XCTAssertTrue(last.waitForExistence(timeout: 5), "The cursor feed did not reach post 120")

        if environment["KWILS_COMMUNITY_INSTRUMENTS"] == "1" {
            for _ in 0..<16 {
                app.swipeDown(velocity: .fast)
                Thread.sleep(forTimeInterval: 0.18)
            }
            for _ in 0..<16 {
                app.swipeUp(velocity: .fast)
                Thread.sleep(forTimeInterval: 0.18)
            }
        }
    }

    func testArenaV2SearchVenueDetailAndServerConfirmedJoinFlow() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "arena"
        app.launchEnvironment["KWILS_ARENA_JOIN_DELAY_MS"] = "2500"
        app.launch()

        XCTAssertTrue(app.staticTexts["Arena"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Arena V2"].exists)
        XCTAssertTrue(app.buttons["kwils.arena.city"].exists)
        XCTAssertTrue(app.buttons["kwils.arena.map"].exists)
        XCTAssertTrue(app.buttons["kwils.arena.filters"].exists)
        XCTAssertTrue(app.staticTexts["Nearby Venues"].exists)
        XCTAssertTrue(app.staticTexts["Match"].exists)
        XCTAssertTrue(app.staticTexts["赛事"].exists)
        XCTAssertTrue(app.staticTexts["附近运动"].exists)
        XCTAssertTrue(app.staticTexts["Kwils Capture"].waitForExistence(timeout: 3))

        let search = app.textFields["搜索球场、球局、赛事、约球"]
        XCTAssertTrue(search.exists)

        let venueMarker = app.buttons["kwils.arena.map.venue.21000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(venueMarker.waitForExistence(timeout: 6))
        venueMarker.tap()

        XCTAssertTrue(app.staticTexts["Court list"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Kwils Capture"].exists)
        XCTAssertTrue(app.buttons["kwils.arena.booking.request"].exists)
        app.buttons["kwils.arena.venue.detail"].tap()

        let joinButton = app.buttons["kwils.arena.match.join.22000000-0000-0000-0000-000000000001"]
        if !joinButton.waitForExistence(timeout: 2) {
            app.swipeUp()
        }
        XCTAssertTrue(joinButton.waitForExistence(timeout: 3))
        XCTAssertEqual(joinButton.label, "加入球局")
        joinButton.tap()

        XCTAssertTrue(app.staticTexts["loading"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["joined"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["4/4"].waitForExistence(timeout: 2))
    }

    func testArenaLevelRecommendationWithMissingSamplesStaysUnknown() {
        let app = openArenaLevelFilters(demo: "missing")
        let status = app.staticTexts["kwils.arena.level.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.contains("有效水平记录 4 / 5 场"))
        XCTAssertFalse(app.buttons["kwils.arena.level.apply"].exists)
    }

    func testArenaLevelRecommendationCanBeAppliedExplicitly() {
        let app = openArenaLevelFilters(demo: "ready")
        let status = app.staticTexts["kwils.arena.level.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.contains("推荐 4 级"))
        XCTAssertFalse(app.staticTexts["kwils.arena.level.active"].exists)

        let apply = app.buttons["kwils.arena.level.apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        if !apply.isHittable { app.swipeUp() }
        apply.tap()
        XCTAssertEqual(app.staticTexts["kwils.arena.level.active"].label, "当前按 4 级筛选球局")

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Arena level recommendation applied"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func openArenaLevelFilters(demo: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "arena"
        app.launchEnvironment["KWILS_ARENA_LEVEL_DEMO"] = demo
        app.launch()

        let filters = app.buttons["kwils.arena.filters"]
        XCTAssertTrue(filters.waitForExistence(timeout: 6))
        filters.tap()
        let assessment = app.buttons["kwils.arena.level.self"]
        XCTAssertTrue(assessment.waitForExistence(timeout: 5))
        assessment.tap()
        let level = app.buttons["3 级"]
        XCTAssertTrue(level.waitForExistence(timeout: 5))
        level.tap()
        return app
    }

    func testArenaVenueAndEventImagesStayInsideTheirCards() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "arena"
        app.launch()
        let viewport = app.frame.insetBy(dx: 0, dy: 100)

        let venueID = "21000000-0000-0000-0000-000000000001"
        let venueImage = app.descendants(matching: .any)
            .matching(identifier: "kwils.arena.venue.image.\(venueID)")
            .firstMatch
        let venueCard = app.descendants(matching: .any)
            .matching(identifier: "kwils.arena.venue.\(venueID)")
            .firstMatch

        for _ in 0..<5 where !viewport.intersects(venueCard.frame) {
            app.swipeUp()
        }
        XCTAssertTrue(venueImage.waitForExistence(timeout: 4))
        XCTAssertTrue(venueCard.exists)

        let venueScreenshot = XCTAttachment(screenshot: app.screenshot())
        venueScreenshot.name = "Arena venue card layout"
        venueScreenshot.lifetime = .keepAlways
        add(venueScreenshot)

        let firstEventID = "23000000-0000-0000-0000-000000000001"
        let secondEventID = "23000000-0000-0000-0000-000000000002"
        let firstEvent = app.descendants(matching: .any)
            .matching(identifier: "kwils.arena.event.\(firstEventID)")
            .firstMatch
        let secondEvent = app.descendants(matching: .any)
            .matching(identifier: "kwils.arena.event.\(secondEventID)")
            .firstMatch
        let firstEventImage = app.descendants(matching: .any)
            .matching(identifier: "kwils.arena.event.image.\(firstEventID)")
            .firstMatch

        for _ in 0..<12 where !viewport.intersects(firstEvent.frame) {
            app.swipeUp()
        }
        XCTAssertTrue(firstEvent.waitForExistence(timeout: 4))
        XCTAssertTrue(secondEvent.exists)
        XCTAssertTrue(firstEventImage.exists)
        XCTAssertFalse(
            firstEvent.frame.intersects(secondEvent.frame),
            "Adjacent event cards must not overlap: \(firstEvent.frame), \(secondEvent.frame)."
        )

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Arena venue and event card layout"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testArenaPhase3VenueCaptureCompletesAndReturnsToBookingSession() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_UI_TEST_PRO_CAPTURE"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "arena"
        app.launch()

        createReadyArenaCaptureBooking(in: app)
        let startCapture = app.buttons["kwils.arena.booking.start.capture"]
        XCTAssertTrue(startCapture.waitForExistence(timeout: 3))
        startCapture.tap()

        XCTAssertTrue(app.staticTexts["kwils.capture.arena.context"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["kwils.capture.arena.context"].label, "Arena · venue_camera")
        completeSimulatedRecording(in: app)
        returnFromCaptureToArena(in: app)

        let booking = app.buttons["kwils.arena.booking.current"]
        XCTAssertTrue(booking.waitForExistence(timeout: 6))
        booking.tap()
        XCTAssertTrue(app.staticTexts["录像已完成"].waitForExistence(timeout: 5))
        let viewSession = app.buttons["kwils.arena.booking.view.session"]
        XCTAssertTrue(viewSession.exists)
        viewSession.tap()
        XCTAssertTrue(app.navigationBars["素材详情"].waitForExistence(timeout: 5))
    }

    func testArenaPhase3OfflineVenueCameraFallsBackToPhoneAndKeepsContext() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_UI_TEST_PRO_CAPTURE"] = "1"
        app.launchEnvironment["KWILS_ARENA_EDGE_STATE"] = "offline"
        app.launchEnvironment["KWILS_TAB"] = "arena"
        app.launch()

        createReadyArenaCaptureBooking(in: app)
        let startCapture = app.buttons["kwils.arena.booking.start.capture"]
        XCTAssertTrue(startCapture.waitForExistence(timeout: 3))
        startCapture.tap()

        XCTAssertTrue(app.staticTexts["场馆 Camera offline，可重连或使用手机继续。"].waitForExistence(timeout: 3))
        let fallback = app.buttons["kwils.arena.booking.phone.fallback"]
        XCTAssertTrue(fallback.exists)
        fallback.tap()

        let context = app.staticTexts["kwils.capture.arena.context"]
        XCTAssertTrue(context.waitForExistence(timeout: 6))
        XCTAssertEqual(context.label, "Arena · phone")
        completeSimulatedRecording(in: app)
        returnFromCaptureToArena(in: app)

        let booking = app.buttons["kwils.arena.booking.current"]
        XCTAssertTrue(booking.waitForExistence(timeout: 6))
        booking.tap()
        XCTAssertTrue(app.staticTexts["录像已完成"].waitForExistence(timeout: 5))
    }

    func testArenaPhase4ExpiredCaptureAccessDeniesDeviceControl() {
        let app = XCUIApplication()
        app.launchEnvironment["KWILS_PREVIEW"] = "1"
        app.launchEnvironment["KWILS_UI_TEST_PRO_CAPTURE"] = "1"
        app.launchEnvironment["KWILS_ARENA_ACCESS_EXPIRED"] = "1"
        app.launchEnvironment["KWILS_TAB"] = "arena"
        app.launch()

        createReadyArenaCaptureBooking(in: app)
        let startCapture = app.buttons["kwils.arena.booking.start.capture"]
        XCTAssertTrue(startCapture.waitForExistence(timeout: 3))
        startCapture.tap()

        XCTAssertTrue(app.staticTexts["短期 Capture Access 已过期，请重新 Check In。"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["kwils.capture.arena.context"].exists)
        XCTAssertTrue(app.buttons["kwils.arena.booking.phone.fallback"].exists)
    }

    private func createReadyArenaCaptureBooking(in app: XCUIApplication) {
        let venueMarker = app.buttons["kwils.arena.map.venue.21000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(venueMarker.waitForExistence(timeout: 6))
        venueMarker.tap()
        let request = app.buttons["kwils.arena.booking.request"]
        XCTAssertTrue(request.waitForExistence(timeout: 3))
        request.tap()

        let create = app.buttons["kwils.arena.booking.create.preview"]
        XCTAssertTrue(create.waitForExistence(timeout: 3))
        create.tap()
        let checkIn = app.buttons["kwils.arena.booking.checkin"]
        XCTAssertTrue(checkIn.waitForExistence(timeout: 4))
        checkIn.tap()
        XCTAssertTrue(app.buttons["kwils.arena.booking.start.capture"].waitForExistence(timeout: 4))
    }

    private func completeSimulatedRecording(in app: XCUIApplication) {
        let record = app.buttons["kwils.capture.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 6))
        XCTAssertTrue(waitForCaptureStatus("READY", in: app, timeout: 4))
        record.tap()
        XCTAssertTrue(waitForCaptureStatus("REC", in: app, timeout: 4))
        record.tap()
        XCTAssertTrue(waitForCaptureStatus("SAVED", in: app, timeout: 8))
    }

    private func returnFromCaptureToArena(in app: XCUIApplication) {
        let close = app.buttons["kwils.capture.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.otherElements["kwils.surface.arena"].waitForExistence(timeout: 6))
    }

}
