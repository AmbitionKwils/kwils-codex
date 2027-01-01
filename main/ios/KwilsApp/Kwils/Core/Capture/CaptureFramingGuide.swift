import CoreGraphics
import Foundation

// MARK: - Badminton Court Framing Configuration & Standards

/// 羽毛球场单打/双打边线参考模式。
enum CaptureCourtLineMode: String, Codable, CaseIterable, Hashable, Sendable {
    case doubles
    case singles

    init(discipline: BadmintonDiscipline) {
        switch discipline {
        case .doubles: self = .doubles
        case .singles: self = .singles
        }
    }

    var shortLabel: String {
        switch self {
        case .doubles: "双打"
        case .singles: "单打"
        }
    }

    var displayTitle: String {
        switch self {
        case .doubles: "双打边线"
        case .singles: "单打边线"
        }
    }

    var sidelineWidthDescription: String {
        switch self {
        case .doubles: "6.10 米双打外边线 + 后发球线"
        case .singles: "5.18 米单打内边线 + 底线"
        }
    }
}

/// 羽毛球录像常见架机位视角（主指令 §3.2 推荐底线后方 2–3 米，也支持侧面动作机位）。
enum CaptureCameraMountPerspective: String, Codable, CaseIterable, Hashable, Sendable {
    case baselineElevated
    case sideline

    var shortLabel: String {
        switch self {
        case .baselineElevated: "底线全场"
        case .sideline: "侧面动作"
        }
    }

    var displayTitle: String {
        switch self {
        case .baselineElevated: "底线后方（推荐 2–3 米）"
        case .sideline: "场地侧面（步法与动作）"
        }
    }

    var heightRecommendation: String {
        switch self {
        case .baselineElevated:
            "底线后方居中、离地 2–3 米，使球网位于画面中段偏下、四角边线完整留在安全区内"
        case .sideline:
            "球网延长线侧方、离地 1.5–2.2 米，使球网居中垂直、两端底线与起跳空间完整入画"
        }
    }
}

/// 架机位引导模式；桩式参数记录与现有手动对齐框互不覆盖。
enum CaptureCameraMountMode: String, Codable, CaseIterable, Hashable, Sendable {
    case manualAlignment
    case pile

    var title: String {
        switch self {
        case .manualAlignment: "手动对齐"
        case .pile: "立桩机位"
        }
    }
}

/// 桩式机位刻度。当前高度刻度范围为 1.8–3.2 米，硬件核对前不代表设备实测高度。
enum CapturePileCameraScale {
    static let heightsMeters: [Double] = (18...32).map { Double($0) / 10 }
    static let pitchDegrees: ClosedRange<Int> = -45...45

    static func normalizedHeight(_ value: Double) -> Double {
        let bounded = min(max(value, heightsMeters[0]), heightsMeters[heightsMeters.count - 1])
        return (bounded * 10).rounded() / 10
    }

    static func normalizedPitch(_ value: Int) -> Int {
        min(max(value, pitchDegrees.lowerBound), pitchDegrees.upperBound)
    }
}

struct CapturePileCameraCalibration: Codable, Equatable, Hashable, Sendable {
    let venueName: String
    let heightMeters: Double
    let pitchDegrees: Int

    init(venueName: String, heightMeters: Double, pitchDegrees: Int) {
        self.venueName = venueName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.heightMeters = CapturePileCameraScale.normalizedHeight(heightMeters)
        self.pitchDegrees = CapturePileCameraScale.normalizedPitch(pitchDegrees)
    }
}

/// 按场馆名称在本机保存可复用的桩式机位标定记录。
final class CapturePileCameraCalibrationStore {
    static let defaultKey = "kwils.record.pile-camera.calibrations.v1"

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = CapturePileCameraCalibrationStore.defaultKey) {
        self.defaults = defaults
        self.key = key
    }

    func calibration(for venueName: String) -> CapturePileCameraCalibration? {
        let normalized = Self.normalizedVenueKey(venueName)
        guard !normalized.isEmpty else { return nil }
        return loadAll()[normalized]
    }

    var savedVenueNames: [String] {
        loadAll().values.map(\.venueName).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    @discardableResult
    func save(_ calibration: CapturePileCameraCalibration) -> Bool {
        let name = calibration.venueName
        let normalized = Self.normalizedVenueKey(name)
        guard !normalized.isEmpty else { return false }
        var records = loadAll()
        records[normalized] = calibration
        guard let data = try? JSONEncoder().encode(records) else { return false }
        defaults.set(data, forKey: key)
        return true
    }

    private func loadAll() -> [String: CapturePileCameraCalibration] {
        guard let data = defaults.data(forKey: key),
              let records = try? JSONDecoder().decode([String: CapturePileCameraCalibration].self, from: data) else {
            return [:]
        }
        return records
    }

    private static func normalizedVenueKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive], locale: .current)
    }
}

/// BWF 标准羽毛球场地比例常量（13.40m × 6.10m / 单打宽 5.18m）。
enum BadmintonCourtStandardDimensions {
    static let fullLengthMeters: Double = 13.40
    static let doublesWidthMeters: Double = 6.10
    static let singlesWidthMeters: Double = 5.18
    static let shortServiceFromNetMeters: Double = 1.98
    static let doublesLongServiceInsetMeters: Double = 0.76

    /// 单打边线相对双打外边线的归一化内缩比例：`0.46 / 6.10 ≈ 0.07541`。
    static let singlesSidelineInsetNormalized: Double =
        (doublesWidthMeters - singlesWidthMeters) / 2.0 / doublesWidthMeters

    /// 双打后发球线相对底线的归一化内缩比例：`0.76 / 13.40 ≈ 0.05672`。
    static let doublesLongServiceInsetNormalized: Double =
        doublesLongServiceInsetMeters / fullLengthMeters

    /// 远端前发球线相对远端底线的归一化位置：`(6.70 - 1.98) / 13.40 ≈ 0.35224`。
    static let farShortServiceNormalized: Double =
        (fullLengthMeters / 2.0 - shortServiceFromNetMeters) / fullLengthMeters

    /// 近端前发球线相对远端底线的归一化位置：`1 - farShortServiceNormalized ≈ 0.64776`。
    static let nearShortServiceNormalized: Double = 1.0 - farShortServiceNormalized

    static let netNormalized: Double = 0.5
    static let centerLineNormalized: Double = 0.5
}

// MARK: - Framing Guide Preferences & Persistence

/// 架机位手动对齐引导偏好（本地记忆，可一键关闭）。
struct CaptureFramingGuidePreferences: Codable, Equatable, Hashable, Sendable {
    var isGuideVisible: Bool
    var courtLineMode: CaptureCourtLineMode
    var mountPerspective: CaptureCameraMountPerspective
    var showsSafeZone: Bool
    var isChecklistExpanded: Bool
    var mountMode: CaptureCameraMountMode
    var pileHeightMeters: Double
    var pilePitchDegrees: Int
    var selectedPileVenueName: String

    static let `default` = CaptureFramingGuidePreferences(
        isGuideVisible: true,
        courtLineMode: .doubles,
        mountPerspective: .baselineElevated,
        showsSafeZone: true,
        isChecklistExpanded: false
    )

    init(
        isGuideVisible: Bool = true,
        courtLineMode: CaptureCourtLineMode = .doubles,
        mountPerspective: CaptureCameraMountPerspective = .baselineElevated,
        showsSafeZone: Bool = true,
        isChecklistExpanded: Bool = false,
        mountMode: CaptureCameraMountMode = .manualAlignment,
        pileHeightMeters: Double = 2.4,
        pilePitchDegrees: Int = 0,
        selectedPileVenueName: String = ""
    ) {
        self.isGuideVisible = isGuideVisible
        self.courtLineMode = courtLineMode
        self.mountPerspective = mountPerspective
        self.showsSafeZone = showsSafeZone
        self.isChecklistExpanded = isChecklistExpanded
        self.mountMode = mountMode
        self.pileHeightMeters = CapturePileCameraScale.normalizedHeight(pileHeightMeters)
        self.pilePitchDegrees = CapturePileCameraScale.normalizedPitch(pilePitchDegrees)
        self.selectedPileVenueName = selectedPileVenueName
    }

    private enum CodingKeys: String, CodingKey {
        case isGuideVisible
        case courtLineMode
        case mountPerspective
        case showsSafeZone
        case isChecklistExpanded
        case mountMode
        case pileHeightMeters
        case pilePitchDegrees
        case selectedPileVenueName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.default
        self.isGuideVisible = try container.decodeIfPresent(Bool.self, forKey: .isGuideVisible) ?? defaults.isGuideVisible
        self.courtLineMode = try container.decodeIfPresent(CaptureCourtLineMode.self, forKey: .courtLineMode) ?? defaults.courtLineMode
        self.mountPerspective = try container.decodeIfPresent(CaptureCameraMountPerspective.self, forKey: .mountPerspective) ?? defaults.mountPerspective
        self.showsSafeZone = try container.decodeIfPresent(Bool.self, forKey: .showsSafeZone) ?? defaults.showsSafeZone
        self.isChecklistExpanded = try container.decodeIfPresent(Bool.self, forKey: .isChecklistExpanded) ?? defaults.isChecklistExpanded
        self.mountMode = try container.decodeIfPresent(CaptureCameraMountMode.self, forKey: .mountMode) ?? defaults.mountMode
        self.pileHeightMeters = CapturePileCameraScale.normalizedHeight(try container.decodeIfPresent(Double.self, forKey: .pileHeightMeters) ?? defaults.pileHeightMeters)
        self.pilePitchDegrees = CapturePileCameraScale.normalizedPitch(try container.decodeIfPresent(Int.self, forKey: .pilePitchDegrees) ?? defaults.pilePitchDegrees)
        self.selectedPileVenueName = try container.decodeIfPresent(String.self, forKey: .selectedPileVenueName) ?? defaults.selectedPileVenueName
    }
}

/// 基于 `UserDefaults` 的架机位引导偏好持久化存储，损坏数据安全回退默认偏好。
final class CaptureFramingGuidePreferencesStore {
    static let defaultKey = "kwils.record.framing-guide.preferences.v1"

    private let defaults: UserDefaults
    private let key: String

    init(
        defaults: UserDefaults = .standard,
        key: String = CaptureFramingGuidePreferencesStore.defaultKey
    ) {
        self.defaults = defaults
        self.key = key
    }

    func load() -> CaptureFramingGuidePreferences {
        guard let data = defaults.data(forKey: key) else {
            return .default
        }
        guard let decoded = try? JSONDecoder().decode(CaptureFramingGuidePreferences.self, from: data) else {
            return .default
        }
        return decoded
    }

    func save(_ preferences: CaptureFramingGuidePreferences) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: key)
    }

    func reset() {
        defaults.removeObject(forKey: key)
    }
}

// MARK: - Pure Framing Guide Geometry Engine

/// 取景安全边距（避开顶部状态栏与底部录制控制条）。
struct CaptureFramingInsets: Equatable, Sendable {
    let top: CGFloat
    let leading: CGFloat
    let bottom: CGFloat
    let trailing: CGFloat

    static let zero = CaptureFramingInsets(top: 0, leading: 0, bottom: 0, trailing: 0)

    static let recordViewDefault = CaptureFramingInsets(
        top: 132,
        leading: 20,
        bottom: 248,
        trailing: 20
    )

    func sanitized() -> CaptureFramingInsets {
        CaptureFramingInsets(
            top: Self.nonNegativeFinite(top),
            leading: Self.nonNegativeFinite(leading),
            bottom: Self.nonNegativeFinite(bottom),
            trailing: Self.nonNegativeFinite(trailing)
        )
    }

    private static func nonNegativeFinite(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return 0 }
        return max(0, value)
    }
}

enum CaptureFramingLineKind: String, Equatable, Hashable, Sendable {
    case safeZoneBorder
    case doublesBoundary
    case singlesSideline
    case shortServiceLine
    case doublesLongServiceLine
    case centerServiceLine
    case netLine
    case netTapeReference
}

struct CaptureFramingLine: Equatable, Sendable {
    let kind: CaptureFramingLineKind
    let start: CGPoint
    let end: CGPoint
    let isPrimary: Bool
}

struct CaptureFramingCornerBracket: Equatable, Sendable {
    let firstEnd: CGPoint
    let corner: CGPoint
    let secondEnd: CGPoint
}

/// 纯几何输出结果（所有点均已映射到当前 SwiftUI 取景画布坐标系且严格受限于可用画布内）。
struct CaptureFramingGuideLayout: Equatable, Sendable {
    let isValid: Bool
    let usableRect: CGRect
    let safeZoneQuad: [CGPoint]
    let courtOuterQuad: [CGPoint]
    let singlesInnerQuad: [CGPoint]
    let lines: [CaptureFramingLine]
    let cornerBrackets: [CaptureFramingCornerBracket]
    let netMidpoint: CGPoint
    let badgeAnchor: CGPoint

    static let empty = CaptureFramingGuideLayout(
        isValid: false,
        usableRect: .zero,
        safeZoneQuad: [],
        courtOuterQuad: [],
        singlesInnerQuad: [],
        lines: [],
        cornerBrackets: [],
        netMidpoint: .zero,
        badgeAnchor: .zero
    )
}

/// 羽毛球场手动对齐引导框纯几何计算器。
///
/// 在“直立拍摄画面空间”中按 BWF 标准场地比例与透视单应性投影球场线与安全区，
/// 再按方案 B 的 `PerceptionImageOrientation` 映射回竖屏锁定的 SwiftUI 取景画布，
/// 保证手机竖持、左横屏、右横屏时参考框方向都与真实球场地平线一致。
enum CaptureFramingGuideGeometry {
    static func compute(
        canvasSize: CGSize,
        insets: CaptureFramingInsets = .recordViewDefault,
        courtMode: CaptureCourtLineMode = .doubles,
        perspective: CaptureCameraMountPerspective = .baselineElevated,
        overlayOrientation: PerceptionImageOrientation = .up,
        includeSafeZone: Bool = true
    ) -> CaptureFramingGuideLayout {
        guard
            canvasSize.width.isFinite,
            canvasSize.height.isFinite,
            canvasSize.width > 0,
            canvasSize.height > 0
        else {
            return .empty
        }

        let usableRect = clampedUsableRect(canvasSize: canvasSize, insets: insets.sanitized())
        guard usableRect.width > 0, usableRect.height > 0 else {
            return .empty
        }

        let isRotatedQuarterTurn = overlayOrientation == .left || overlayOrientation == .right
        let uprightSize = isRotatedQuarterTurn
            ? CGSize(width: usableRect.height, height: usableRect.width)
            : CGSize(width: usableRect.width, height: usableRect.height)

        let targetAspect: CGFloat = {
            switch perspective {
            case .baselineElevated:
                return 4.0 / 3.0
            case .sideline:
                return 16.0 / 9.0
            }
        }()

        let fittedSafeRect = aspectFittedRect(aspectRatio: targetAspect, inside: uprightSize)
        guard fittedSafeRect.width > 0, fittedSafeRect.height > 0 else {
            return .empty
        }

        let mapUprightToView: (CGPoint) -> CGPoint = { uprightPoint in
            let nu = clampUnit(uprightPoint.x / uprightSize.width)
            let nv = clampUnit(uprightPoint.y / uprightSize.height)
            let mappedNormalized = orientNormalized(CGPoint(x: nu, y: nv), orientation: overlayOrientation)
            return CGPoint(
                x: usableRect.minX + mappedNormalized.x * usableRect.width,
                y: usableRect.minY + mappedNormalized.y * usableRect.height
            )
        }

        let safeTL = CGPoint(x: fittedSafeRect.minX, y: fittedSafeRect.minY)
        let safeTR = CGPoint(x: fittedSafeRect.maxX, y: fittedSafeRect.minY)
        let safeBR = CGPoint(x: fittedSafeRect.maxX, y: fittedSafeRect.maxY)
        let safeBL = CGPoint(x: fittedSafeRect.minX, y: fittedSafeRect.maxY)
        let safeQuadUpright = [safeTL, safeTR, safeBR, safeBL]
        let safeQuadView = safeQuadUpright.map(mapUprightToView)

        let armLength = min(fittedSafeRect.width, fittedSafeRect.height) * 0.085
        let bracketsUpright: [(CGPoint, CGPoint, CGPoint)] = [
            (CGPoint(x: safeTL.x + armLength, y: safeTL.y), safeTL, CGPoint(x: safeTL.x, y: safeTL.y + armLength)),
            (CGPoint(x: safeTR.x - armLength, y: safeTR.y), safeTR, CGPoint(x: safeTR.x, y: safeTR.y + armLength)),
            (CGPoint(x: safeBR.x - armLength, y: safeBR.y), safeBR, CGPoint(x: safeBR.x, y: safeBR.y - armLength)),
            (CGPoint(x: safeBL.x + armLength, y: safeBL.y), safeBL, CGPoint(x: safeBL.x, y: safeBL.y - armLength)),
        ]
        let cornerBrackets = includeSafeZone
            ? bracketsUpright.map {
                CaptureFramingCornerBracket(
                    firstEnd: mapUprightToView($0.0),
                    corner: mapUprightToView($0.1),
                    secondEnd: mapUprightToView($0.2)
                )
            }
            : []

        let trapezoidCorners: (tl: NormalizedPoint, tr: NormalizedPoint, br: NormalizedPoint, bl: NormalizedPoint)
        switch perspective {
        case .baselineElevated:
            trapezoidCorners = (
                tl: NormalizedPoint(x: 0.24, y: 0.16),
                tr: NormalizedPoint(x: 0.76, y: 0.16),
                br: NormalizedPoint(x: 0.94, y: 0.90),
                bl: NormalizedPoint(x: 0.06, y: 0.90)
            )
        case .sideline:
            trapezoidCorners = (
                tl: NormalizedPoint(x: 0.12, y: 0.26),
                tr: NormalizedPoint(x: 0.88, y: 0.26),
                br: NormalizedPoint(x: 0.95, y: 0.88),
                bl: NormalizedPoint(x: 0.05, y: 0.88)
            )
        }

        let canonicalCalibration = CourtCalibration(
            cameraID: "manual-framing-guide",
            courtProfileID: "bwf-standard",
            topLeft: trapezoidCorners.tl,
            topRight: trapezoidCorners.tr,
            bottomLeft: trapezoidCorners.bl,
            bottomRight: trapezoidCorners.br,
            imageWidth: 1000,
            imageHeight: 1000
        )
        guard let transformer = try? CourtCoordinateTransformer(calibration: canonicalCalibration) else {
            return .empty
        }

        let projectCourtToView: (Double, Double) -> CGPoint? = { courtWidthU, courtLengthV in
            let homographyInput: NormalizedPoint
            switch perspective {
            case .baselineElevated:
                homographyInput = NormalizedPoint(x: courtWidthU, y: courtLengthV)
            case .sideline:
                // 侧面视角下，横向为球场长度（0..1），纵向为球场宽度（0..1）。
                homographyInput = NormalizedPoint(x: courtLengthV, y: courtWidthU)
            }
            guard let inSafeNormalized = transformer.courtToImage(homographyInput) else {
                return nil
            }
            let uprightPoint = CGPoint(
                x: fittedSafeRect.minX + clampUnit(CGFloat(inSafeNormalized.x)) * fittedSafeRect.width,
                y: fittedSafeRect.minY + clampUnit(CGFloat(inSafeNormalized.y)) * fittedSafeRect.height
            )
            return mapUprightToView(uprightPoint)
        }

        let singlesLeft = BadmintonCourtStandardDimensions.singlesSidelineInsetNormalized
        let singlesRight = 1.0 - singlesLeft
        let farShort = BadmintonCourtStandardDimensions.farShortServiceNormalized
        let nearShort = BadmintonCourtStandardDimensions.nearShortServiceNormalized
        let farDoublesLong = BadmintonCourtStandardDimensions.doublesLongServiceInsetNormalized
        let nearDoublesLong = 1.0 - farDoublesLong
        let centerX = BadmintonCourtStandardDimensions.centerLineNormalized
        let netY = BadmintonCourtStandardDimensions.netNormalized

        guard
            let doublesTL = projectCourtToView(0, 0),
            let doublesTR = projectCourtToView(1, 0),
            let doublesBR = projectCourtToView(1, 1),
            let doublesBL = projectCourtToView(0, 1),
            let singlesTL = projectCourtToView(singlesLeft, 0),
            let singlesTR = projectCourtToView(singlesRight, 0),
            let singlesBR = projectCourtToView(singlesRight, 1),
            let singlesBL = projectCourtToView(singlesLeft, 1),
            let netLeft = projectCourtToView(0, netY),
            let netRight = projectCourtToView(1, netY),
            let netCenter = projectCourtToView(centerX, netY)
        else {
            return .empty
        }

        var lines: [CaptureFramingLine] = []

        if includeSafeZone {
            lines.append(CaptureFramingLine(kind: .safeZoneBorder, start: safeQuadView[0], end: safeQuadView[1], isPrimary: false))
            lines.append(CaptureFramingLine(kind: .safeZoneBorder, start: safeQuadView[1], end: safeQuadView[2], isPrimary: false))
            lines.append(CaptureFramingLine(kind: .safeZoneBorder, start: safeQuadView[2], end: safeQuadView[3], isPrimary: false))
            lines.append(CaptureFramingLine(kind: .safeZoneBorder, start: safeQuadView[3], end: safeQuadView[0], isPrimary: false))
        }

        let isDoublesPrimary = courtMode == .doubles
        // 双打外边线与两端底线（单打模式下底线仍为有效界线，外侧双打边线弱化显示）。
        lines.append(CaptureFramingLine(kind: .doublesBoundary, start: doublesTL, end: doublesTR, isPrimary: isDoublesPrimary))
        lines.append(CaptureFramingLine(kind: .doublesBoundary, start: doublesTR, end: doublesBR, isPrimary: isDoublesPrimary))
        lines.append(CaptureFramingLine(kind: .doublesBoundary, start: doublesBR, end: doublesBL, isPrimary: isDoublesPrimary))
        lines.append(CaptureFramingLine(kind: .doublesBoundary, start: doublesBL, end: doublesTL, isPrimary: isDoublesPrimary))

        // 单打内边线（5.18m）及单打模式下的有效底线高亮。
        let isSinglesPrimary = courtMode == .singles
        lines.append(CaptureFramingLine(kind: .singlesSideline, start: singlesTL, end: singlesBL, isPrimary: isSinglesPrimary))
        lines.append(CaptureFramingLine(kind: .singlesSideline, start: singlesTR, end: singlesBR, isPrimary: isSinglesPrimary))
        if isSinglesPrimary {
            lines.append(CaptureFramingLine(kind: .singlesSideline, start: singlesTL, end: singlesTR, isPrimary: true))
            lines.append(CaptureFramingLine(kind: .singlesSideline, start: singlesBL, end: singlesBR, isPrimary: true))
        }

        // 前发球线（距球网 1.98m）。
        let serviceLeftU = isSinglesPrimary ? singlesLeft : 0
        let serviceRightU = isSinglesPrimary ? singlesRight : 1
        if let farShortStart = projectCourtToView(serviceLeftU, farShort),
           let farShortEnd = projectCourtToView(serviceRightU, farShort) {
            lines.append(CaptureFramingLine(kind: .shortServiceLine, start: farShortStart, end: farShortEnd, isPrimary: false))
        }
        if let nearShortStart = projectCourtToView(serviceLeftU, nearShort),
           let nearShortEnd = projectCourtToView(serviceRightU, nearShort) {
            lines.append(CaptureFramingLine(kind: .shortServiceLine, start: nearShortStart, end: nearShortEnd, isPrimary: false))
        }

        // 双打后发球线（距底线 0.76m）。
        if let farLongStart = projectCourtToView(0, farDoublesLong),
           let farLongEnd = projectCourtToView(1, farDoublesLong) {
            lines.append(CaptureFramingLine(kind: .doublesLongServiceLine, start: farLongStart, end: farLongEnd, isPrimary: isDoublesPrimary))
        }
        if let nearLongStart = projectCourtToView(0, nearDoublesLong),
           let nearLongEnd = projectCourtToView(1, nearDoublesLong) {
            lines.append(CaptureFramingLine(kind: .doublesLongServiceLine, start: nearLongStart, end: nearLongEnd, isPrimary: isDoublesPrimary))
        }

        // 左右发球区中线（仅位于前发球线与底线之间，不跨越前场非发球区）。
        if let farCenterTop = projectCourtToView(centerX, 0),
           let farCenterBottom = projectCourtToView(centerX, farShort) {
            lines.append(CaptureFramingLine(kind: .centerServiceLine, start: farCenterTop, end: farCenterBottom, isPrimary: false))
        }
        if let nearCenterTop = projectCourtToView(centerX, nearShort),
           let nearCenterBottom = projectCourtToView(centerX, 1) {
            lines.append(CaptureFramingLine(kind: .centerServiceLine, start: nearCenterTop, end: nearCenterBottom, isPrimary: false))
        }

        // 球网地面投影线。
        lines.append(CaptureFramingLine(kind: .netLine, start: netLeft, end: netRight, isPrimary: true))

        // 球网顶带参考线：帮助判断机位是否过低导致网带遮挡后场。
        switch perspective {
        case .baselineElevated:
            if let netLeftNorm = transformer.courtToImage(NormalizedPoint(x: 0, y: netY)),
               let netRightNorm = transformer.courtToImage(NormalizedPoint(x: 1, y: netY)) {
                let tapeElevation = 0.065
                let tapeLeftUpright = CGPoint(
                    x: fittedSafeRect.minX + clampUnit(CGFloat(netLeftNorm.x)) * fittedSafeRect.width,
                    y: fittedSafeRect.minY + clampUnit(CGFloat(netLeftNorm.y - tapeElevation)) * fittedSafeRect.height
                )
                let tapeRightUpright = CGPoint(
                    x: fittedSafeRect.minX + clampUnit(CGFloat(netRightNorm.x)) * fittedSafeRect.width,
                    y: fittedSafeRect.minY + clampUnit(CGFloat(netRightNorm.y - tapeElevation)) * fittedSafeRect.height
                )
                lines.append(CaptureFramingLine(
                    kind: .netTapeReference,
                    start: mapUprightToView(tapeLeftUpright),
                    end: mapUprightToView(tapeRightUpright),
                    isPrimary: false
                ))
            }
        case .sideline:
            if let netFarNorm = transformer.courtToImage(NormalizedPoint(x: netY, y: 0)),
               let netNearNorm = transformer.courtToImage(NormalizedPoint(x: netY, y: 1)) {
                let tapeElevation = 0.10
                let farPostTop = CGPoint(
                    x: fittedSafeRect.minX + clampUnit(CGFloat(netFarNorm.x)) * fittedSafeRect.width,
                    y: fittedSafeRect.minY + clampUnit(CGFloat(netFarNorm.y - tapeElevation)) * fittedSafeRect.height
                )
                let nearPostTop = CGPoint(
                    x: fittedSafeRect.minX + clampUnit(CGFloat(netNearNorm.x)) * fittedSafeRect.width,
                    y: fittedSafeRect.minY + clampUnit(CGFloat(netNearNorm.y - tapeElevation)) * fittedSafeRect.height
                )
                lines.append(CaptureFramingLine(
                    kind: .netTapeReference,
                    start: mapUprightToView(farPostTop),
                    end: mapUprightToView(nearPostTop),
                    isPrimary: false
                ))
            }
        }

        let badgeUpright = CGPoint(
            x: fittedSafeRect.midX,
            y: fittedSafeRect.minY + fittedSafeRect.height * 0.06
        )

        return CaptureFramingGuideLayout(
            isValid: true,
            usableRect: usableRect,
            safeZoneQuad: safeQuadView,
            courtOuterQuad: [doublesTL, doublesTR, doublesBR, doublesBL],
            singlesInnerQuad: [singlesTL, singlesTR, singlesBR, singlesBL],
            lines: lines,
            cornerBrackets: cornerBrackets,
            netMidpoint: netCenter,
            badgeAnchor: mapUprightToView(badgeUpright)
        )
    }

    private static func clampedUsableRect(
        canvasSize: CGSize,
        insets: CaptureFramingInsets
    ) -> CGRect {
        let maxHorizontalTotal = canvasSize.width * 0.70
        let rawHorizontalTotal = insets.leading + insets.trailing
        let horizontalScale: CGFloat = rawHorizontalTotal > maxHorizontalTotal && rawHorizontalTotal > 0
            ? maxHorizontalTotal / rawHorizontalTotal
            : 1

        let maxVerticalTotal = canvasSize.height * 0.70
        let rawVerticalTotal = insets.top + insets.bottom
        let verticalScale: CGFloat = rawVerticalTotal > maxVerticalTotal && rawVerticalTotal > 0
            ? maxVerticalTotal / rawVerticalTotal
            : 1

        let leading = insets.leading * horizontalScale
        let trailing = insets.trailing * horizontalScale
        let top = insets.top * verticalScale
        let bottom = insets.bottom * verticalScale

        let width = max(0, canvasSize.width - leading - trailing)
        let height = max(0, canvasSize.height - top - bottom)
        return CGRect(x: leading, y: top, width: width, height: height)
    }

    private static func aspectFittedRect(aspectRatio: CGFloat, inside size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0, aspectRatio.isFinite, aspectRatio > 0 else {
            return .zero
        }
        let currentAspect = size.width / size.height
        let fittedWidth: CGFloat
        let fittedHeight: CGFloat
        if currentAspect > aspectRatio {
            fittedHeight = size.height
            fittedWidth = fittedHeight * aspectRatio
        } else {
            fittedWidth = size.width
            fittedHeight = fittedWidth / aspectRatio
        }
        return CGRect(
            x: (size.width - fittedWidth) / 2,
            y: (size.height - fittedHeight) / 2,
            width: fittedWidth,
            height: fittedHeight
        )
    }

    private static func orientNormalized(
        _ point: CGPoint,
        orientation: PerceptionImageOrientation
    ) -> CGPoint {
        switch orientation {
        case .up:
            return point
        case .right:
            return CGPoint(x: 1 - point.y, y: point.x)
        case .down:
            return CGPoint(x: 1 - point.x, y: 1 - point.y)
        case .left:
            return CGPoint(x: point.y, y: 1 - point.x)
        }
    }

    private static func clampUnit(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return 0.5 }
        return min(max(value, 0), 1)
    }
}

// MARK: - Pre-Capture Camera Placement & Readiness Checklist State Machine

enum CaptureChecklistItemKind: String, CaseIterable, Equatable, Hashable, Sendable {
    case orientation
    case storage
    case thermal
    case battery
    case framing
}

enum CaptureChecklistSeverity: String, Equatable, Hashable, Sendable {
    case pass
    case warning
    case blocking
    case unknown

    var statusBadgeLabel: String {
        switch self {
        case .pass: "就绪"
        case .warning: "建议调整"
        case .blocking: "不可开录"
        case .unknown: "待获取"
        }
    }
}

struct CaptureChecklistItem: Identifiable, Equatable, Sendable {
    let kind: CaptureChecklistItemKind
    let title: String
    let valueLabel: String
    let detail: String
    let severity: CaptureChecklistSeverity
    let iconName: String

    var id: CaptureChecklistItemKind { kind }

    var accessibilitySummary: String {
        "\(title)，\(severity.statusBadgeLabel)，\(valueLabel)，\(detail)"
    }
}

enum CapturePreCaptureReadiness: String, Equatable, Hashable, Sendable {
    case ready
    case caution
    case blocked

    var compactTitle: String {
        switch self {
        case .ready: "机位就绪"
        case .caution: "机位待调"
        case .blocked: "开录受阻"
        }
    }
}

/// 复用既有录像信号（方向、电量、存储、温度、手动校准/引导偏好）的只读快照，不重造硬件监听。
struct CapturePreCaptureChecklistInput: Equatable, Sendable {
    let isLandscapeCapture: Bool
    let batteryPercentage: Int?
    let isBatteryCharging: Bool
    let availableStorageBytes: Int64?
    let thermalState: CaptureThermalState
    let hasManualCourtCalibration: Bool
    let isGuideVisible: Bool
    let courtLineMode: CaptureCourtLineMode
    let mountPerspective: CaptureCameraMountPerspective

    init(
        isLandscapeCapture: Bool,
        batteryPercentage: Int?,
        isBatteryCharging: Bool = false,
        availableStorageBytes: Int64?,
        thermalState: CaptureThermalState,
        hasManualCourtCalibration: Bool = false,
        isGuideVisible: Bool = true,
        courtLineMode: CaptureCourtLineMode = .doubles,
        mountPerspective: CaptureCameraMountPerspective = .baselineElevated
    ) {
        self.isLandscapeCapture = isLandscapeCapture
        self.batteryPercentage = batteryPercentage
        self.isBatteryCharging = isBatteryCharging
        self.availableStorageBytes = availableStorageBytes
        self.thermalState = thermalState
        self.hasManualCourtCalibration = hasManualCourtCalibration
        self.isGuideVisible = isGuideVisible
        self.courtLineMode = courtLineMode
        self.mountPerspective = mountPerspective
    }
}

struct CapturePreCaptureChecklistState: Equatable, Sendable {
    let readiness: CapturePreCaptureReadiness
    let items: [CaptureChecklistItem]
    let passedCount: Int
    let warningCount: Int
    let blockingCount: Int
    let compactHeadline: String
    let primaryTip: String
    let honestyDisclosure: String

    var canStartRecording: Bool {
        blockingCount == 0
    }

    var accessibilitySummary: String {
        "\(compactHeadline)，\(primaryTip)"
    }

    func item(for kind: CaptureChecklistItemKind) -> CaptureChecklistItem? {
        items.first { $0.kind == kind }
    }
}

/// 开录前机位与设备健康检查纯状态机。
///
/// 复用 `CaptureStoragePolicy` 与 `CaptureThermalState` 阈值，确保检查清单与实际
/// `CapturePreflightService` 阻断/预警完全一致，且不声称任何未验证的 AI 球场识别。
struct CapturePreCaptureChecklistEvaluator: Equatable, Sendable {
    static let batteryCautionThreshold = 30
    static let batteryLowThreshold = 15
    static let honestyDisclosureText = "当前为手动对齐参考框，非 AI 自动球场线识别；引导线不会写入录像文件。"

    let storagePolicy: CaptureStoragePolicy

    init(storagePolicy: CaptureStoragePolicy = .default) {
        self.storagePolicy = storagePolicy
    }

    func evaluate(_ input: CapturePreCaptureChecklistInput) -> CapturePreCaptureChecklistState {
        let orientationItem = evaluateOrientation(isLandscape: input.isLandscapeCapture)
        let storageItem = evaluateStorage(availableBytes: input.availableStorageBytes)
        let thermalItem = evaluateThermal(state: input.thermalState)
        let batteryItem = evaluateBattery(
            percentage: input.batteryPercentage,
            isCharging: input.isBatteryCharging
        )
        let framingItem = evaluateFraming(
            hasManualCalibration: input.hasManualCourtCalibration,
            isGuideVisible: input.isGuideVisible,
            courtLineMode: input.courtLineMode,
            perspective: input.mountPerspective
        )

        let items = [orientationItem, storageItem, thermalItem, batteryItem, framingItem]
        let passedCount = items.filter { $0.severity == .pass }.count
        let warningCount = items.filter { $0.severity == .warning }.count
        let blockingCount = items.filter { $0.severity == .blocking }.count

        let readiness: CapturePreCaptureReadiness
        if blockingCount > 0 {
            readiness = .blocked
        } else if warningCount > 0 {
            readiness = .caution
        } else {
            readiness = .ready
        }

        let compactHeadline = buildCompactHeadline(
            readiness: readiness,
            items: items,
            passedCount: passedCount
        )
        let primaryTip = buildPrimaryTip(input: input, items: items)

        return CapturePreCaptureChecklistState(
            readiness: readiness,
            items: items,
            passedCount: passedCount,
            warningCount: warningCount,
            blockingCount: blockingCount,
            compactHeadline: compactHeadline,
            primaryTip: primaryTip,
            honestyDisclosure: Self.honestyDisclosureText
        )
    }

    private func evaluateOrientation(isLandscape: Bool) -> CaptureChecklistItem {
        if isLandscape {
            return CaptureChecklistItem(
                kind: .orientation,
                title: "横屏构图",
                valueLabel: "横屏就绪",
                detail: "横屏视角更易完整覆盖双打边线与前后底线",
                severity: .pass,
                iconName: "rectangle.ratio.16.to.9"
            )
        }
        return CaptureChecklistItem(
            kind: .orientation,
            title: "横屏构图",
            valueLabel: "建议横屏",
            detail: "羽毛球场横向较宽，横置手机可减少只拍到半场或人出画",
            severity: .warning,
            iconName: "iphone.landscape"
        )
    }

    private func evaluateStorage(availableBytes: Int64?) -> CaptureChecklistItem {
        let formatted = CaptureStoragePolicy.formatStorage(availableBytes)
        let level = storagePolicy.level(for: availableBytes, isRecording: false)
        switch level {
        case .unknown:
            return CaptureChecklistItem(
                kind: .storage, title: "本地存储", valueLabel: "未知",
                detail: "无法读取可用空间，请在系统设置中确认", severity: .warning,
                iconName: "internaldrive"
            )
        case .healthy:
            return CaptureChecklistItem(
                kind: .storage,
                title: "本地存储",
                valueLabel: "剩余 \(formatted)",
                detail: "已通过空间检查，请根据预计可录时长安排整场录像",
                severity: .pass,
                iconName: "internaldrive"
            )
        case .warning:
            return CaptureChecklistItem(
                kind: .storage,
                title: "本地存储",
                valueLabel: "偏低 \(formatted)",
                detail: "低于 \(CaptureStoragePolicy.formatStorage(storagePolicy.inRecordingCriticalBytes)) 时将自动安全停录保存",
                severity: .warning,
                iconName: "internaldrive.fill"
            )
        case .critical:
            return CaptureChecklistItem(
                kind: .storage,
                title: "本地存储",
                valueLabel: "不足 \(formatted)",
                detail: "至少需保留 \(CaptureStoragePolicy.formatStorage(storagePolicy.preflightBlockBytes)) 可用空间才可开录",
                severity: .blocking,
                iconName: "exclamationmark.triangle.fill"
            )
        }
    }

    private func evaluateThermal(state: CaptureThermalState) -> CaptureChecklistItem {
        switch state {
        case .nominal:
            return CaptureChecklistItem(
                kind: .thermal,
                title: "设备温度",
                valueLabel: "温度正常",
                detail: "散热良好，可稳定以 1080p60 录制",
                severity: .pass,
                iconName: "thermometer.medium"
            )
        case .fair:
            return CaptureChecklistItem(
                kind: .thermal,
                title: "设备温度",
                valueLabel: "温度尚可",
                detail: "可正常录制，建议避免机身直射高温灯光",
                severity: .pass,
                iconName: "thermometer.medium"
            )
        case .serious:
            return CaptureChecklistItem(
                kind: .thermal,
                title: "设备温度",
                valueLabel: "温度偏高",
                detail: "开录后将自动降帧至 30 帧以防过热中断",
                severity: .warning,
                iconName: "thermometer.high"
            )
        case .critical:
            return CaptureChecklistItem(
                kind: .thermal,
                title: "设备温度",
                valueLabel: "温度过高",
                detail: "设备过热暂不可开录，请先降温后再试",
                severity: .blocking,
                iconName: "thermometer.high"
            )
        }
    }

    private func evaluateBattery(
        percentage: Int?,
        isCharging: Bool
    ) -> CaptureChecklistItem {
        guard let rawPercent = percentage else {
            return CaptureChecklistItem(
                kind: .battery,
                title: "设备电量",
                valueLabel: "电量待获取",
                detail: "暂未读取到电池百分比，长时间整场建议配充电宝",
                severity: .unknown,
                iconName: "battery.50"
            )
        }

        let percent = min(max(rawPercent, 0), 100)
        if isCharging {
            if percent < Self.batteryLowThreshold {
                return CaptureChecklistItem(
                    kind: .battery,
                    title: "设备电量",
                    valueLabel: "充电中 \(percent)%",
                    detail: "电量仍低于 \(Self.batteryLowThreshold)%，建议稍作充电后再录整场",
                    severity: .warning,
                    iconName: "battery.25"
                )
            }
            return CaptureChecklistItem(
                kind: .battery,
                title: "设备电量",
                valueLabel: "充电中 \(percent)%",
                detail: "外接供电中，适合长时间整场连续录制",
                severity: .pass,
                iconName: "battery.100.bolt"
            )
        }

        if percent < Self.batteryLowThreshold {
            return CaptureChecklistItem(
                kind: .battery,
                title: "设备电量",
                valueLabel: "过低 \(percent)%",
                detail: "电量不足 \(Self.batteryLowThreshold)%，高帧率录制易中断，强烈建议先接入充电宝",
                severity: .warning,
                iconName: "battery.0"
            )
        }

        if percent < Self.batteryCautionThreshold {
            return CaptureChecklistItem(
                kind: .battery,
                title: "设备电量",
                valueLabel: "偏低 \(percent)%",
                detail: "建议接入外接供电，避免 60 分钟整场录制电量耗尽",
                severity: .warning,
                iconName: "battery.25"
            )
        }

        return CaptureChecklistItem(
            kind: .battery,
            title: "设备电量",
            valueLabel: "电量 \(percent)%",
            detail: "电量充足，可开始录制",
            severity: .pass,
            iconName: "battery.100"
        )
    }

    private func evaluateFraming(
        hasManualCalibration: Bool,
        isGuideVisible: Bool,
        courtLineMode: CaptureCourtLineMode,
        perspective: CaptureCameraMountPerspective
    ) -> CaptureChecklistItem {
        if hasManualCalibration {
            return CaptureChecklistItem(
                kind: .framing,
                title: "机位对齐",
                valueLabel: "已手动校准",
                detail: "已保存当前镜头手动四角标定（非 AI 自动识别）；开录前仍请目视确认未移动三脚架",
                severity: .pass,
                iconName: "checkmark.rectangle.stack"
            )
        }

        if isGuideVisible {
            return CaptureChecklistItem(
                kind: .framing,
                title: "机位高度与引导",
                valueLabel: "手动引导 · \(courtLineMode.shortLabel)",
                detail: "手动对齐参考（非 AI 识别）：\(perspective.heightRecommendation)",
                severity: .pass,
                iconName: "viewfinder"
            )
        }

        return CaptureChecklistItem(
            kind: .framing,
            title: "机位高度与引导",
            valueLabel: "引导框已关闭",
            detail: "已按偏好隐藏引导框；推荐\(perspective.heightRecommendation)",
            severity: .pass,
            iconName: "eye.slash"
        )
    }

    private func buildCompactHeadline(
        readiness: CapturePreCaptureReadiness,
        items: [CaptureChecklistItem],
        passedCount: Int
    ) -> String {
        switch readiness {
        case .blocked:
            if let blocker = items.first(where: { $0.severity == .blocking }) {
                return "开录受阻 · \(blocker.valueLabel)"
            }
            return "开录受阻"
        case .caution:
            if let warning = items.first(where: { $0.severity == .warning }) {
                return "机位待调 · \(warning.valueLabel)"
            }
            return "机位待调"
        case .ready:
            return "机位就绪 · \(passedCount)/\(items.count) 项正常"
        }
    }

    private func buildPrimaryTip(
        input: CapturePreCaptureChecklistInput,
        items: [CaptureChecklistItem]
    ) -> String {
        if let storageItem = items.first(where: { $0.kind == .storage && $0.severity == .blocking }) {
            return storageItem.detail
        }
        if let thermalItem = items.first(where: { $0.kind == .thermal && $0.severity == .blocking }) {
            return thermalItem.detail
        }
        if !input.isLandscapeCapture {
            return "当前为竖屏，建议横置手机并架于\(input.mountPerspective.shortLabel)位，避免只拍到半场或人出画"
        }
        if let percent = input.batteryPercentage, !input.isBatteryCharging, percent < Self.batteryLowThreshold {
            return "电量仅剩 \(max(0, percent))%，整场录制建议立即接入充电宝"
        }
        if input.thermalState == .serious {
            return "设备温度偏高，开录后将自动降帧至 30 帧保护稳定录制"
        }
        if let storageWarn = items.first(where: { $0.kind == .storage && $0.severity == .warning }) {
            return storageWarn.detail
        }
        if let batteryWarn = items.first(where: { $0.kind == .battery && $0.severity == .warning }) {
            return batteryWarn.detail
        }
        if input.hasManualCourtCalibration {
            return "已加载本镜头手动四角校准；确认网带不遮挡后场即可开录"
        }
        return "手动对齐参考（非 AI 识别）：\(input.mountPerspective.heightRecommendation)"
    }
}
