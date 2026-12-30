import SwiftUI

// MARK: - Badminton Court Manual Framing Guide Overlay

/// 开录前羽毛球场手动对齐引导框叠加层（非 AI 自动识别，仅作取景参考，不写入录像文件）。
struct RecordFramingGuideOverlay: View {
    let preferences: CaptureFramingGuidePreferences
    let overlayOrientation: PerceptionImageOrientation
    let controlRotationDegrees: Double
    let isLandscapeCapture: Bool
    let hasManualCalibration: Bool

    var body: some View {
        GeometryReader { proxy in
            let layout = CaptureFramingGuideGeometry.compute(
                canvasSize: proxy.size,
                insets: .recordViewDefault,
                courtMode: preferences.courtLineMode,
                perspective: preferences.mountPerspective,
                overlayOrientation: overlayOrientation,
                includeSafeZone: preferences.showsSafeZone
            )

            if layout.isValid {
                ZStack {
                    Canvas { context, _ in
                        drawLines(layout.lines, in: context)
                        drawCornerBrackets(layout.cornerBrackets, in: context)
                        drawNetCenterMarker(at: layout.netMidpoint, in: context)
                    }

                    guideLegendTag
                        .rotationEffect(.degrees(controlRotationDegrees))
                        .animation(.easeInOut(duration: 0.2), value: controlRotationDegrees)
                        .position(layout.badgeAnchor)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var guideLegendTag: some View {
        let modeText = preferences.courtLineMode.shortLabel
        let perspectiveText = preferences.mountPerspective.shortLabel
        let statusPrefix = hasManualCalibration ? "已手动校准 · 参考框" : "手动对齐引导"

        return HStack(spacing: Space.xs) {
            Image(systemName: hasManualCalibration ? "checkmark.circle.fill" : "viewfinder")
                .font(.caption2.weight(.bold))
                .foregroundStyle(hasManualCalibration ? Brand.statusSuccess : Brand.primary)
            Text("\(statusPrefix) · \(modeText) · \(perspectiveText)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Brand.onMedia)
                .lineLimit(1)
            if !isLandscapeCapture {
                Text("建议横屏")
                    .font(.caption2.weight(.black))
                    .foregroundStyle(Brand.onAccent)
                    .padding(.horizontal, Space.xs)
                    .padding(.vertical, 2)
                    .background(Brand.statusWarning, in: Capsule())
            }
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, 5)
        .background(Brand.graphite.opacity(0.66), in: Capsule())
        .overlay {
            Capsule()
                .stroke(Brand.onMedia.opacity(0.22), lineWidth: 1)
        }
    }

    private func drawLines(_ lines: [CaptureFramingLine], in context: GraphicsContext) {
        for line in lines {
            var path = Path()
            path.move(to: line.start)
            path.addLine(to: line.end)

            switch line.kind {
            case .safeZoneBorder:
                context.stroke(
                    path,
                    with: .color(Brand.onMedia.opacity(0.32)),
                    style: StrokeStyle(lineWidth: 1, dash: [6, 5])
                )
            case .doublesBoundary:
                context.stroke(
                    path,
                    with: .color(line.isPrimary ? Brand.primary.opacity(0.92) : Brand.onMedia.opacity(0.34)),
                    style: StrokeStyle(
                        lineWidth: line.isPrimary ? 2.2 : 1.1,
                        lineCap: .round,
                        dash: line.isPrimary ? [] : [5, 5]
                    )
                )
            case .singlesSideline:
                context.stroke(
                    path,
                    with: .color(line.isPrimary ? Brand.primary.opacity(0.95) : Brand.onMedia.opacity(0.48)),
                    style: StrokeStyle(
                        lineWidth: line.isPrimary ? 2.2 : 1.2,
                        lineCap: .round,
                        dash: line.isPrimary ? [] : [4, 4]
                    )
                )
            case .shortServiceLine, .centerServiceLine:
                context.stroke(
                    path,
                    with: .color(Brand.onMedia.opacity(0.55)),
                    style: StrokeStyle(lineWidth: 1.2, lineCap: .round)
                )
            case .doublesLongServiceLine:
                context.stroke(
                    path,
                    with: .color(line.isPrimary ? Brand.primary.opacity(0.68) : Brand.onMedia.opacity(0.30)),
                    style: StrokeStyle(
                        lineWidth: line.isPrimary ? 1.4 : 1.0,
                        lineCap: .round,
                        dash: line.isPrimary ? [6, 4] : [3, 5]
                    )
                )
            case .netLine:
                context.stroke(
                    path,
                    with: .color(Brand.statusInfo.opacity(0.92)),
                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                )
            case .netTapeReference:
                context.stroke(
                    path,
                    with: .color(Brand.statusWarning.opacity(0.75)),
                    style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [4, 4])
                )
            }
        }
    }

    private func drawCornerBrackets(
        _ brackets: [CaptureFramingCornerBracket],
        in context: GraphicsContext
    ) {
        for bracket in brackets {
            var path = Path()
            path.move(to: bracket.firstEnd)
            path.addLine(to: bracket.corner)
            path.addLine(to: bracket.secondEnd)
            context.stroke(
                path,
                with: .color(Brand.onMedia.opacity(0.86)),
                style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
            )
        }
    }

    private func drawNetCenterMarker(at point: CGPoint, in context: GraphicsContext) {
        let dotRect = CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7)
        context.fill(Path(ellipseIn: dotRect), with: .color(Brand.statusInfo))
        context.stroke(Path(ellipseIn: dotRect), with: .color(Brand.onMedia.opacity(0.9)), lineWidth: 1)
    }
}

// MARK: - Pre-Capture Checklist Bar & Expandable Panel

/// 开录前机位检查清单（复用横屏/存储/温度/电量与手动引导状态，录中自动隐藏）。
struct RecordPreCaptureChecklistView: View {
    let checklist: CapturePreCaptureChecklistState
    let preferences: CaptureFramingGuidePreferences
    let onToggleExpanded: () -> Void
    let onToggleGuideVisible: () -> Void
    let onSelectCourtMode: (CaptureCourtLineMode) -> Void
    let onSelectPerspective: (CaptureCameraMountPerspective) -> Void
    let onOpenManualCalibration: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            compactHeaderBar

            if preferences.isChecklistExpanded {
                expandedChecklistPanel
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kwils.capture.checklist.container")
    }

    @ViewBuilder
    private var compactHeaderBar: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Space.xs) {
                checklistExpandButton
                HStack(spacing: Space.xs) {
                    guideToggleButton
                    Spacer(minLength: 0)
                }
            }
        } else {
            HStack(spacing: Space.xs) {
                checklistExpandButton
                Spacer(minLength: Space.xs)
                guideToggleButton
            }
        }
    }

    private var checklistExpandButton: some View {
        Button(action: onToggleExpanded) {
            HStack(spacing: Space.xs) {
                Circle()
                    .fill(readinessColor(for: checklist.readiness))
                    .frame(width: 9, height: 9)
                Text(checklist.compactHeadline)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.onMedia)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .multilineTextAlignment(.leading)
                Image(systemName: preferences.isChecklistExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Brand.onMedia.opacity(0.76))
            }
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .frame(minHeight: 44)
            .background(
                Brand.graphite.opacity(0.76),
                in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .stroke(readinessColor(for: checklist.readiness).opacity(0.68), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(checklist.accessibilitySummary)
        .accessibilityValue(preferences.isChecklistExpanded ? "已展开" : "已收起")
        .accessibilityHint("双击展开或收起开录前机位检查清单")
        .accessibilityIdentifier("kwils.capture.checklist.toggle")
    }

    private var guideToggleButton: some View {
        Button(action: onToggleGuideVisible) {
            HStack(spacing: 4) {
                Image(systemName: preferences.isGuideVisible ? "viewfinder" : "eye.slash")
                    .font(.caption.weight(.bold))
                Text(preferences.isGuideVisible ? "引导开" : "引导关")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }
            .foregroundStyle(preferences.isGuideVisible ? Brand.onAccent : Brand.onMedia)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .frame(minWidth: 44, minHeight: 44)
            .background(
                preferences.isGuideVisible ? Brand.primary : Brand.graphite.opacity(0.76),
                in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .stroke(
                        preferences.isGuideVisible ? Brand.primary : Brand.onMedia.opacity(0.24),
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("羽毛球场手动对齐引导框")
        .accessibilityValue(preferences.isGuideVisible ? "已开启，\(preferences.courtLineMode.displayTitle)" : "已关闭")
        .accessibilityHint("双击切换显示或隐藏手动对齐引导框，并自动记住偏好")
        .accessibilityIdentifier("kwils.capture.guide.toggle")
    }

    private var expandedChecklistPanel: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView(.vertical, showsIndicators: false) {
                    panelBody
                }
                .frame(maxHeight: 260)
            } else {
                panelBody
            }
        }
        .padding(Space.sm)
        .background(
            Brand.graphite.opacity(0.84),
            in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .stroke(readinessColor(for: checklist.readiness).opacity(0.55), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kwils.capture.checklist.panel")
    }

    private var panelBody: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(checklist.primaryTip)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.onMedia)
                .fixedSize(horizontal: false, vertical: true)

            Divider()
                .overlay(Brand.onMedia.opacity(0.16))

            ForEach(checklist.items) { item in
                checklistRow(item)
            }

            Divider()
                .overlay(Brand.onMedia.opacity(0.16))

            guideQuickControls

            Text(checklist.honestyDisclosure)
                .font(.caption2)
                .foregroundStyle(Brand.onMedia.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func checklistRow(_ item: CaptureChecklistItem) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Space.xs) {
                        Image(systemName: item.iconName)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(severityColor(for: item.severity))
                        Text(item.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Brand.onMedia)
                        Spacer(minLength: Space.xs)
                        Text(item.valueLabel)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(severityColor(for: item.severity))
                    }
                    Text(item.detail)
                        .font(.caption2)
                        .foregroundStyle(Brand.onMedia.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(alignment: .top, spacing: Space.xs) {
                    Image(systemName: item.iconName)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(severityColor(for: item.severity))
                        .frame(width: 18, alignment: .center)
                        .padding(.top, 2)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: Space.xs) {
                            Text(item.title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Brand.onMedia)
                            Spacer(minLength: Space.xs)
                            Text(item.valueLabel)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(severityColor(for: item.severity))
                        }
                        Text(item.detail)
                            .font(.caption2)
                            .foregroundStyle(Brand.onMedia.opacity(0.74))
                            .lineLimit(2)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.accessibilitySummary)
        .accessibilityIdentifier("kwils.capture.checklist.item.\(item.kind.rawValue)")
    }

    @ViewBuilder
    private var guideQuickControls: some View {
        let modeButtons = HStack(spacing: Space.xs) {
            ForEach(CaptureCourtLineMode.allCases, id: \.self) { mode in
                let selected = preferences.courtLineMode == mode
                Button {
                    onSelectCourtMode(mode)
                } label: {
                    Text(mode.displayTitle)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(selected ? Brand.onAccent : Brand.onMedia)
                        .padding(.horizontal, Space.sm)
                        .frame(minHeight: 44)
                        .background(
                            selected ? Brand.primary : Brand.onMedia.opacity(0.12),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换\(mode.displayTitle)参考")
                .accessibilityValue(selected ? "已选中" : "未选中")
                .accessibilityIdentifier("kwils.capture.guide.mode.\(mode.rawValue)")
            }
        }

        let perspectiveButtons = HStack(spacing: Space.xs) {
            ForEach(CaptureCameraMountPerspective.allCases, id: \.self) { perspective in
                let selected = preferences.mountPerspective == perspective
                Button {
                    onSelectPerspective(perspective)
                } label: {
                    Text(perspective.shortLabel)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(selected ? Brand.onMedia : Brand.onMedia.opacity(0.84))
                        .padding(.horizontal, Space.sm)
                        .frame(minHeight: 44)
                        .background(
                            selected ? Brand.statusInfo : Brand.onMedia.opacity(0.12),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换\(perspective.displayTitle)引导视角")
                .accessibilityValue(selected ? "已选中" : "未选中")
                .accessibilityIdentifier("kwils.capture.guide.perspective.\(perspective.rawValue)")
            }

            Button(action: onOpenManualCalibration) {
                Text("手动校准")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.onMedia)
                    .padding(.horizontal, Space.sm)
                    .frame(minHeight: 44)
                    .background(Brand.onMedia.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开手动四角球场校准")
            .accessibilityIdentifier("kwils.capture.guide.calibrate")
        }

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Space.xs) {
                ScrollView(.horizontal, showsIndicators: false) { modeButtons }
                ScrollView(.horizontal, showsIndicators: false) { perspectiveButtons }
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    modeButtons
                    perspectiveButtons
                }
            }
        }
    }

    private func readinessColor(for readiness: CapturePreCaptureReadiness) -> Color {
        switch readiness {
        case .ready: Brand.statusSuccess
        case .caution: Brand.statusWarning
        case .blocked: Brand.statusCritical
        }
    }

    private func severityColor(for severity: CaptureChecklistSeverity) -> Color {
        switch severity {
        case .pass: Brand.statusSuccess
        case .warning: Brand.statusWarning
        case .blocking: Brand.statusCritical
        case .unknown: Brand.onMedia.opacity(0.68)
        }
    }
}

// MARK: - Settings Sheet Sections (Framing Guide & Badminton Camera Controls)

/// 录像设置页中的「架机位引导」与「羽毛球镜头参数」配置区。
struct RecordFramingGuideSettingsSection: View {
    let preferences: CaptureFramingGuidePreferences
    let checklist: CapturePreCaptureChecklistState
    let exposureLocked: Bool
    let whiteBalanceLocked: Bool
    let isCameraControlsEnabled: Bool
    let savedPileVenueNames: [String]
    let onSetGuideVisible: (Bool) -> Void
    let onSelectCourtMode: (CaptureCourtLineMode) -> Void
    let onSelectPerspective: (CaptureCameraMountPerspective) -> Void
    let onSetShowsSafeZone: (Bool) -> Void
    let onSetMountMode: (CaptureCameraMountMode) -> Void
    let onSetPileHeight: (Double) -> Void
    let onSetPilePitch: (Int) -> Void
    let onSetPileVenueName: (String) -> Void
    let onLoadPileVenue: (String) -> Void
    let onSavePileCalibration: () -> Void
    let onSetExposureLocked: (Bool) -> Void
    let onSetWhiteBalanceLocked: (Bool) -> Void

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Image("FlowCameraPlacement")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel("手机架设示意：从底线后方居中、抬高机位拍摄整片球场")
                Text("优先放在底线后方居中并抬高机位，确认整片球场都在画面内。")
                    .font(.footnote)
                    .foregroundStyle(Brand.textSecondary)
            }

            Toggle(
                "显示手动球场引导框",
                isOn: Binding(
                    get: { preferences.isGuideVisible },
                    set: onSetGuideVisible
                )
            )
            .accessibilityIdentifier("kwils.capture.settings.guide-visible")

            Picker(
                "边线参考",
                selection: Binding(
                    get: { preferences.courtLineMode },
                    set: onSelectCourtMode
                )
            ) {
                ForEach(CaptureCourtLineMode.allCases, id: \.self) { mode in
                    Text(mode.displayTitle).tag(mode)
                }
            }

            Picker(
                "机位视角提示",
                selection: Binding(
                    get: { preferences.mountPerspective },
                    set: onSelectPerspective
                )
            ) {
                ForEach(CaptureCameraMountPerspective.allCases, id: \.self) { perspective in
                    Text(perspective.shortLabel).tag(perspective)
                }
            }

            Toggle(
                "显示球员出画安全区",
                isOn: Binding(
                    get: { preferences.showsSafeZone },
                    set: onSetShowsSafeZone
                )
            )
            .disabled(!preferences.isGuideVisible)

            HStack(alignment: .top) {
                Text("推荐架设")
                Spacer()
                Text(preferences.mountPerspective.heightRecommendation)
                    .font(.footnote)
                    .foregroundStyle(Brand.textSecondary)
                    .multilineTextAlignment(.trailing)
            }

            Picker(
                "机位模式",
                selection: Binding(get: { preferences.mountMode }, set: onSetMountMode)
            ) {
                ForEach(CaptureCameraMountMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .accessibilityIdentifier("kwils.capture.settings.mount-mode")

            if preferences.mountMode == .pile {
                Picker(
                    "桩高刻度",
                    selection: Binding(get: { preferences.pileHeightMeters }, set: onSetPileHeight)
                ) {
                    ForEach(CapturePileCameraScale.heightsMeters, id: \.self) { height in
                        Text(String(format: "%.1f 米", height)).tag(height)
                    }
                }
                .accessibilityIdentifier("kwils.capture.settings.pile-height")

                Stepper(
                    "俯仰角记录：\(preferences.pilePitchDegrees)°",
                    value: Binding(get: { preferences.pilePitchDegrees }, set: onSetPilePitch),
                    in: CapturePileCameraScale.pitchDegrees
                )
                .accessibilityIdentifier("kwils.capture.settings.pile-pitch")

                TextField(
                    "场馆名称",
                    text: Binding(get: { preferences.selectedPileVenueName }, set: onSetPileVenueName)
                )
                .textInputAutocapitalization(.words)
                .accessibilityIdentifier("kwils.capture.settings.pile-venue-name")

                if !savedPileVenueNames.isEmpty {
                    Picker("载入已存场馆标定", selection: Binding(
                        get: { preferences.selectedPileVenueName },
                        set: onLoadPileVenue
                    )) {
                        Text("选择场馆").tag("")
                        ForEach(savedPileVenueNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .accessibilityIdentifier("kwils.capture.settings.pile-load-venue")
                }

                Button("保存此场馆标定", action: onSavePileCalibration)
                    .disabled(preferences.selectedPileVenueName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("kwils.capture.settings.pile-save-calibration")

                Text("高度刻度 1.8–3.2 米；训练机位约 4.5 米的域差仍待硬件核对。这里记录安装刻度与俯仰角，不代表相机自动测量或已完成标定。")
                    .font(.footnote)
                    .foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("架机位引导")
        } footer: {
            Text(checklist.honestyDisclosure)
        }

        Section {
            Toggle(
                "锁定曝光（室内场馆防闪烁漂移）",
                isOn: Binding(
                    get: { exposureLocked },
                    set: onSetExposureLocked
                )
            )
            .disabled(!isCameraControlsEnabled)
            .accessibilityIdentifier("kwils.capture.settings.exposure-lock")

            Toggle(
                "锁定白平衡（稳定场地色温）",
                isOn: Binding(
                    get: { whiteBalanceLocked },
                    set: onSetWhiteBalanceLocked
                )
            )
            .disabled(!isCameraControlsEnabled)
            .accessibilityIdentifier("kwils.capture.settings.wb-lock")
        } header: {
            Text("羽毛球拍摄参数")
        } footer: {
            Text("默认以 1080p60 录制减少羽球拖影（不支持时自动回退 30 帧）。曝光与白平衡锁定对真实相机生效；4K30/120fps 慢动作与硬件抗频闪快门锁尚未接入。")
        }
    }
}
