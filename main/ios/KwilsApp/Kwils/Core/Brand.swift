import SwiftUI
import UIKit

/// Kwils design system — bright, premium sport-tech.
/// Cool off-white canvas, sport-tech blue + teal, restrained lime energy accent.
/// (Apple Fitness / Strava / DJI Mimo grade, not a demo.)
enum Brand {
    // MARK: Canvas & surfaces — bright premium sport-tech
    // 中性色随系统深浅色切换（Dark Mode 第一步）。浅色值与原固定值完全一致；
    // 根视图仍强制浅色，所以在去掉强制浅色之前界面不会有任何变化。
    static let background = Color.adaptive(light: Palette.canvasLight, dark: Palette.canvasDark)        // app canvas
    static let surfaceAlt = Color.adaptive(light: Palette.canvasLight, dark: Palette.insetDark)          // soft background / insets
    static let surface = Color.adaptive(light: Palette.surfaceLight, dark: Palette.surfaceDark)          // cards
    static let hairline = Color.adaptive(light: Palette.hairlineLight, dark: Palette.hairlineDark)       // dividers / strokes

    // MARK: Text
    static let textPrimary = Color.adaptive(light: Palette.textPrimaryLight, dark: Palette.textPrimaryDark)
    static let textSecondary = Color.adaptive(light: Palette.textSecondaryLight, dark: Palette.textSecondaryDark)
    static let textTertiary = Color.adaptive(light: Palette.textTertiaryLight, dark: Palette.textTertiaryDark)

    // MARK: Semantic status & media foreground tokens
    static let onMedia = Color.adaptive(light: Palette.surfaceLight, dark: Palette.surfaceLight)
    static let onAccent = graphite
    static let statusSuccess = Color.adaptive(light: Palette.statusSuccess, dark: Palette.statusSuccess)
    static let statusWarning = Color.adaptive(light: Palette.statusWarning, dark: Palette.statusWarning)
    static let statusCritical = Color.adaptive(light: Palette.statusCritical, dark: Palette.statusCritical)
    static let statusActiveCapture = Color.adaptive(light: Palette.statusActiveCapture, dark: Palette.statusActiveCapture)
    static let statusInfo = Color.adaptive(light: Palette.statusInfo, dark: Palette.statusInfo)
    static let accentGuide = Color.adaptive(light: Palette.accentGuide, dark: Palette.accentGuide)

    // 品牌色、状态色、graphite / navy、渐变保持固定，不随深浅色变化：
    // 它们在强制深色的录像页面里也在用，改了会立刻影响现有界面。

    // MARK: Brand colors
    static let primary = Color(hex: 0xB8FF00)       // Kwils Lime
    static let cyanBrand = Color(hex: 0x75B900)     // Legacy semantic alias, now Kwils green
    static let teal = Color(hex: 0x14A66A)          // Positive operational state
    static let lime = Color(hex: 0xB8FF00)          // Energy Lime
    static let sport = Color(hex: 0x75B900)         // Active sport state
    static let graphite = Color(hex: 0x0A0A0A)      // Graphite Black
    static let success = Color(hex: 0x14A66A)       // verified / completed
    static let danger = Color(hex: 0xFF3B4E)        // record / destructive
    static let amber = Color(hex: 0xFFCF4A)

    // MARK: Legacy-compatible aliases (so older screens keep compiling)
    static let paper = background
    static let panel = surface
    static let elevated = surfaceAlt
    static let line = hairline
    static let navyElevated = surfaceAlt
    static let text = textPrimary
    static let muted = textSecondary
    static let tertiary = textTertiary
    static let ink = textPrimary
    static let accent = primary
    static let accentGlow = Color(hex: 0x5E8BFF)
    static let coral = danger
    static let cyan = teal
    static let volt = lime
    static let orange = amber
    static let pink = Color(hex: 0xFF4D6A)
    static let navy = Color(hex: 0x0B1220)
    static let onPrimary = Color.white
    static let onNavy = Color.white

    // MARK: Gradients (premium sport-tech)
    static let brandGradient = LinearGradient(
        colors: [Color(hex: 0x0A0A0A), Color(hex: 0x75B900)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let heroGradient = LinearGradient(
        colors: [Color(hex: 0x0A0A0A), Color(hex: 0x75B900)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let voltGradient = LinearGradient(
        colors: [Color(hex: 0xB8FF00), Color(hex: 0x75B900)], startPoint: .leading, endPoint: .trailing
    )
    /// Highlight / 精彩片段 gradient.
    static let highlightGradient = LinearGradient(
        colors: [Color(hex: 0xB8FF00), Color(hex: 0x75B900)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    // MARK: Shadows
    static func softShadow<V: View>(_ view: V, y: CGFloat = 10, radius: CGFloat = 18, opacity: Double = 0.05) -> some View {
        view.shadow(color: Color(hex: 0x0B1220).opacity(opacity), radius: radius, x: 0, y: y)
    }
}

/// 中性色的浅色 / 深色取值。浅色列就是改造前的固定值。
enum Palette {
    static let canvasLight: UInt = 0xF5F5F5
    static let canvasDark: UInt = 0x0B0B0C
    static let insetDark: UInt = 0x161618
    static let surfaceLight: UInt = 0xFFFFFF
    static let surfaceDark: UInt = 0x1C1C1E
    static let hairlineLight: UInt = 0xECECEC
    static let hairlineDark: UInt = 0x2C2C2E
    static let textPrimaryLight: UInt = 0x0A0A0A
    static let textPrimaryDark: UInt = 0xF5F5F5
    static let textSecondaryLight: UInt = 0x666666
    static let textSecondaryDark: UInt = 0xA1A1A6
    static let textTertiaryLight: UInt = 0x999999
    static let textTertiaryDark: UInt = 0x6E6E73
    static let statusSuccess: UInt = 0x1EAD63
    static let statusWarning: UInt = 0xFFB547
    static let statusCritical: UInt = 0xFF6B5A
    static let statusActiveCapture: UInt = 0xFF5C4D
    static let statusInfo: UInt = 0x2E8BFF
    static let accentGuide: UInt = 0x8A63FF
}

extension Color {
    /// 随系统深浅色解析的颜色。思路参考 microsoft/SwiftStreamingMarkdown 的
    /// `Color.dynamic(light:dark:)`（MIT），按本项目的 hex 取值方式重写。
    static func adaptive(light: UInt, dark: UInt) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(kwilsHex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    init(hex: UInt, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

extension UIColor {
    convenience init(kwilsHex hex: UInt) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - Spacing / Radius

enum Space {
    static let xs: CGFloat = 6
    static let sm: CGFloat = 10
    static let md: CGFloat = 14
    static let lg: CGFloat = 18
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum Radius {
    static let sm: CGFloat = 14
    static let md: CGFloat = 18
    static let button: CGFloat = 20
    static let lg: CGFloat = 24       // standard card radius
    static let xl: CGFloat = 28
}

// MARK: - Typography

extension Font {
    static func kwilsDisplay(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy) }
    static func kwilsNumber(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy, design: .rounded) }
    static let kwilsTitle = Font.system(.title2).weight(.bold)
    static let kwilsHeadline = Font.system(.headline).weight(.semibold)
    static let kwilsEyebrow = Font.system(.caption2).weight(.heavy)
}

// MARK: - Card surface

struct KwilsCard: ViewModifier {
    var padding: CGFloat = Space.lg
    var radius: CGFloat = Radius.lg
    var shadow: Bool = true

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Brand.hairline, lineWidth: 1) }
            .shadow(color: shadow ? Color(hex: 0x0B1220).opacity(0.05) : .clear, radius: 16, x: 0, y: 9)
    }
}

extension View {
    func kwilsCard(padding: CGFloat = Space.lg, radius: CGFloat = Radius.lg, shadow: Bool = true) -> some View {
        modifier(KwilsCard(padding: padding, radius: radius, shadow: shadow))
    }
}

// MARK: - Buttons

/// Primary CTA — sport-tech blue pill.
struct KwilsPrimaryButtonStyle: ButtonStyle {
    var fill: Color = Brand.primary
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .foregroundStyle(.white)
            .background(fill, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
            .opacity(configuration.isPressed ? 0.88 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// Secondary — quiet light pill.
struct KwilsSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .foregroundStyle(Brand.textPrimary)
            .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.button, style: .continuous).stroke(Brand.hairline) }
            .opacity(configuration.isPressed ? 0.88 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
