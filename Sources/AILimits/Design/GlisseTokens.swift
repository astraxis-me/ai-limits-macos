import SwiftUI

/// Optical Liquid Glass design tokens inspired by Glisse (`--lg-*`),
/// calibrated for native macOS light and dark appearances.
public enum GlisseTokens {
    public enum Radius {
        /// Matches `FloatingWidgetController` hosting layer corner radius.
        public static let desktopShell: CGFloat = 22
        /// Matches `MenuBarController` hosting layer corner radius.
        public static let menuTrayShell: CGFloat = 20
        public static let sheetShell: CGFloat = 20
        public static let toolbar: CGFloat = 18
        public static let card: CGFloat = 15
        public static let popover: CGFloat = 18
        public static let cardCompact: CGFloat = 13
        public static let innerWell: CGFloat = 10
        public static let control: CGFloat = 10
        public static let checkbox: CGFloat = 6
        public static let pill: CGFloat = 999
    }

    public enum Motion {
        public static let pressScale: CGFloat = 0.96
        public static let hoverScale: CGFloat = 1.015
        public static let pressSpring = Animation.spring(response: 0.25, dampingFraction: 0.78)
        public static let lensSpring = Animation.spring(response: 0.28, dampingFraction: 0.78)
        public static let controlSpring = Animation.spring(response: 0.22, dampingFraction: 0.76)
        public static let hoverEase = Animation.easeOut(duration: 0.16)
        public static let layoutSpring = Animation.spring(response: 0.32, dampingFraction: 0.84)
    }

    public enum Status {
        public static let healthy = Color(hex: "#34C759")
        public static let warning = Color(hex: "#F59E0B")
        public static let critical = Color(hex: "#FF383C")
        public static let sky = Color(hex: "#0088FF")
        public static let cyanDispersion = Color(hex: "#7DD3FC")
        public static let violetDispersion = Color(hex: "#C4B5FD")

        public static func fill(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(hex: "#0091FF") : Color(hex: "#0088FF")
        }

        public static func on(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(hex: "#30D158") : Color(hex: "#34C759")
        }

        public static func destructive(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(hex: "#FF4245") : Color(hex: "#FF383C")
        }
    }

    public enum Typography {
        public static let shellTitle = Font.system(size: 13.5, weight: .semibold)
        public static let shellSubtitle = Font.system(size: 10, weight: .medium)
        public static let sectionHeader = Font.system(size: 11.5, weight: .semibold)

        public static func cardTitle(compact: Bool) -> Font {
            .system(size: compact ? 12 : 13.5, weight: .semibold)
        }

        public static func metricTitle(compact: Bool) -> Font {
            .system(size: compact ? 11 : 12, weight: .semibold)
        }

        public static func metricPercent(compact: Bool) -> Font {
            .system(size: compact ? 13 : 14, weight: .bold, design: .rounded)
        }

        public static let countdown = Font.system(size: 10, weight: .medium, design: .monospaced)
        public static let caption = Font.system(size: 10, weight: .medium)
        public static let pill = Font.system(size: 10.5, weight: .semibold, design: .rounded)
        public static let bodySmall = Font.system(size: 11.5, weight: .regular)
    }

    public struct Palette {
        public let scheme: ColorScheme

        public init(_ scheme: ColorScheme) {
            self.scheme = scheme
        }

        private var isDark: Bool { scheme == .dark }

        public func shellBaseTint(for style: GlassShellStyle) -> Color {
            switch (style, isDark) {
            case (.menuTray, true):
                return Color.white.opacity(0.055)
            case (.menuTray, false):
                return Color.white.opacity(0.32)
            case (.desktop, true):
                return Color.white.opacity(0.04)
            case (.desktop, false):
                return Color.white.opacity(0.24)
            }
        }

        public func shellDomeSheen(for style: GlassShellStyle) -> LinearGradient {
            let topOpacity: Double = switch (style, isDark) {
            case (.menuTray, true): 0.16
            case (.menuTray, false): 0.42
            case (.desktop, true): 0.13
            case (.desktop, false): 0.34
            }
            return LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(topOpacity), location: 0.0),
                    .init(color: Color.white.opacity(topOpacity * 0.25), location: 0.34),
                    .init(color: Color.clear, location: 0.72),
                    .init(color: Color.black.opacity(isDark ? 0.14 : 0.03), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        public func shellRimGradient() -> LinearGradient {
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(isDark ? 0.46 : 0.78), location: 0.0),
                    .init(color: Status.cyanDispersion.opacity(isDark ? 0.22 : 0.32), location: 0.32),
                    .init(color: Status.violetDispersion.opacity(isDark ? 0.14 : 0.20), location: 0.62),
                    .init(color: Color.primary.opacity(isDark ? 0.18 : 0.14), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        public func cardFill(isHovered: Bool, isStale: Bool) -> Color {
            if isStale {
                return isDark
                    ? Color.white.opacity(isHovered ? 0.08 : 0.055)
                    : Color.white.opacity(isHovered ? 0.48 : 0.36)
            }
            return isDark
                ? Color.white.opacity(isHovered ? 0.13 : 0.09)
                : Color.white.opacity(isHovered ? 0.72 : 0.56)
        }

        public func cardDomeSheen(isStale: Bool) -> LinearGradient {
            let peak = isStale ? (isDark ? 0.08 : 0.22) : (isDark ? 0.15 : 0.44)
            return LinearGradient(
                colors: [
                    Color.white.opacity(peak),
                    Color.white.opacity(0.01)
                ],
                startPoint: .top,
                endPoint: .center
            )
        }

        public func cardRimGradient(accent: Color, isHovered: Bool, isStale: Bool) -> LinearGradient {
            let topOpacity = isHovered ? (isDark ? 0.46 : 0.85) : (isDark ? 0.28 : 0.62)
            let midColor: Color = if isStale {
                Status.warning.opacity(isDark ? 0.32 : 0.42)
            } else if accent != .clear {
                accent.opacity(isHovered ? 0.45 : 0.24)
            } else {
                Status.cyanDispersion.opacity(isHovered ? 0.30 : 0.16)
            }
            let bottomOpacity = isDark ? 0.14 : 0.12

            return LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(topOpacity), location: 0.0),
                    .init(color: midColor, location: 0.48),
                    .init(color: Color.primary.opacity(bottomOpacity), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        public var recessedWellFill: Color {
            isDark ? Color.black.opacity(0.28) : Color.black.opacity(0.08)
        }

        public var recessedWellBorder: Color {
            isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.09)
        }

        public var innerHairline: Color {
            Color.white.opacity(isDark ? 0.24 : 0.65)
        }

        public var dividerColor: Color {
            isDark ? Color(red: 235/255, green: 235/255, blue: 245/255).opacity(0.16)
                   : Color(red: 60/255, green: 60/255, blue: 67/255).opacity(0.15)
        }

        public var sidebarGlassFill: Color {
            isDark ? Color(red: 19/255, green: 19/255, blue: 19/255).opacity(0.55)
                   : Color(red: 227/255, green: 226/255, blue: 225/255).opacity(0.58)
        }

        public var segmentTrackFill: Color {
            isDark ? Color.white.opacity(0.08)
                   : Color(red: 118/255, green: 118/255, blue: 128/255).opacity(0.14)
        }

        public var segmentThumbFill: Color {
            isDark ? Color(red: 235/255, green: 235/255, blue: 245/255).opacity(0.30)
                   : Color.white
        }

        public func controlFill(isHovered: Bool) -> Color {
            if isDark {
                return isHovered
                    ? Color(red: 150/255, green: 150/255, blue: 150/255).opacity(0.40)
                    : Color(red: 110/255, green: 110/255, blue: 110/255).opacity(0.35)
            } else {
                return isHovered
                    ? Color(red: 236/255, green: 236/255, blue: 240/255).opacity(0.82)
                    : Color(red: 252/255, green: 252/255, blue: 252/255).opacity(0.62)
            }
        }

        public func controlRim(isFocused: Bool, isHovered: Bool, accent: Color = Status.sky) -> LinearGradient {
            if isFocused {
                return LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(isDark ? 0.68 : 0.95), location: 0.0),
                        .init(color: accent.opacity(isDark ? 0.85 : 0.80), location: 0.48),
                        .init(color: Status.cyanDispersion.opacity(isDark ? 0.45 : 0.50), location: 1.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            let topOpacity = isHovered ? (isDark ? 0.36 : 0.90) : (isDark ? 0.24 : 0.72)
            let bottomOpacity = isDark ? 0.22 : 0.10
            return LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(topOpacity), location: 0.0),
                    .init(color: Color.white.opacity(isDark ? 0.08 : 0.25), location: 0.45),
                    .init(color: Color.black.opacity(bottomOpacity), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        public func lensFill(isActive: Bool) -> LinearGradient {
            let topOpacity: Double = isActive
                ? (isDark ? 0.42 : 0.96)
                : (isDark ? 0.28 : 0.88)
            let bottomOpacity: Double = isActive
                ? (isDark ? 0.22 : 0.78)
                : (isDark ? 0.16 : 0.70)
            return LinearGradient(
                colors: [
                    Color.white.opacity(topOpacity),
                    Color.white.opacity(bottomOpacity)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        public func lensRim(isActive: Bool) -> LinearGradient {
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(isActive ? 0.95 : 0.78), location: 0.0),
                    .init(color: Status.cyanDispersion.opacity(isActive ? 0.55 : 0.30), location: 0.45),
                    .init(color: Status.violetDispersion.opacity(isActive ? 0.38 : 0.20), location: 0.80),
                    .init(color: Color.primary.opacity(isDark ? 0.22 : 0.14), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        public func shadowColor(for style: GlassShellStyle) -> Color {
            switch (style, isDark) {
            case (.menuTray, true): return .black.opacity(0.32)
            case (.menuTray, false): return .black.opacity(0.16)
            case (.desktop, true): return .black.opacity(0.26)
            case (.desktop, false): return .black.opacity(0.12)
            }
        }
    }
}
