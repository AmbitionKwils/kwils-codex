import CoreGraphics
import Foundation
import XCTest
@testable import Kwils

final class RecordFramingGuideGeometryTests: XCTestCase {
    func testDegenerateCanvasSizesReturnEmptyLayoutWithoutCrashing() {
        let invalidSizes: [CGSize] = [
            .zero,
            CGSize(width: -100, height: 600),
            CGSize(width: 390, height: -20),
            CGSize(width: CGFloat.nan, height: CGFloat(844)),
            CGSize(width: CGFloat(390), height: CGFloat.infinity),
            CGSize(width: -CGFloat.infinity, height: CGFloat.nan),
        ]

        for size in invalidSizes {
            let layout = CaptureFramingGuideGeometry.compute(canvasSize: size)
            XCTAssertFalse(layout.isValid)
            XCTAssertTrue(layout.lines.isEmpty)
            XCTAssertTrue(layout.safeZoneQuad.isEmpty)
            XCTAssertTrue(layout.courtOuterQuad.isEmpty)
            XCTAssertTrue(layout.singlesInnerQuad.isEmpty)
            XCTAssertTrue(layout.cornerBrackets.isEmpty)
        }
    }

    func testExcessiveNegativeAndNonFiniteInsetsAreSafelyClampedInsideCanvas() {
        let canvas = CGSize(width: 120, height: 180)
        let extremeInsets = CaptureFramingInsets(
            top: 999,
            leading: -50,
            bottom: CGFloat.infinity,
            trailing: CGFloat.nan
        )

        let layout = CaptureFramingGuideGeometry.compute(
            canvasSize: canvas,
            insets: extremeInsets,
            courtMode: .doubles,
            perspective: .baselineElevated,
            overlayOrientation: .up
        )

        XCTAssertTrue(layout.isValid)
        XCTAssertGreaterThan(layout.usableRect.width, 0)
        XCTAssertGreaterThan(layout.usableRect.height, 0)
        XCTAssertGreaterThanOrEqual(layout.usableRect.minX, 0)
        XCTAssertGreaterThanOrEqual(layout.usableRect.minY, 0)
        XCTAssertLessThanOrEqual(layout.usableRect.maxX, canvas.width + 0.001)
        XCTAssertLessThanOrEqual(layout.usableRect.maxY, canvas.height + 0.001)
        assertAllPointsContained(in: layout, canvasSize: canvas)
    }

    func testAllOrientationsAndExtremeAspectRatiosStayStrictlyBoundedInUsableRect() {
        let canvases: [CGSize] = [
            CGSize(width: 390, height: 844),
            CGSize(width: 844, height: 390),
            CGSize(width: 100, height: 800),
            CGSize(width: 800, height: 100),
            CGSize(width: 320, height: 320),
            CGSize(width: 48, height: 48),
        ]

        for canvas in canvases {
            for orientation in PerceptionImageOrientation.allCases {
                for perspective in CaptureCameraMountPerspective.allCases {
                    for mode in CaptureCourtLineMode.allCases {
                        let layout = CaptureFramingGuideGeometry.compute(
                            canvasSize: canvas,
                            insets: .recordViewDefault,
                            courtMode: mode,
                            perspective: perspective,
                            overlayOrientation: orientation,
                            includeSafeZone: true
                        )
                        XCTAssertTrue(layout.isValid, "Expected valid layout for \(canvas) \(orientation) \(perspective) \(mode)")
                        XCTAssertEqual(layout.safeZoneQuad.count, 4)
                        XCTAssertEqual(layout.courtOuterQuad.count, 4)
                        XCTAssertEqual(layout.singlesInnerQuad.count, 4)
                        XCTAssertEqual(layout.cornerBrackets.count, 4)
                        assertAllPointsContained(in: layout, canvasSize: canvas)
                    }
                }
            }
        }
    }

    func testBaselinePerspectiveProducesValidTrapezoidAndBWFSinglesSidelineRatio() {
        let canvas = CGSize(width: 600, height: 450)
        let layout = CaptureFramingGuideGeometry.compute(
            canvasSize: canvas,
            insets: .zero,
            courtMode: .doubles,
            perspective: .baselineElevated,
            overlayOrientation: .up,
            includeSafeZone: true
        )

        XCTAssertTrue(layout.isValid)
        let outer = layout.courtOuterQuad
        let singles = layout.singlesInnerQuad
        let safe = layout.safeZoneQuad

        let farDoublesWidth = abs(outer[1].x - outer[0].x)
        let nearDoublesWidth = abs(outer[2].x - outer[3].x)
        let farSinglesWidth = abs(singles[1].x - singles[0].x)
        let nearSinglesWidth = abs(singles[2].x - singles[3].x)

        // 透视梯形：远端底线宽度严格小于近端底线宽度。
        XCTAssertLessThan(farDoublesWidth, nearDoublesWidth)
        XCTAssertLessThan(outer[0].y, outer[3].y)

        // BWF 单打边线宽度 / 双打外边线宽度 = 5.18 / 6.10。
        let expectedWidthRatio = BadmintonCourtStandardDimensions.singlesWidthMeters
            / BadmintonCourtStandardDimensions.doublesWidthMeters
        XCTAssertEqual(Double(farSinglesWidth / farDoublesWidth), expectedWidthRatio, accuracy: 0.002)
        XCTAssertEqual(Double(nearSinglesWidth / nearDoublesWidth), expectedWidthRatio, accuracy: 0.002)

        // 安全区完整包裹双打球场外边界（含上方跳杀余量与下方底线余量）。
        let safeMinX = safe.map(\.x).min() ?? 0
        let safeMaxX = safe.map(\.x).max() ?? 0
        let safeMinY = safe.map(\.y).min() ?? 0
        let safeMaxY = safe.map(\.y).max() ?? 0
        for corner in outer {
            XCTAssertGreaterThan(corner.x, safeMinX)
            XCTAssertLessThan(corner.x, safeMaxX)
            XCTAssertGreaterThan(corner.y, safeMinY)
            XCTAssertLessThan(corner.y, safeMaxY)
        }

        // 球网线位于上下前发球线之间，且球网顶带参考线略高于球网地面线。
        let netLine = layout.lines.first { $0.kind == .netLine }
        let netTape = layout.lines.first { $0.kind == .netTapeReference }
        let shortLines = layout.lines.filter { $0.kind == .shortServiceLine }
        XCTAssertNotNil(netLine)
        XCTAssertNotNil(netTape)
        XCTAssertEqual(shortLines.count, 2)
        if let netLine, let netTape {
            XCTAssertLessThan(netTape.start.y, netLine.start.y)
            let shortYs = shortLines.map(\.start.y).sorted()
            XCTAssertGreaterThan(netLine.start.y, shortYs[0])
            XCTAssertLessThan(netLine.start.y, shortYs[1])
        }
    }

    func testSidelinePerspectivePlacesNetVerticallyAtCenter() {
        let canvas = CGSize(width: 800, height: 450)
        let layout = CaptureFramingGuideGeometry.compute(
            canvasSize: canvas,
            insets: .zero,
            courtMode: .doubles,
            perspective: .sideline,
            overlayOrientation: .up,
            includeSafeZone: true
        )

        XCTAssertTrue(layout.isValid)
        let netLine = layout.lines.first { $0.kind == .netLine }
        XCTAssertNotNil(netLine)
        if let netLine {
            // 侧面视角下，球网地面线居中垂直（x 接近画布中点，y 从远边线到近边线）。
            XCTAssertEqual(netLine.start.x, canvas.width / 2, accuracy: 2)
            XCTAssertEqual(netLine.end.x, canvas.width / 2, accuracy: 2)
            XCTAssertLessThan(netLine.start.y, netLine.end.y)
        }

        // 侧面视角单打边线应位于双打远/近边线内侧（纵向收窄）。
        let outerMinY = layout.courtOuterQuad.map(\.y).min() ?? 0
        let outerMaxY = layout.courtOuterQuad.map(\.y).max() ?? 0
        let singlesMinY = layout.singlesInnerQuad.map(\.y).min() ?? 0
        let singlesMaxY = layout.singlesInnerQuad.map(\.y).max() ?? 0
        XCTAssertGreaterThan(singlesMinY, outerMinY)
        XCTAssertLessThan(singlesMaxY, outerMaxY)
    }

    func testSinglesAndDoublesModesTogglePrimaryLineEmphasisAndSafeZoneFlag() {
        let canvas = CGSize(width: 390, height: 844)
        let doublesLayout = CaptureFramingGuideGeometry.compute(
            canvasSize: canvas,
            courtMode: .doubles,
            perspective: .baselineElevated,
            overlayOrientation: .up,
            includeSafeZone: true
        )
        let singlesLayout = CaptureFramingGuideGeometry.compute(
            canvasSize: canvas,
            courtMode: .singles,
            perspective: .baselineElevated,
            overlayOrientation: .up,
            includeSafeZone: false
        )

        XCTAssertTrue(doublesLayout.lines.filter { $0.kind == .doublesBoundary }.allSatisfy(\.isPrimary))
        XCTAssertTrue(doublesLayout.lines.filter { $0.kind == .doublesLongServiceLine }.allSatisfy(\.isPrimary))
        XCTAssertTrue(doublesLayout.lines.filter { $0.kind == .singlesSideline }.allSatisfy { !$0.isPrimary })
        XCTAssertEqual(doublesLayout.lines.filter { $0.kind == .safeZoneBorder }.count, 4)
        XCTAssertEqual(doublesLayout.cornerBrackets.count, 4)

        XCTAssertTrue(singlesLayout.lines.filter { $0.kind == .singlesSideline }.allSatisfy(\.isPrimary))
        XCTAssertTrue(singlesLayout.lines.filter { $0.kind == .doublesBoundary }.allSatisfy { !$0.isPrimary })
        XCTAssertTrue(singlesLayout.lines.filter { $0.kind == .doublesLongServiceLine }.allSatisfy { !$0.isPrimary })
        XCTAssertTrue(singlesLayout.lines.filter { $0.kind == .safeZoneBorder }.isEmpty)
        XCTAssertTrue(singlesLayout.cornerBrackets.isEmpty)
    }

    func testSchemeBQuarterTurnRotatesCourtHorizonByNinetyDegrees() {
        let portraitCanvas = CGSize(width: 390, height: 844)
        let portraitLayout = CaptureFramingGuideGeometry.compute(
            canvasSize: portraitCanvas,
            insets: .recordViewDefault,
            courtMode: .doubles,
            perspective: .baselineElevated,
            overlayOrientation: .up
        )
        let landscapeRightLayout = CaptureFramingGuideGeometry.compute(
            canvasSize: portraitCanvas,
            insets: .recordViewDefault,
            courtMode: .doubles,
            perspective: .baselineElevated,
            overlayOrientation: .right
        )
        let landscapeLeftLayout = CaptureFramingGuideGeometry.compute(
            canvasSize: portraitCanvas,
            insets: .recordViewDefault,
            courtMode: .doubles,
            perspective: .baselineElevated,
            overlayOrientation: .left
        )

        // 竖屏下球网线水平（dx > dy）；横屏方案 B 下（.right / .left）球网线沿竖屏视图纵轴延伸（dy > dx）。
        let portraitNet = portraitLayout.lines.first { $0.kind == .netLine }
        let rightNet = landscapeRightLayout.lines.first { $0.kind == .netLine }
        let leftNet = landscapeLeftLayout.lines.first { $0.kind == .netLine }
        XCTAssertNotNil(portraitNet)
        XCTAssertNotNil(rightNet)
        XCTAssertNotNil(leftNet)
        if let portraitNet, let rightNet, let leftNet {
            XCTAssertGreaterThan(abs(portraitNet.end.x - portraitNet.start.x), abs(portraitNet.end.y - portraitNet.start.y))
            XCTAssertGreaterThan(abs(rightNet.end.y - rightNet.start.y), abs(rightNet.end.x - rightNet.start.x))
            XCTAssertGreaterThan(abs(leftNet.end.y - leftNet.start.y), abs(leftNet.end.x - leftNet.start.x))
            // 右横屏顶部（远端底线）在视图右侧，左横屏顶部（远端底线）在视图左侧。
            XCTAssertGreaterThan(landscapeRightLayout.courtOuterQuad[0].x, landscapeRightLayout.courtOuterQuad[3].x)
            XCTAssertLessThan(landscapeLeftLayout.courtOuterQuad[0].x, landscapeLeftLayout.courtOuterQuad[3].x)
        }
    }

    private func assertAllPointsContained(
        in layout: CaptureFramingGuideLayout,
        canvasSize: CGSize,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let epsilon: CGFloat = 0.01
        let bounds = layout.usableRect.insetBy(dx: -epsilon, dy: -epsilon)
        let canvasBounds = CGRect(origin: .zero, size: canvasSize).insetBy(dx: -epsilon, dy: -epsilon)

        var points: [CGPoint] = layout.safeZoneQuad
            + layout.courtOuterQuad
            + layout.singlesInnerQuad
            + [layout.netMidpoint, layout.badgeAnchor]
        for segment in layout.lines {
            points.append(segment.start)
            points.append(segment.end)
        }
        for bracket in layout.cornerBrackets {
            points.append(bracket.firstEnd)
            points.append(bracket.corner)
            points.append(bracket.secondEnd)
        }

        for point in points {
            XCTAssertTrue(point.x.isFinite && point.y.isFinite, "Point must be finite: \(point)", file: file, line: line)
            XCTAssertTrue(bounds.contains(point), "Point \(point) escaped usableRect \(layout.usableRect)", file: file, line: line)
            XCTAssertTrue(canvasBounds.contains(point), "Point \(point) escaped canvas \(canvasSize)", file: file, line: line)
        }
    }
}

final class RecordPreCaptureChecklistStateMachineTests: XCTestCase {
    private let evaluator = CapturePreCaptureChecklistEvaluator(storagePolicy: .default)
    private let fourGB: Int64 = 4 * 1024 * 1024 * 1024

    func testAllHealthySignalsProduceReadyStateAndHonestManualGuidance() {
        let state = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 82,
            isBatteryCharging: false,
            availableStorageBytes: fourGB,
            thermalState: .nominal,
            hasManualCourtCalibration: false,
            isGuideVisible: true,
            courtLineMode: .doubles,
            mountPerspective: .baselineElevated
        ))

        XCTAssertEqual(state.readiness, .ready)
        XCTAssertTrue(state.canStartRecording)
        XCTAssertEqual(state.passedCount, 5)
        XCTAssertEqual(state.warningCount, 0)
        XCTAssertEqual(state.blockingCount, 0)
        XCTAssertTrue(state.primaryTip.contains("手动对齐"))
        XCTAssertTrue(state.primaryTip.contains("2–3 米"))
        XCTAssertTrue(state.honestyDisclosure.contains("非 AI 自动球场线识别"))
    }

    func testPortraitOrientationTriggersCautionWithoutBlocking() {
        let state = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: false,
            batteryPercentage: 75,
            availableStorageBytes: fourGB,
            thermalState: .nominal
        ))

        XCTAssertEqual(state.readiness, .caution)
        XCTAssertTrue(state.canStartRecording)
        XCTAssertEqual(state.item(for: .orientation)?.severity, .warning)
        XCTAssertEqual(state.item(for: .orientation)?.valueLabel, "建议横屏")
        XCTAssertTrue(state.primaryTip.contains("横置手机"))
    }

    func testStorageThresholdsMatchCaptureStoragePolicy() {
        let criticalState = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 90,
            availableStorageBytes: 320 * 1024 * 1024,
            thermalState: .nominal
        ))
        XCTAssertEqual(criticalState.readiness, .blocked)
        XCTAssertFalse(criticalState.canStartRecording)
        XCTAssertEqual(criticalState.item(for: .storage)?.severity, .blocking)
        XCTAssertTrue(criticalState.item(for: .storage)?.valueLabel.contains("320MB") == true)

        let warningState = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 90,
            availableStorageBytes: 750 * 1024 * 1024,
            thermalState: .nominal
        ))
        XCTAssertEqual(warningState.readiness, .caution)
        XCTAssertTrue(warningState.canStartRecording)
        XCTAssertEqual(warningState.item(for: .storage)?.severity, .warning)
        XCTAssertTrue(warningState.item(for: .storage)?.valueLabel.contains("750MB") == true)
    }

    func testThermalStatesEvaluatePassWarningAndBlockingCorrectly() {
        let fairState = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 60,
            availableStorageBytes: fourGB,
            thermalState: .fair
        ))
        XCTAssertEqual(fairState.readiness, .ready)
        XCTAssertEqual(fairState.item(for: .thermal)?.severity, .pass)

        let seriousState = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 60,
            availableStorageBytes: fourGB,
            thermalState: .serious
        ))
        XCTAssertEqual(seriousState.readiness, .caution)
        XCTAssertTrue(seriousState.canStartRecording)
        XCTAssertEqual(seriousState.item(for: .thermal)?.severity, .warning)
        XCTAssertTrue(seriousState.primaryTip.contains("30 帧"))

        let criticalState = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 60,
            availableStorageBytes: fourGB,
            thermalState: .critical
        ))
        XCTAssertEqual(criticalState.readiness, .blocked)
        XCTAssertFalse(criticalState.canStartRecording)
        XCTAssertEqual(criticalState.item(for: .thermal)?.severity, .blocking)
    }

    func testBatteryEvaluationHandlesUnknownChargingAndLowThresholds() {
        let unknownBattery = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: nil,
            availableStorageBytes: fourGB,
            thermalState: .nominal
        ))
        XCTAssertEqual(unknownBattery.readiness, .ready)
        XCTAssertEqual(unknownBattery.item(for: .battery)?.severity, .unknown)
        XCTAssertEqual(unknownBattery.item(for: .battery)?.valueLabel, "电量待获取")

        let lowUnplugged = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 12,
            isBatteryCharging: false,
            availableStorageBytes: fourGB,
            thermalState: .nominal
        ))
        XCTAssertEqual(lowUnplugged.readiness, .caution)
        XCTAssertEqual(lowUnplugged.item(for: .battery)?.severity, .warning)
        XCTAssertTrue(lowUnplugged.primaryTip.contains("12%"))

        let cautionUnplugged = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 24,
            isBatteryCharging: false,
            availableStorageBytes: fourGB,
            thermalState: .nominal
        ))
        XCTAssertEqual(cautionUnplugged.readiness, .caution)
        XCTAssertEqual(cautionUnplugged.item(for: .battery)?.severity, .warning)

        let chargingAdequate = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 22,
            isBatteryCharging: true,
            availableStorageBytes: fourGB,
            thermalState: .nominal
        ))
        XCTAssertEqual(chargingAdequate.readiness, .ready)
        XCTAssertEqual(chargingAdequate.item(for: .battery)?.severity, .pass)

        let chargingStillVeryLow = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 10,
            isBatteryCharging: true,
            availableStorageBytes: fourGB,
            thermalState: .nominal
        ))
        XCTAssertEqual(chargingStillVeryLow.readiness, .caution)
        XCTAssertEqual(chargingStillVeryLow.item(for: .battery)?.severity, .warning)
    }

    func testPrimaryTipPrioritizesBlockersThenOrientationThenWarnings() {
        // 存储阻断优先于温度阻断与竖屏。
        let storageAndThermalBlocked = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: false,
            batteryPercentage: 8,
            availableStorageBytes: 100 * 1024 * 1024,
            thermalState: .critical
        ))
        XCTAssertEqual(storageAndThermalBlocked.readiness, .blocked)
        XCTAssertTrue(storageAndThermalBlocked.primaryTip.contains("500MB"))

        // 温度阻断优先于竖屏与低电量。
        let thermalBlocked = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: false,
            batteryPercentage: 8,
            availableStorageBytes: fourGB,
            thermalState: .critical
        ))
        XCTAssertEqual(thermalBlocked.readiness, .blocked)
        XCTAssertTrue(thermalBlocked.primaryTip.contains("过热"))

        // 竖屏优先于低电量预警。
        let portraitAndLowBattery = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: false,
            batteryPercentage: 10,
            availableStorageBytes: fourGB,
            thermalState: .nominal
        ))
        XCTAssertEqual(portraitAndLowBattery.readiness, .caution)
        XCTAssertTrue(portraitAndLowBattery.primaryTip.contains("横置手机"))
    }

    func testFramingItemReflectsManualCalibrationGuideVisibleAndGuideHiddenHonestly() {
        let calibrated = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 80,
            availableStorageBytes: fourGB,
            thermalState: .nominal,
            hasManualCourtCalibration: true,
            isGuideVisible: false
        ))
        XCTAssertEqual(calibrated.item(for: .framing)?.valueLabel, "已手动校准")
        XCTAssertTrue(calibrated.item(for: .framing)?.detail.contains("非 AI 自动识别") == true)

        let hiddenGuide = evaluator.evaluate(CapturePreCaptureChecklistInput(
            isLandscapeCapture: true,
            batteryPercentage: 80,
            availableStorageBytes: fourGB,
            thermalState: .nominal,
            hasManualCourtCalibration: false,
            isGuideVisible: false,
            courtLineMode: .singles,
            mountPerspective: .sideline
        ))
        XCTAssertEqual(hiddenGuide.item(for: .framing)?.valueLabel, "引导框已关闭")
        XCTAssertTrue(hiddenGuide.primaryTip.contains("1.5–2.2 米"))
    }
}

final class RecordFramingGuidePreferencesStoreTests: XCTestCase {
    func testPreferencesStorePersistsReloadsAndRecoversFromCorruptData() throws {
        let suiteName = "com.kwils.tests.framing.prefs.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = CaptureFramingGuidePreferencesStore(defaults: defaults)
        XCTAssertEqual(store.load(), .default)

        let custom = CaptureFramingGuidePreferences(
            isGuideVisible: false,
            courtLineMode: .singles,
            mountPerspective: .sideline,
            showsSafeZone: false,
            isChecklistExpanded: true
        )
        store.save(custom)

        let reloadedStore = CaptureFramingGuidePreferencesStore(defaults: defaults)
        XCTAssertEqual(reloadedStore.load(), custom)

        // 损坏 JSON 安全回退默认值，不崩溃。
        defaults.set(Data("not-valid-json".utf8), forKey: CaptureFramingGuidePreferencesStore.defaultKey)
        XCTAssertEqual(reloadedStore.load(), .default)

        // 部分字段 JSON 兼容旧/新版本默认值。
        let partialJSON = Data(#"{"isGuideVisible":false}"#.utf8)
        defaults.set(partialJSON, forKey: CaptureFramingGuidePreferencesStore.defaultKey)
        let partialLoaded = reloadedStore.load()
        XCTAssertFalse(partialLoaded.isGuideVisible)
        XCTAssertEqual(partialLoaded.courtLineMode, .doubles)
        XCTAssertEqual(partialLoaded.mountPerspective, .baselineElevated)
        XCTAssertTrue(partialLoaded.showsSafeZone)

        reloadedStore.reset()
        XCTAssertEqual(reloadedStore.load(), .default)
    }
}

final class CapturePileCameraCalibrationTests: XCTestCase {
    func testHeightScaleAndPitchAreBoundedToSupportedMarks() {
        XCTAssertEqual(CapturePileCameraScale.heightsMeters.first, 1.8)
        XCTAssertEqual(CapturePileCameraScale.heightsMeters.last, 3.2)
        XCTAssertEqual(CapturePileCameraScale.heightsMeters.count, 15)
        XCTAssertEqual(CapturePileCameraScale.normalizedHeight(2.46), 2.5)
        XCTAssertEqual(CapturePileCameraScale.normalizedHeight(9), 3.2)
        XCTAssertEqual(CapturePileCameraScale.normalizedHeight(0), 1.8)
        XCTAssertEqual(CapturePileCameraScale.normalizedPitch(70), 45)
        XCTAssertEqual(CapturePileCameraScale.normalizedPitch(-70), -45)
    }

    func testNamedVenueCalibrationPersistsAndLoadsCaseInsensitively() throws {
        let suiteName = "com.kwils.tests.pile-calibration.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = CapturePileCameraCalibrationStore(defaults: defaults)
        let calibration = CapturePileCameraCalibration(
            venueName: "  North Hall  ",
            heightMeters: 2.7,
            pitchDegrees: 8
        )
        XCTAssertTrue(store.save(calibration))
        XCTAssertEqual(store.calibration(for: "north hall"), calibration)
        XCTAssertEqual(store.savedVenueNames, ["North Hall"])
        XCTAssertFalse(store.save(CapturePileCameraCalibration(venueName: " \n", heightMeters: 2, pitchDegrees: 0)))

        let reloaded = CapturePileCameraCalibrationStore(defaults: defaults)
        XCTAssertEqual(reloaded.calibration(for: " NORTH HALL ")?.heightMeters, 2.7)
        XCTAssertEqual(reloaded.calibration(for: "NORTH HALL")?.pitchDegrees, 8)
    }
}

@MainActor
final class RecordViewModelFramingGuideIntegrationTests: XCTestCase {
    func testGuidePreferencePersistsAndHidesDuringActiveRecording() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-vm-framing-guide-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "com.kwils.tests.vm.framing.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefsStore = CaptureFramingGuidePreferencesStore(defaults: defaults)
        let store = AppStore(defaults: defaults)
        let media = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            persistence: MediaPersistenceRepository(url: nil)
        )
        let recorder = CameraRecorder(mode: .simulatedUITest)
        let vm = RecordViewModel(
            recorder: recorder,
            sessionManager: RecordingSessionManager(rootURL: root),
            framingGuidePreferencesStore: prefsStore,
            availableStorageBytesProvider: { 4 * 1024 * 1024 * 1024 },
            thermalStateProvider: { .nominal },
            batterySnapshotProvider: { (percentage: 85, isCharging: false) }
        )
        vm.configureIfNeeded(store: store, media: media)
        for _ in 0..<40 where vm.state != .ready {
            try await Task.sleep(nanoseconds: 25_000_000)
        }

        XCTAssertEqual(vm.state, .ready)
        XCTAssertTrue(vm.shouldShowFramingGuideOverlay)
        XCTAssertTrue(vm.shouldShowPreCaptureChecklist)
        // 默认竖屏 -> 机位待调（建议横屏）。
        XCTAssertEqual(vm.preCaptureChecklistState.readiness, .caution)
        XCTAssertEqual(vm.preCaptureChecklistState.item(for: .orientation)?.severity, .warning)

        // 复用 CameraRecorder 旋转采样切至横屏 -> 自动转为就绪态。
        recorder.applyOrientationSample(captureAngle: 0, previewAngle: 90, isFrontCamera: false)
        for _ in 0..<40 where !vm.isLandscapeCapture {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertTrue(vm.isLandscapeCapture)
        XCTAssertEqual(vm.preCaptureChecklistState.readiness, .ready)

        // 曝光与白平衡锁定透传至 CameraRecorder。
        vm.setExposureLocked(true)
        vm.setWhiteBalanceLocked(true)
        for _ in 0..<40 where !vm.exposureLocked || !vm.whiteBalanceLocked {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertTrue(vm.exposureLocked)
        XCTAssertTrue(vm.whiteBalanceLocked)

        // 开录时引导框与开录前检查自动隐藏，不遮挡拍摄；停录保存后恢复。
        vm.primaryAction()
        for _ in 0..<40 where vm.state != .recording {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertFalse(vm.shouldShowFramingGuideOverlay)
        XCTAssertFalse(vm.shouldShowPreCaptureChecklist)

        vm.primaryAction()
        for _ in 0..<120 where vm.state != .saved {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(vm.shouldShowFramingGuideOverlay)
        XCTAssertTrue(vm.shouldShowPreCaptureChecklist)

        // 关闭引导框与切换单打侧面偏好 -> 持久化到 UserDefaults，下次新建 ViewModel 自动记住。
        vm.toggleFramingGuideVisible()
        vm.setFramingCourtLineMode(.singles)
        vm.setFramingMountPerspective(.sideline)
        XCTAssertFalse(vm.shouldShowFramingGuideOverlay)
        vm.shutdown()

        let relaunchedVM = RecordViewModel(
            recorder: CameraRecorder(mode: .simulatedUITest),
            sessionManager: RecordingSessionManager(rootURL: root),
            framingGuidePreferencesStore: CaptureFramingGuidePreferencesStore(defaults: defaults),
            availableStorageBytesProvider: { 4 * 1024 * 1024 * 1024 },
            thermalStateProvider: { .nominal },
            batterySnapshotProvider: { (percentage: 85, isCharging: false) }
        )
        relaunchedVM.configureIfNeeded(store: store, media: media)
        for _ in 0..<40 where relaunchedVM.state != .ready {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(relaunchedVM.state, .ready)
        XCTAssertFalse(relaunchedVM.framingGuidePreferences.isGuideVisible)
        XCTAssertEqual(relaunchedVM.framingGuidePreferences.courtLineMode, .singles)
        XCTAssertEqual(relaunchedVM.framingGuidePreferences.mountPerspective, .sideline)
        XCTAssertFalse(relaunchedVM.shouldShowFramingGuideOverlay)
        XCTAssertTrue(relaunchedVM.shouldShowPreCaptureChecklist)
        relaunchedVM.shutdown()
    }
}
