import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Unified Easing & Spring Specifications (Aligned with Web lib/motion.ts)

/// 三次贝塞尔缓动曲线参数契约（纯值类型，便于单测校验斜率与单调性）。
struct KwilsBezierSpec: Equatable, Hashable, Sendable {
    let c0x: Double
    let c0y: Double
    let c1x: Double
    let c1y: Double
    let defaultDuration: TimeInterval

    func animation(duration: TimeInterval? = nil) -> Animation {
        let resolvedDuration = max(0.01, duration ?? defaultDuration)
        return .timingCurve(c0x, c0y, c1x, c1y, duration: resolvedDuration)
    }

    /// 计算归一化时间进度 `u`（`0...1`）对应的缓动输出值 `y`（`0...1`）。
    func evaluateY(atProgress u: Double) -> Double {
        let clamped = min(max(u, 0), 1)
        if clamped <= 0 { return 0 }
        if clamped >= 1 { return 1 }

        var low = 0.0
        var high = 1.0
        for _ in 0..<24 {
            let mid = (low + high) * 0.5
            if sampleBezier(mid, p1: c0x, p2: c1x) < clamped {
                low = mid
            } else {
                high = mid
            }
        }
        let parameter = (low + high) * 0.5
        return sampleBezier(parameter, p1: c0y, p2: c1y)
    }

    private func sampleBezier(_ t: Double, p1: Double, p2: Double) -> Double {
        let oneMinusT = 1.0 - t
        let term1 = 3.0 * oneMinusT * oneMinusT * t * p1
        let term2 = 3.0 * oneMinusT * t * t * p2
        let term3 = t * t * t
        return term1 + term2 + term3
    }
}

/// 物理弹簧参数契约（与 Web `framer-motion` 的 mass / stiffness / damping 一一对齐）。
struct KwilsSpringSpec: Equatable, Hashable, Sendable {
    let mass: Double
    let stiffness: Double
    let damping: Double
    var initialVelocity: Double = 0

    var criticalDamping: Double {
        guard mass > 0, stiffness > 0 else { return 0 }
        return 2.0 * (mass * stiffness).squareRoot()
    }

    var dampingRatio: Double {
        let critical = criticalDamping
        guard critical > 0 else { return 1 }
        return damping / critical
    }

    var isUnderdamped: Bool {
        dampingRatio < 1.0
    }

    var animation: Animation {
        .interpolatingSpring(
            mass: mass,
            stiffness: stiffness,
            damping: damping,
            initialVelocity: initialVelocity
        )
    }
}

/// Kwils iOS 全局统一动效 Token。
/// 苹果级质感来自克制与一致：所有入场、布局让位、按压、指示胶囊、开关回弹与拖拽排序均复用此处的参数，
/// 并统一尊重系统的「减少动态效果」（`accessibilityReduceMotion`）。
enum KwilsMotion {
    /// Apple 风格主缓动：起步果断、尾段长减速 `cubic-bezier(0.32, 0.72, 0, 1)`。
    static let appleEaseSpec = KwilsBezierSpec(
        c0x: 0.32,
        c0y: 0.72,
        c1x: 0.0,
        c1y: 1.0,
        defaultDuration: 0.36
    )

    /// 柔和揭示缓动：用于面板与区块淡入 `cubic-bezier(0.22, 1, 0.36, 1)`。
    static let appleEaseSoftSpec = KwilsBezierSpec(
        c0x: 0.22,
        c0y: 1.0,
        c1x: 0.36,
        c1y: 1.0,
        defaultDuration: 0.56
    )

    /// 布局让位弹簧：面板展开/收起时相邻卡片平滑让位（260 / 30 / 0.9）。
    static let springLayoutSpec = KwilsSpringSpec(
        mass: 0.9,
        stiffness: 260,
        damping: 30
    )

    /// 按压回弹弹簧：按钮与大加分区短促回弹，无多余晃动（420 / 32 / 0.8）。
    static let springPressSpec = KwilsSpringSpec(
        mass: 0.8,
        stiffness: 420,
        damping: 32
    )

    /// 指示胶囊与比分数字滚动弹簧（380 / 34 / 0.9）。
    static let springPillSpec = KwilsSpringSpec(
        mass: 0.9,
        stiffness: 380,
        damping: 34
    )

    /// 开关滑块回弹弹簧：保留清脆的轻微过冲回弹（460 / 24 / 0.75）。
    static let springToggleBounceSpec = KwilsSpringSpec(
        mass: 0.75,
        stiffness: 460,
        damping: 24
    )

    /// 拖拽排序让位弹簧：拖拽片段交换槽位时邻居顺滑重排（340 / 28 / 0.85）。
    static let springDragSpec = KwilsSpringSpec(
        mass: 0.85,
        stiffness: 340,
        damping: 28
    )

    static var appleEase: Animation { appleEaseSpec.animation() }
    static func appleEase(duration: TimeInterval) -> Animation { appleEaseSpec.animation(duration: duration) }

    static var appleEaseSoft: Animation { appleEaseSoftSpec.animation() }
    static func appleEaseSoft(duration: TimeInterval) -> Animation { appleEaseSoftSpec.animation(duration: duration) }

    static var springLayout: Animation { springLayoutSpec.animation }
    static var springPress: Animation { springPressSpec.animation }
    static var springPill: Animation { springPillSpec.animation }
    static var springToggleBounce: Animation { springToggleBounceSpec.animation }
    static var springDrag: Animation { springDragSpec.animation }

    /// 根据系统「减少动态效果」解析动画：开启减少动态效果时返回 `nil`（瞬时完成，不产生位移/弹跳）。
    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }

    /// 执行状态变更并自动尊重系统「减少动态效果」。
    static func perform(_ animation: Animation, reduceMotion: Bool, _ updates: () -> Void) {
        if reduceMotion {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction, updates)
        } else {
            withAnimation(animation, updates)
        }
    }
}

// MARK: - Native Haptic Helper for Motion Interactions (Master Directive §4)

enum KwilsMotionHaptics {
    static func selection() {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                UISelectionFeedbackGenerator().selectionChanged()
            }
        } else {
            Task { @MainActor in
                UISelectionFeedbackGenerator().selectionChanged()
            }
        }
    }
}

// MARK: - Native Liquid Glass Material (iOS 26 Liquid Glass + iOS 17–25 Material Fallback)

enum KwilsLiquidGlassStyle: Equatable, Sendable {
    /// 顶部悬浮导航栏：高透毛玻璃 + 柔和镜面顶边高光。
    case navigationBar
    /// 内容区悬浮状态卡片：中等厚度毛玻璃 + 清晰边界。
    case floatingCard
    /// 实景相机/深色媒体画面上的悬浮记分牌与状态胶囊：深色底衬保证 3 米外可读性。
    case darkMediaOverlay
}

private struct KwilsLiquidGlassRoundedModifier: ViewModifier {
    let cornerRadius: CGFloat
    let style: KwilsLiquidGlassStyle
    let interactive: Bool
    let tintStroke: Color?
    let lineWidth: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if reduceTransparency {
            content
                .background(opaqueFallbackSurface, in: shape)
                .overlay {
                    shape.stroke(tintStroke ?? fallbackStrokeColor, lineWidth: lineWidth)
                }
        } else if #available(iOS 26.0, *) {
            switch style {
            case .darkMediaOverlay:
                if interactive {
                    content
                        .background(Brand.graphite.opacity(0.46), in: shape)
                        .glassEffect(.regular.interactive(), in: shape)
                        .overlay {
                            if let tintStroke {
                                shape.stroke(tintStroke, lineWidth: lineWidth)
                            }
                        }
                } else {
                    content
                        .background(Brand.graphite.opacity(0.46), in: shape)
                        .glassEffect(.regular, in: shape)
                        .overlay {
                            if let tintStroke {
                                shape.stroke(tintStroke, lineWidth: lineWidth)
                            }
                        }
                }
            case .navigationBar, .floatingCard:
                if interactive {
                    content
                        .glassEffect(.regular.interactive(), in: shape)
                        .overlay {
                            if let tintStroke {
                                shape.stroke(tintStroke, lineWidth: lineWidth)
                            }
                        }
                } else {
                    content
                        .glassEffect(.regular, in: shape)
                        .overlay {
                            if let tintStroke {
                                shape.stroke(tintStroke, lineWidth: lineWidth)
                            }
                        }
                }
            }
        } else {
            content
                .background {
                    materialBackground(in: shape)
                }
                .overlay {
                    specularRim(in: shape)
                }
                .shadow(
                    color: Brand.graphite.opacity(shadowOpacity),
                    radius: style == .navigationBar ? 14 : 12,
                    x: 0,
                    y: style == .navigationBar ? 6 : 5
                )
        }
    }

    private var opaqueFallbackSurface: Color {
        switch style {
        case .navigationBar, .floatingCard:
            return Brand.surface
        case .darkMediaOverlay:
            return Brand.graphite.opacity(0.92)
        }
    }

    private var fallbackStrokeColor: Color {
        switch style {
        case .navigationBar, .floatingCard:
            return Brand.hairline
        case .darkMediaOverlay:
            return Brand.onMedia.opacity(0.24)
        }
    }

    private var shadowOpacity: Double {
        switch style {
        case .navigationBar:
            return 0.06
        case .floatingCard:
            return 0.07
        case .darkMediaOverlay:
            return 0.2
        }
    }

    @ViewBuilder
    private func materialBackground(in shape: RoundedRectangle) -> some View {
        switch style {
        case .navigationBar:
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(Brand.surface.opacity(0.32))
            }
        case .floatingCard:
            ZStack {
                shape.fill(.thinMaterial)
                shape.fill(Brand.surface.opacity(0.38))
            }
        case .darkMediaOverlay:
            ZStack {
                shape.fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                shape.fill(Brand.graphite.opacity(0.5))
            }
        }
    }

    @ViewBuilder
    private func specularRim(in shape: RoundedRectangle) -> some View {
        if let tintStroke {
            shape.stroke(tintStroke, lineWidth: lineWidth)
        } else {
            switch style {
            case .navigationBar, .floatingCard:
                shape.stroke(
                    LinearGradient(
                        colors: [Brand.onMedia.opacity(0.68), Brand.hairline.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: lineWidth
                )
            case .darkMediaOverlay:
                shape.stroke(
                    LinearGradient(
                        colors: [Brand.onMedia.opacity(0.36), Brand.onMedia.opacity(0.1)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: lineWidth
                )
            }
        }
    }
}

private struct KwilsLiquidGlassCapsuleModifier: ViewModifier {
    let style: KwilsLiquidGlassStyle
    let interactive: Bool
    let tintStroke: Color?
    let lineWidth: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = Capsule(style: .continuous)

        if reduceTransparency {
            content
                .background(
                    style == .darkMediaOverlay ? Brand.graphite.opacity(0.92) : Brand.surface,
                    in: shape
                )
                .overlay {
                    shape.stroke(
                        tintStroke ?? (style == .darkMediaOverlay ? Brand.onMedia.opacity(0.24) : Brand.hairline),
                        lineWidth: lineWidth
                    )
                }
        } else if #available(iOS 26.0, *) {
            switch style {
            case .darkMediaOverlay:
                if interactive {
                    content
                        .background(Brand.graphite.opacity(0.44), in: shape)
                        .glassEffect(.regular.interactive(), in: shape)
                        .overlay {
                            if let tintStroke {
                                shape.stroke(tintStroke, lineWidth: lineWidth)
                            }
                        }
                } else {
                    content
                        .background(Brand.graphite.opacity(0.44), in: shape)
                        .glassEffect(.regular, in: shape)
                        .overlay {
                            if let tintStroke {
                                shape.stroke(tintStroke, lineWidth: lineWidth)
                            }
                        }
                }
            case .navigationBar, .floatingCard:
                if interactive {
                    content
                        .glassEffect(.regular.interactive(), in: shape)
                        .overlay {
                            if let tintStroke {
                                shape.stroke(tintStroke, lineWidth: lineWidth)
                            }
                        }
                } else {
                    content
                        .glassEffect(.regular, in: shape)
                        .overlay {
                            if let tintStroke {
                                shape.stroke(tintStroke, lineWidth: lineWidth)
                            }
                        }
                }
            }
        } else {
            content
                .background {
                    switch style {
                    case .navigationBar, .floatingCard:
                        ZStack {
                            shape.fill(.ultraThinMaterial)
                            shape.fill(Brand.surface.opacity(0.32))
                        }
                    case .darkMediaOverlay:
                        ZStack {
                            shape.fill(.ultraThinMaterial)
                                .environment(\.colorScheme, .dark)
                            shape.fill(Brand.graphite.opacity(0.48))
                        }
                    }
                }
                .overlay {
                    if let tintStroke {
                        shape.stroke(tintStroke, lineWidth: lineWidth)
                    } else {
                        shape.stroke(
                            LinearGradient(
                                colors: style == .darkMediaOverlay
                                    ? [Brand.onMedia.opacity(0.38), Brand.onMedia.opacity(0.12)]
                                    : [Brand.onMedia.opacity(0.72), Brand.hairline.opacity(0.82)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: lineWidth
                        )
                    }
                }
        }
    }
}

extension View {
    /// 为导航栏或浮卡应用原生液态玻璃材质（iOS 26 原生 `glassEffect`，iOS 17–25 镜面毛玻璃回退，尊重「降低透明度」）。
    func kwilsLiquidGlass(
        cornerRadius: CGFloat = Radius.md,
        style: KwilsLiquidGlassStyle = .floatingCard,
        interactive: Bool = false,
        tintStroke: Color? = nil,
        lineWidth: CGFloat = 1
    ) -> some View {
        modifier(
            KwilsLiquidGlassRoundedModifier(
                cornerRadius: cornerRadius,
                style: style,
                interactive: interactive,
                tintStroke: tintStroke,
                lineWidth: lineWidth
            )
        )
    }

    /// 为胶囊形状态栏、收起态记分牌应用原生液态玻璃材质。
    func kwilsLiquidGlassCapsule(
        style: KwilsLiquidGlassStyle = .floatingCard,
        interactive: Bool = false,
        tintStroke: Color? = nil,
        lineWidth: CGFloat = 1
    ) -> some View {
        modifier(
            KwilsLiquidGlassCapsuleModifier(
                style: style,
                interactive: interactive,
                tintStroke: tintStroke,
                lineWidth: lineWidth
            )
        )
    }
}

// MARK: - Numeric Score Rolling (SwiftUI contentTransition .numericText)

enum KwilsScoreRollDirection: String, Equatable, Sendable {
    case up
    case down
    case unchanged
}

/// 比分滚动状态纯逻辑模型（用于判断加分滚升 / 撤销滚降方向及格式化文本）。
struct KwilsScoreRollState: Equatable, Hashable, Sendable {
    let previousValue: Int
    let currentValue: Int

    init(previousValue: Int, currentValue: Int) {
        self.previousValue = previousValue
        self.currentValue = currentValue
    }

    init(initialValue: Int) {
        self.previousValue = initialValue
        self.currentValue = initialValue
    }

    var delta: Int {
        currentValue - previousValue
    }

    var direction: KwilsScoreRollDirection {
        if delta > 0 { return .up }
        if delta < 0 { return .down }
        return .unchanged
    }

    var countsDown: Bool {
        delta < 0
    }

    func advancing(to nextValue: Int) -> KwilsScoreRollState {
        KwilsScoreRollState(previousValue: currentValue, currentValue: nextValue)
    }
}

/// 原生逐位数字滚动视图（等价 Web `NumberFlow`）：
/// 加分向上滚动、撤销向下滚动，等宽数字不抖动；开启「减少动态效果」时瞬时切换。
struct KwilsRollingNumberText: View {
    let value: Int
    var prefix: String = ""
    var suffix: String = ""

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text("\(prefix)\(value)\(suffix)")
            .monospacedDigit()
            .contentTransition(
                reduceMotion ? .identity : .numericText(value: Double(value))
            )
            .animation(
                KwilsMotion.resolve(KwilsMotion.springPill, reduceMotion: reduceMotion),
                value: value
            )
    }
}

// MARK: - Tactile Press Button Style

/// 统一按压弹簧反馈按钮样式（尊重「减少动态效果」）。
struct KwilsPressButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.975
    var pressedOpacity: Double = 0.9

    func makeBody(configuration: Configuration) -> some View {
        PressBody(
            configuration: configuration,
            pressedScale: pressedScale,
            pressedOpacity: pressedOpacity
        )
    }

    private struct PressBody: View {
        let configuration: Configuration
        let pressedScale: CGFloat
        let pressedOpacity: Double

        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect((!reduceMotion && configuration.isPressed) ? pressedScale : 1.0)
                .opacity(configuration.isPressed ? pressedOpacity : 1.0)
                .animation(
                    KwilsMotion.resolve(KwilsMotion.springPress, reduceMotion: reduceMotion),
                    value: configuration.isPressed
                )
        }
    }
}

// MARK: - Bouncy Switch Toggle Style (开关回弹，可点 ≥ 44pt)

/// 具有原生滑块弹簧回弹与触感反馈的开关样式（热区 ≥ 44×44pt，尊重「减少动态效果」）。
struct KwilsBouncyToggleStyle: ToggleStyle {
    var activeTint: Color = Brand.sport

    func makeBody(configuration: Configuration) -> some View {
        ToggleRow(configuration: configuration, activeTint: activeTint)
    }

    private struct ToggleRow: View {
        let configuration: Configuration
        let activeTint: Color

        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Button(action: toggleValue) {
                configuration.label
                    .foregroundStyle(isEnabled ? Brand.textPrimary : Brand.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(
                BouncySwitchRowButtonStyle(
                    isOn: configuration.isOn,
                    activeTint: activeTint,
                    isEnabled: isEnabled
                )
            )
            .accessibilityValue(configuration.isOn ? "已开启" : "已关闭")
        }

        private func toggleValue() {
            guard isEnabled else { return }
            KwilsMotionHaptics.selection()
            KwilsMotion.perform(KwilsMotion.springToggleBounce, reduceMotion: reduceMotion) {
                configuration.isOn.toggle()
            }
        }
    }

    private struct BouncySwitchRowButtonStyle: ButtonStyle {
        let isOn: Bool
        let activeTint: Color
        let isEnabled: Bool

        func makeBody(configuration: Configuration) -> some View {
            RowContent(
                configuration: configuration,
                isOn: isOn,
                activeTint: activeTint,
                isEnabled: isEnabled
            )
        }

        private struct RowContent: View {
            let configuration: Configuration
            let isOn: Bool
            let activeTint: Color
            let isEnabled: Bool

            @Environment(\.accessibilityReduceMotion) private var reduceMotion

            private let trackWidth: CGFloat = 52
            private let trackHeight: CGFloat = 30
            private let thumbRestSize: CGFloat = 24
            private let thumbPressedWidth: CGFloat = 28
            private let trackInset: CGFloat = 3

            var body: some View {
                let stretchThumb = configuration.isPressed && !reduceMotion && isEnabled
                let currentThumbWidth = stretchThumb ? thumbPressedWidth : thumbRestSize

                HStack(spacing: Space.sm) {
                    configuration.label

                    ZStack(alignment: isOn ? .trailing : .leading) {
                        Capsule(style: .continuous)
                            .fill(isOn ? activeTint : Brand.surfaceAlt)
                            .overlay {
                                Capsule(style: .continuous)
                                    .stroke(
                                        isOn ? activeTint.opacity(0.4) : Brand.hairline,
                                        lineWidth: 1
                                    )
                            }

                        Capsule(style: .continuous)
                            .fill(Brand.onMedia)
                            .frame(width: currentThumbWidth, height: thumbRestSize)
                            .shadow(color: Brand.graphite.opacity(0.18), radius: 3, x: 0, y: 1.5)
                            .padding(trackInset)
                    }
                    .frame(width: trackWidth, height: trackHeight)
                    .opacity(isEnabled ? 1.0 : 0.48)
                    .scaleEffect((!reduceMotion && configuration.isPressed && isEnabled) ? 0.96 : 1.0)
                    .animation(
                        KwilsMotion.resolve(KwilsMotion.springToggleBounce, reduceMotion: reduceMotion),
                        value: isOn
                    )
                    .animation(
                        KwilsMotion.resolve(KwilsMotion.springPress, reduceMotion: reduceMotion),
                        value: configuration.isPressed
                    )
                    .frame(minWidth: 52, minHeight: 44)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
        }
    }
}

extension ToggleStyle where Self == KwilsBouncyToggleStyle {
    static var kwilsBouncy: KwilsBouncyToggleStyle {
        KwilsBouncyToggleStyle()
    }
}

// MARK: - Drag-to-Reorder Engine & SwiftUI DropDelegate (拖拽排序)

/// 纯逻辑拖拽重排引擎：负责列表片段拖拽换位与无障碍步进排序。
enum KwilsReorderEngine {
    /// 将 `draggedID` 对应元素移动至 `targetID` 所在槽位；任一 ID 不存在或相等时保持原顺序不变。
    static func moveItem<Item: Identifiable>(
        in items: [Item],
        draggedID: Item.ID,
        targetID: Item.ID
    ) -> [Item] {
        guard draggedID != targetID,
              let fromIndex = items.firstIndex(where: { $0.id == draggedID }),
              let toIndex = items.firstIndex(where: { $0.id == targetID }) else {
            return items
        }
        var updated = items
        let moved = updated.remove(at: fromIndex)
        updated.insert(moved, at: toIndex)
        return updated
    }

    /// 按偏移量（如 `-1` 前移、`+1` 后移）调整元素顺序；越界时自动夹紧。
    static func moveByOffset<Item: Identifiable>(
        in items: [Item],
        id: Item.ID,
        delta: Int
    ) -> [Item] {
        guard !items.isEmpty,
              delta != 0,
              let fromIndex = items.firstIndex(where: { $0.id == id }) else {
            return items
        }
        let destination = min(max(0, fromIndex + delta), items.count - 1)
        guard destination != fromIndex else {
            return items
        }
        var updated = items
        let moved = updated.remove(at: fromIndex)
        updated.insert(moved, at: destination)
        return updated
    }

    /// 判断指定元素是否可按 `delta` 方向继续移动（用于禁用首尾按钮）。
    static func canMove<Item: Identifiable>(
        in items: [Item],
        id: Item.ID,
        delta: Int
    ) -> Bool {
        guard !items.isEmpty,
              delta != 0,
              let index = items.firstIndex(where: { $0.id == id }) else {
            return false
        }
        let destination = min(max(0, index + delta), items.count - 1)
        return destination != index
    }
}

/// 原生拖拽排序 `DropDelegate`：经过相邻卡片时以 `KwilsMotion.springDrag` 触发邻居平滑让位与选择触感。
struct KwilsReorderDropDelegate<Item: Identifiable>: DropDelegate {
    let targetItem: Item
    let items: [Item]
    @Binding var draggedID: Item.ID?
    let reduceMotion: Bool
    let onSelectionHaptic: () -> Void
    let onReorder: ([Item]) -> Void

    init(
        targetItem: Item,
        items: [Item],
        draggedID: Binding<Item.ID?>,
        reduceMotion: Bool,
        onSelectionHaptic: @escaping () -> Void = { KwilsMotionHaptics.selection() },
        onReorder: @escaping ([Item]) -> Void
    ) {
        self.targetItem = targetItem
        self.items = items
        self._draggedID = draggedID
        self.reduceMotion = reduceMotion
        self.onSelectionHaptic = onSelectionHaptic
        self.onReorder = onReorder
    }

    func dropEntered(info: DropInfo) {
        guard let currentDraggedID = draggedID,
              currentDraggedID != targetItem.id else {
            return
        }
        let reordered = KwilsReorderEngine.moveItem(
            in: items,
            draggedID: currentDraggedID,
            targetID: targetItem.id
        )
        guard reordered.map(\.id) != items.map(\.id) else {
            return
        }
        onSelectionHaptic()
        KwilsMotion.perform(KwilsMotion.springDrag, reduceMotion: reduceMotion) {
            onReorder(reordered)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedID = nil
        return true
    }
}
