import SwiftUI

enum ReferenceDesign {
    static let lime = Color(hex: 0xB8FF00)
    static let limeDark = Color(hex: 0x75B900)
    // 中性色随系统深浅色切换，浅色值不变（见 Brand.swift 的 Palette）。
    // lime / limeDark 是品牌色，保持固定。
    static let ink = Color.adaptive(light: Palette.textPrimaryLight, dark: Palette.textPrimaryDark)
    static let secondary = Color.adaptive(light: Palette.textSecondaryLight, dark: Palette.textSecondaryDark)
    static let tertiary = Color.adaptive(light: Palette.textTertiaryLight, dark: Palette.textTertiaryDark)
    static let canvas = Color.adaptive(light: Palette.canvasLight, dark: Palette.canvasDark)
    static let surface = Brand.surface
    static let line = Color.adaptive(light: Palette.hairlineLight, dark: Palette.hairlineDark)
    static let onMedia = Brand.onMedia
    static let onAccent = Brand.onAccent
    static let statusSuccess = Brand.statusSuccess
    static let statusWarning = Brand.statusWarning
    static let statusCritical = Brand.statusCritical
    static let statusActiveCapture = Brand.statusActiveCapture
    static let statusInfo = Brand.statusInfo
    static let accentGuide = Brand.accentGuide
    static let cardRadius: CGFloat = 16
}

/// The supplied visual specification is composed on a denser 430 pt artboard.
/// Lay out at that density and scale once so every reference screen stays aligned.
struct ReferenceScaledSurface<Content: View>: View {
    private let scale: CGFloat
    private let content: Content

    init(scale: CGFloat = 0.82, @ViewBuilder content: () -> Content) {
        self.scale = scale
        self.content = content()
    }

    var body: some View {
        GeometryReader { proxy in
            content
                .frame(
                    width: proxy.size.width / scale,
                    height: proxy.size.height / scale,
                    alignment: .topLeading
                )
                .scaleEffect(scale, anchor: .topLeading)
        }
    }
}

struct ReferenceProfileAvatar: View {
    var size: CGFloat

    var body: some View {
        Image("profile_avatar_reference")
            .resizable()
            .frame(width: size * 2.54, height: size * 3.42)
            .offset(x: -size * 0.45, y: -size * 0.47)
            .frame(width: size, height: size, alignment: .topLeading)
            .clipped()
            .clipShape(Circle())
    }
}

struct ReferenceWordmark: View {
    var suffix: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Kwils")
                .font(.system(size: 30, weight: .black))
                .italic()
                .foregroundStyle(ReferenceDesign.ink)
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .fill(ReferenceDesign.lime)
                        .frame(width: 6, height: 6)
                        .offset(x: -18, y: 1)
                }
            if let suffix {
                Text(suffix)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ReferenceSectionHeader: View {
    let title: String
    var action: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(ReferenceDesign.lime)
                .frame(width: 4, height: 18)
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
            Spacer()
            if let action {
                Button(action: { onAction?() }) {
                    HStack(spacing: 4) {
                        Text(action)
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ReferenceDesign.secondary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ReferenceCard<Content: View>: View {
    var radius: CGFloat = ReferenceDesign.cardRadius
    let content: Content

    init(radius: CGFloat = ReferenceDesign.cardRadius, @ViewBuilder content: () -> Content) {
        self.radius = radius
        self.content = content()
    }

    var body: some View {
        content
            .background(ReferenceDesign.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(ReferenceDesign.line, lineWidth: 0.8)
            }
            .shadow(color: Color.black.opacity(0.045), radius: 12, y: 5)
    }
}

struct ReferenceAssetImage: View {
    let name: String
    var height: CGFloat
    var radius: CGFloat = 12

    var body: some View {
        Image(name)
            .resizable()
            .scaledToFill()
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct ReferenceStatusDot: View {
    var color: Color = ReferenceDesign.limeDark
    var body: some View { Circle().fill(color).frame(width: 7, height: 7) }
}

struct ReferencePill: View {
    let text: String
    var foreground: Color = ReferenceDesign.ink
    var background: Color = ReferenceDesign.lime

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(background, in: Capsule())
    }
}

struct ReferenceIconButton: View {
    let icon: String
    var badge = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(ReferenceDesign.ink)
                .frame(width: 38, height: 38)
                .overlay(alignment: .topTrailing) {
                    if badge {
                        Circle().fill(Color.red).frame(width: 7, height: 7).offset(x: -2, y: 2)
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ReferenceMiniLineChart: View {
    var color: Color = ReferenceDesign.limeDark

    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let points: [CGPoint] = [
                    .init(x: 0, y: 0.76), .init(x: 0.12, y: 0.63),
                    .init(x: 0.23, y: 0.68), .init(x: 0.36, y: 0.42),
                    .init(x: 0.48, y: 0.48), .init(x: 0.61, y: 0.23),
                    .init(x: 0.74, y: 0.31), .init(x: 0.87, y: 0.16),
                    .init(x: 1, y: 0.08)
                ]
                for (index, point) in points.enumerated() {
                    let p = CGPoint(x: point.x * proxy.size.width, y: point.y * proxy.size.height)
                    index == 0 ? path.move(to: p) : path.addLine(to: p)
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}
