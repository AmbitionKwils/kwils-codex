import SwiftUI

/// Kwils design system — bright, premium sport-tech.
/// Cool off-white canvas, sport-tech blue + teal, restrained lime energy accent.
/// (Apple Fitness / Strava / DJI Mimo grade, not a demo.)
enum Brand {
    // MARK: Canvas & surfaces — bright premium sport-tech
    static let background = Color(hex: 0xF5F5F5)    // app canvas
    static let surfaceAlt = Color(hex: 0xF5F5F5)    // soft background / insets
    static let surface = Color(hex: 0xFFFFFF)       // cards
    static let hairline = Color(hex: 0xECECEC)      // dividers / strokes

    // MARK: Text
    static let textPrimary = Color(hex: 0x0A0A0A)
    static let textSecondary = Color(hex: 0x666666)
    static let textTertiary = Color(hex: 0x999999)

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

extension Color {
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
