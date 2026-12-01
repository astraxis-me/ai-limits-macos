import SwiftUI
import AppKit
import AILimitsCore

// MARK: - Optical Glass Shell Surface

/// Main refractive Liquid Glass window/panel shell backed by an AppKit-masked
/// `NSVisualEffectView` (`ClippedVisualEffectView` via `VisualEffectView`).
public struct GlisseSurface: View {
    @Environment(\.colorScheme) private var colorScheme

    public var cornerRadius: CGFloat
    public var style: GlassShellStyle

    public init(cornerRadius: CGFloat = GlisseTokens.Radius.desktopShell, style: GlassShellStyle = .desktop) {
        self.cornerRadius = cornerRadius
        self.style = style
    }

    public var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            VisualEffectView(
                material: .hudWindow,
                blendingMode: .behindWindow,
                state: .active,
                cornerRadius: cornerRadius
            )

            shape.fill(palette.shellBaseTint(for: style))
            shape.fill(palette.shellDomeSheen(for: style))
        }
        .clipShape(shape)
        .overlay(
            // Subtle top-edge inner hairline
            shape
                .inset(by: 0.9)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            palette.innerHairline,
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .center
                    ),
                    lineWidth: 0.65
                )
        )
        .overlay(
            // Prismatic multi-stop rim light
            shape.strokeBorder(palette.shellRimGradient(), lineWidth: 0.95)
        )
        .shadow(
            color: palette.shadowColor(for: style),
            radius: style == .menuTray ? 16 : 12,
            x: 0,
            y: style == .menuTray ? 8 : 5
        )
        .focusEffectDisabled()
    }
}

/// Full-bleed optical Liquid Glass backdrop for titled macOS windows
/// (`SettingsView`, `BrowserAuthView`, `AddCustomProviderSheet`).
public struct GlisseWindowSurface: View {
    @Environment(\.colorScheme) private var colorScheme

    public var cornerRadius: CGFloat

    public init(cornerRadius: CGFloat = 0) {
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        ZStack {
            VisualEffectView(
                material: .hudWindow,
                blendingMode: .behindWindow,
                state: .active,
                cornerRadius: cornerRadius
            )

            Color.white.opacity(isDark ? 0.035 : 0.24)

            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(isDark ? 0.11 : 0.34), location: 0.0),
                    .init(color: Color.white.opacity(isDark ? 0.02 : 0.08), location: 0.38),
                    .init(color: Color.clear, location: 0.72),
                    .init(color: Color.black.opacity(isDark ? 0.16 : 0.03), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .ignoresSafeArea()
        .focusEffectDisabled()
    }
}

// MARK: - Elevated Optical Glass Card

/// Background optical layer for elevated glass cards.
public struct GlisseCardSurface: View {
    @Environment(\.colorScheme) private var colorScheme

    public var cornerRadius: CGFloat
    public var accent: Color
    public var isStale: Bool
    public var isHovered: Bool

    public init(
        cornerRadius: CGFloat = GlisseTokens.Radius.card,
        accent: Color = .clear,
        isStale: Bool = false,
        isHovered: Bool = false
    ) {
        self.cornerRadius = cornerRadius
        self.accent = accent
        self.isStale = isStale
        self.isHovered = isHovered
    }

    public var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            shape.fill(palette.cardFill(isHovered: isHovered, isStale: isStale))
            shape.fill(palette.cardDomeSheen(isStale: isStale))

            if accent != .clear {
                shape.fill(
                    LinearGradient(
                        colors: [
                            accent.opacity(isStale ? 0.03 : (isHovered ? 0.12 : 0.08)),
                            accent.opacity(0.015)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                palette.cardRimGradient(accent: accent, isHovered: isHovered, isStale: isStale),
                lineWidth: isHovered ? 0.95 : 0.75
            )
        )
        .shadow(
            color: .black.opacity(colorScheme == .dark ? (isHovered ? 0.22 : 0.15) : (isHovered ? 0.11 : 0.07)),
            radius: isHovered ? 8 : 5,
            x: 0,
            y: isHovered ? 3 : 2
        )
    }
}

/// Elevated optical glass card container with hover rim glow.
public struct GlisseCard<Content: View>: View {
    public let cornerRadius: CGFloat
    public let accent: Color
    public let isStale: Bool
    private let content: Content

    @State private var isHovered = false

    public init(
        cornerRadius: CGFloat = GlisseTokens.Radius.card,
        accent: Color = .clear,
        isStale: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.accent = accent
        self.isStale = isStale
        self.content = content()
    }

    public var body: some View {
        content
            .background(
                GlisseCardSurface(
                    cornerRadius: cornerRadius,
                    accent: accent,
                    isStale: isStale,
                    isHovered: isHovered
                )
            )
            .onHover { hovering in
                withAnimation(GlisseTokens.Motion.hoverEase) {
                    isHovered = hovering
                }
            }
            .focusEffectDisabled()
    }
}

// MARK: - Tactile Glisse Button Styles

public enum GlisseButtonVariant {
    case glass
    case prominent(accent: Color = GlisseTokens.Status.sky)
    case pill
    case icon
}

public struct GlisseButtonStyle: ButtonStyle {
    public let variant: GlisseButtonVariant
    public var size: CGFloat

    public init(variant: GlisseButtonVariant = .glass, size: CGFloat = 24) {
        self.variant = variant
        self.size = size
    }

    public func makeBody(configuration: Configuration) -> some View {
        GlisseButtonBody(configuration: configuration, variant: variant, size: size)
            .focusEffectDisabled()
    }
}

private struct GlisseButtonBody: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    let configuration: ButtonStyle.Configuration
    let variant: GlisseButtonVariant
    let size: CGFloat

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let isPressed = configuration.isPressed
        let scale: CGFloat = isPressed
            ? GlisseTokens.Motion.pressScale
            : (isHovered && isEnabled ? GlisseTokens.Motion.hoverScale : 1.0)

        styledContent(isPressed: isPressed)
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(scale)
            .animation(GlisseTokens.Motion.pressSpring, value: isPressed)
            .animation(GlisseTokens.Motion.hoverEase, value: isHovered)
            .onHover { hovering in
                isHovered = hovering
            }
            .focusEffectDisabled()
    }

    @ViewBuilder
    private func styledContent(isPressed: Bool) -> some View {
        switch variant {
        case .glass:
            let shape = Capsule(style: .continuous)
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    ZStack {
                        shape.fill(Color.white.opacity(isDark ? (isHovered ? 0.16 : 0.095) : (isHovered ? 0.78 : 0.56)))
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isDark ? 0.14 : 0.48),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                    }
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? (isDark ? 0.48 : 0.92) : (isDark ? 0.28 : 0.68)),
                                Color.primary.opacity(isDark ? 0.16 : 0.10)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                )
                .contentShape(shape)

        case .prominent(let accent):
            let shape = Capsule(style: .continuous)
            configuration.label
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    ZStack {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    accent.opacity(isPressed ? 0.85 : (isHovered ? 1.0 : 0.92)),
                                    accent.opacity(isPressed ? 0.72 : 0.78)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isHovered ? 0.34 : 0.24),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                    }
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? 0.65 : 0.45),
                                accent.opacity(0.35)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
                )
                .shadow(color: accent.opacity(isHovered ? 0.34 : 0.20), radius: isHovered ? 7 : 4, x: 0, y: 2)
                .contentShape(shape)

        case .pill:
            let shape = Capsule(style: .continuous)
            configuration.label
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(
                    ZStack {
                        shape.fill(Color.white.opacity(isDark ? (isHovered ? 0.14 : 0.075) : (isHovered ? 0.72 : 0.46)))
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(isDark ? 0.10 : 0.38), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? (isDark ? 0.44 : 0.88) : (isDark ? 0.22 : 0.56)),
                                Color.primary.opacity(0.10)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.7
                    )
                )
                .contentShape(shape)

        case .icon:
            let shape = Circle()
            configuration.label
                .frame(width: size, height: size)
                .background(
                    ZStack {
                        shape.fill(Color.white.opacity(isDark ? (isHovered ? 0.16 : 0.085) : (isHovered ? 0.76 : 0.48)))
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(isDark ? 0.14 : 0.45), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? (isDark ? 0.48 : 0.90) : (isDark ? 0.24 : 0.58)),
                                Color.primary.opacity(0.10)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.7
                    )
                )
                .contentShape(shape)
        }
    }
}

public extension ButtonStyle where Self == GlisseButtonStyle {
    static func glisse(_ variant: GlisseButtonVariant, size: CGFloat = 24) -> GlisseButtonStyle {
        GlisseButtonStyle(variant: variant, size: size)
    }
}

// MARK: - Frosted Badge

public enum GlisseBadgeTone {
    case tinted(Color)
    case warning
    case subtle
}

public struct GlisseBadge: View {
    @Environment(\.colorScheme) private var colorScheme

    public let text: String
    public var systemImage: String?
    public var tone: GlisseBadgeTone

    public init(_ text: String, systemImage: String? = nil, tone: GlisseBadgeTone = .subtle) {
        self.text = text
        self.systemImage = systemImage
        self.tone = tone
    }

    private var foregroundColor: Color {
        switch tone {
        case .tinted(let accent): return accent
        case .warning: return GlisseTokens.Status.warning
        case .subtle: return .secondary
        }
    }

    private var fillColor: Color {
        let isDark = colorScheme == .dark
        switch tone {
        case .tinted(let accent):
            return accent.opacity(isDark ? 0.18 : 0.14)
        case .warning:
            return GlisseTokens.Status.warning.opacity(isDark ? 0.18 : 0.15)
        case .subtle:
            return Color.primary.opacity(isDark ? 0.09 : 0.06)
        }
    }

    private var strokeColor: Color {
        let isDark = colorScheme == .dark
        switch tone {
        case .tinted(let accent):
            return accent.opacity(isDark ? 0.34 : 0.28)
        case .warning:
            return GlisseTokens.Status.warning.opacity(isDark ? 0.38 : 0.35)
        case .subtle:
            return Color.white.opacity(isDark ? 0.16 : 0.50)
        }
    }

    public var body: some View {
        let shape = Capsule(style: .continuous)
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 9.5, weight: .semibold))
            }
            Text(text)
                .font(GlisseTokens.Typography.pill)
                .lineLimit(1)
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(
            ZStack {
                shape.fill(fillColor)
                shape.fill(
                    LinearGradient(
                        colors: [Color.white.opacity(colorScheme == .dark ? 0.10 : 0.35), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        )
        .overlay(
            shape.strokeBorder(strokeColor, lineWidth: 0.65)
        )
    }
}

// MARK: - Optical Liquid Glass Progress Bar

public struct GlisseProgressBar: View {
    @Environment(\.colorScheme) private var colorScheme

    public let window: LimitWindow
    public let showRemaining: Bool
    public let compact: Bool
    public let accentColor: Color
    public var isStale: Bool

    public init(
        window: LimitWindow,
        showRemaining: Bool,
        compact: Bool,
        accentColor: Color,
        isStale: Bool = false
    ) {
        self.window = window
        self.showRemaining = showRemaining
        self.compact = compact
        self.accentColor = accentColor
        self.isStale = isStale
    }

    private var displayedPercent: Double {
        showRemaining ? window.remainingPercent : window.usedPercent
    }

    private var statusColor: Color {
        let remaining = window.remainingPercent
        if remaining > 50 {
            return GlisseTokens.Status.healthy
        } else if remaining >= 20 {
            return GlisseTokens.Status.warning
        } else {
            return GlisseTokens.Status.critical
        }
    }

    public var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let trackHeight: CGFloat = compact ? 6.5 : 7.5

        VStack(alignment: .leading, spacing: compact ? 4 : 5) {
            HStack(spacing: 6) {
                Text(window.title)
                    .font(GlisseTokens.Typography.metricTitle(compact: compact))
                    .foregroundStyle(.primary.opacity(isStale ? 0.72 : 0.88))
                    .lineLimit(1)

                if let used = window.usedValue, let limit = window.limitValue {
                    let displayVal = showRemaining ? max(0, limit - used) : used
                    let unitText = window.unit.map { " \($0)" } ?? ""
                    Text("\(Formatting.formatCount(displayVal))/\(Formatting.formatCount(limit))\(unitText)")
                        .font(GlisseTokens.Typography.countdown)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                if let resetsAt = window.resetsAt {
                    Text("↻ \(Formatting.countdownString(to: resetsAt))")
                        .font(GlisseTokens.Typography.countdown)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule(style: .continuous)
                                .fill(palette.recessedWellFill.opacity(0.6))
                        )
                }

                Text(Formatting.formatPercent(displayedPercent))
                    .font(GlisseTokens.Typography.metricPercent(compact: compact))
                    .monospacedDigit()
                    .foregroundStyle(isStale ? statusColor.opacity(0.78) : statusColor)
            }

            GeometryReader { geo in
                let fraction = max(0.0, min(1.0, displayedPercent / 100.0))
                let fillWidth = max(fraction > 0 ? trackHeight : 0, geo.size.width * fraction)

                ZStack(alignment: .leading) {
                    // Recessed optical glass track
                    Capsule(style: .continuous)
                        .fill(palette.recessedWellFill)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(palette.recessedWellBorder, lineWidth: 0.6)
                        )

                    // Liquid fill + top specular gloss
                    if fillWidth > 0 {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        statusColor.opacity(0.96),
                                        statusColor.opacity(0.76)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color.white.opacity(colorScheme == .dark ? 0.38 : 0.52),
                                                Color.clear
                                            ],
                                            startPoint: .top,
                                            endPoint: .center
                                        )
                                    )
                                    .padding(0.7)
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.22 : 0.45), lineWidth: 0.5)
                            )
                            .frame(width: fillWidth)
                            .shadow(color: statusColor.opacity(isStale ? 0.08 : 0.30), radius: 3.5, x: 0, y: 0.5)
                            .animation(GlisseTokens.Motion.layoutSpring, value: fillWidth)
                    }
                }
            }
            .frame(height: trackHeight)
        }
        .opacity(isStale ? 0.55 : 1.0)
    }
}

// MARK: - Standalone Liquid Glass Linear Progress & Spinner

/// Linear Liquid Glass progress bar supporting determinate (`0...1`) and indeterminate states.
public struct GlisseLinearProgress: View {
    @Environment(\.colorScheme) private var colorScheme

    public var value: Double?
    public var height: CGFloat
    public var accent: Color

    @State private var shimmerPhase: CGFloat = -0.35

    public init(value: Double? = nil, height: CGFloat = 6, accent: Color = GlisseTokens.Status.sky) {
        self.value = value
        self.height = height
        self.accent = accent
    }

    public var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)

        GeometryReader { geo in
            let width = geo.size.width

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(palette.recessedWellFill)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(palette.recessedWellBorder, lineWidth: 0.65)
                    )

                if let value {
                    let clamped = max(0, min(1, value))
                    let fillW = clamped > 0 ? max(height, width * clamped) : 0
                    if fillW > 0 {
                        liquidFill(width: fillW)
                            .animation(GlisseTokens.Motion.layoutSpring, value: fillW)
                    }
                } else {
                    let barW = max(36, width * 0.34)
                    let xOffset = (width + barW) * shimmerPhase - barW
                    liquidFill(width: barW)
                        .offset(x: xOffset)
                }
            }
            .clipShape(Capsule(style: .continuous))
        }
        .frame(height: height)
        .onAppear {
            guard value == nil else { return }
            shimmerPhase = 0
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: false)) {
                shimmerPhase = 1.0
            }
        }
    }

    private func liquidFill(width: CGFloat) -> some View {
        Capsule(style: .continuous)
            .fill(
                LinearGradient(
                    colors: [accent.opacity(0.95), accent.opacity(0.76)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(colorScheme == .dark ? 0.38 : 0.55), Color.clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                    .padding(0.6)
            )
            .frame(width: width)
            .shadow(color: accent.opacity(0.32), radius: 3, x: 0, y: 0.5)
    }
}

/// Optical Liquid Glass 8-spoke radial spinner (`.lg-spinner` in `0kzh/glisse`).
public struct GlisseSpinner: View {
    public var size: CGFloat
    public var tint: Color

    public init(size: CGFloat = 16, lineWidth: CGFloat = 2, tint: Color = .primary) {
        self.size = size
        self.tint = tint
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let period = 0.8
            let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period

            ZStack {
                ForEach(0..<8, id: \.self) { index in
                    let spokePhase = (phase - Double(index) / 8.0 + 1.0).truncatingRemainder(dividingBy: 1.0)
                    let opacity = spokeOpacity(for: spokePhase)

                    Capsule(style: .continuous)
                        .fill(tint.opacity(opacity))
                        .frame(width: size * 0.13, height: size * 0.30)
                        .offset(y: -size * 0.34)
                        .rotationEffect(.degrees(Double(index) * 45.0))
                }
            }
            .frame(width: size, height: size)
        }
    }

    private func spokeOpacity(for t: Double) -> Double {
        if t < 0.125 {
            return 0.08 + (t / 0.125) * 0.72
        } else {
            return max(0.08, 0.80 - ((t - 0.125) / 0.875) * 0.72)
        }
    }
}
