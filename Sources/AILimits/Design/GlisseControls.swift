import SwiftUI
import AppKit
import AILimitsCore

// MARK: - Shared Option & Size Models

public struct GlisseOption<Value: Hashable>: Identifiable {
    public let id: Value
    public let value: Value
    public let title: String
    public var subtitle: String?
    public var icon: String?
    public var swatch: Color?

    public init(
        value: Value,
        title: String,
        subtitle: String? = nil,
        icon: String? = nil,
        swatch: Color? = nil
    ) {
        self.id = value
        self.value = value
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.swatch = swatch
    }
}

public enum GlisseControlSize {
    case regular
    case mini
}

// MARK: - Shared Thumb, Lens & Popover Chrome

/// Matches `0kzh/glisse`'s `.lg-switch-thumb` / `.lg-slider-thumb`:
/// crisp white pill at rest; lifts into clear refractive glass with a bright specular rim when held/dragged.
private struct GlisseThumbPill: View {
    @Environment(\.colorScheme) private var colorScheme
    var width: CGFloat
    var height: CGFloat
    var isLifted: Bool
    var accent: Color = .clear

    var body: some View {
        let shape = Capsule(style: .continuous)
        let settledOpacity: Double = isLifted ? 0.16 : 0.96

        ZStack {
            if isLifted {
                shape.fill(.ultraThinMaterial)
            }

            // Solid white body at rest -> clears out when lifted so the track underneath shines through
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(settledOpacity),
                        Color.white.opacity(isLifted ? 0.06 : 0.90)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            // Top optical dome sheen
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(isLifted ? 0.72 : 0.45),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .center
                )
            )
            .padding(1)

            if isLifted, accent != .clear {
                shape.fill(accent.opacity(0.08))
            }
        }
        .overlay(
            // Specular rim + subtle inner dispersion (`inset 0 0 0 1.5px rgb(255 255 255 / 0.5)`)
            shape.strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(isLifted ? 0.95 : 0.85), location: 0.0),
                        .init(color: GlisseTokens.Status.cyanDispersion.opacity(isLifted ? 0.55 : 0.15), location: 0.48),
                        .init(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.12), location: 1.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isLifted ? 1.35 : 0.75
            )
        )
        .frame(width: width, height: height)
        .shadow(
            color: Color.black.opacity(isLifted ? 0.22 : (colorScheme == .dark ? 0.28 : 0.16)),
            radius: isLifted ? 8 : 3.5,
            x: 0,
            y: isLifted ? 3 : 1.5
        )
    }
}

private struct GlisseSegmentedThumb: View {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 999

    var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            shape.fill(palette.segmentThumbFill)
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? 0.24 : 0.55),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .center
                )
            )
        }
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? 0.42 : 0.90),
                        Color.black.opacity(colorScheme == .dark ? 0.16 : 0.06)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.65
            )
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.12),
            radius: 3.5,
            x: 0,
            y: 1.5
        )
    }
}

private struct GlissePopoverContainer<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let minWidth: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let isDark = colorScheme == .dark

        VStack(alignment: .leading, spacing: 3) {
            content()
        }
        .padding(6)
        .frame(minWidth: minWidth, alignment: .leading)
        .background(
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(Color.white.opacity(isDark ? 0.05 : 0.45))
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDark ? 0.12 : 0.45),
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
                GlisseTokens.Palette(colorScheme).shellRimGradient(),
                lineWidth: 0.85
            )
        )
        .clipShape(shape)
        .focusEffectDisabled()
    }
}

private struct GlisseMenuOptionRow<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let isSelected: Bool
    let accent: Color
    let action: () -> Void
    @ViewBuilder let label: () -> Content

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let isDark = colorScheme == .dark

        Button(action: action) {
            HStack(spacing: 8) {
                label()
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(accent)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minHeight: 30, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    if isSelected {
                        shape.fill(accent.opacity(isDark ? 0.18 : 0.14))
                    } else if isHovered {
                        shape.fill(Color.white.opacity(isDark ? 0.11 : 0.72))
                    }
                }
            )
            .overlay(
                shape.strokeBorder(
                    isSelected
                        ? accent.opacity(0.35)
                        : (isHovered ? Color.white.opacity(isDark ? 0.20 : 0.75) : Color.clear),
                    lineWidth: 0.65
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(GlisseTokens.Motion.hoverEase) {
                isHovered = hovering
            }
        }
    }
}

/// Shared glass pill substrate matching `.lg-input` / `.lg-select` / `.lg-button` (`--lg-field-glass`).
private struct GlisseFieldPillSurface: View {
    @Environment(\.colorScheme) private var colorScheme
    var isFocused: Bool = false
    var isHovered: Bool = false
    var accent: Color

    var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let shape = Capsule(style: .continuous)

        ZStack {
            shape.fill(.thinMaterial)
            shape.fill(palette.controlFill(isHovered: isHovered || isFocused))
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? 0.12 : 0.48),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .center
                )
            )
        }
        .overlay(
            shape.strokeBorder(
                palette.controlRim(isFocused: isFocused, isHovered: isHovered, accent: accent),
                lineWidth: isFocused ? 1.15 : 0.75
            )
        )
        .shadow(
            color: isFocused ? accent.opacity(0.22) : Color.black.opacity(colorScheme == .dark ? 0.18 : 0.06),
            radius: isFocused ? 5 : 2.5,
            x: 0,
            y: 1
        )
    }
}

// MARK: - Glisse Slider (Magnifying Clear-Glass Lens Thumb)

/// `0kzh/glisse` `.lg-slider`: 6px rail + luminous fill + white resting thumb that lifts into a clear crystal magnifying lens on hover/drag.
public struct GlisseSlider: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public var step: Double?
    public var accent: Color?
    public var valueLabel: ((Double) -> String)?

    @State private var isDragging = false
    @State private var isThumbHovered = false

    public init(
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double? = nil,
        accent: Color? = nil,
        valueLabel: ((Double) -> String)? = nil
    ) {
        self._value = value
        self.range = range
        self.step = step
        self.accent = accent
        self.valueLabel = valueLabel
    }

    private var normalizedFraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return max(0, min(1, (value - range.lowerBound) / span))
    }

    private var isLifted: Bool {
        (isDragging || isThumbHovered) && isEnabled
    }

    public var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let activeColor = accent ?? GlisseTokens.Status.fill(colorScheme)
        let trackHeight: CGFloat = isDragging ? 7.5 : 6.0
        let idleW: CGFloat = 34
        let liftedW: CGFloat = 42
        let thumbW = isLifted ? liftedW : idleW
        let thumbH: CGFloat = isLifted ? 26 : 21

        HStack(spacing: 10) {
            GeometryReader { geo in
                let totalWidth = max(idleW, geo.size.width)
                let usableWidth = max(1, totalWidth - idleW)
                let thumbCenterX = (idleW / 2) + usableWidth * normalizedFraction
                let fillWidth = max(trackHeight, min(totalWidth, thumbCenterX + 4))

                ZStack(alignment: .leading) {
                    // `--lg-rail` track
                    Capsule(style: .continuous)
                        .fill(palette.recessedWellFill)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(palette.recessedWellBorder, lineWidth: 0.65)
                        )
                        .frame(height: trackHeight)

                    // `--lg-fill` luminous fill bar
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [activeColor, activeColor.opacity(0.84)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(colorScheme == .dark ? 0.30 : 0.45), Color.clear],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                )
                                .padding(0.5)
                        )
                        .frame(width: fillWidth, height: trackHeight)
                        .shadow(color: activeColor.opacity(isDragging ? 0.38 : 0.18), radius: isDragging ? 5 : 2.5)

                    // Lifting optical lens thumb
                    GlisseThumbPill(
                        width: thumbW,
                        height: thumbH,
                        isLifted: isLifted,
                        accent: activeColor
                    )
                    .position(x: thumbCenterX, y: geo.size.height / 2)
                    .onHover { hovering in
                        withAnimation(GlisseTokens.Motion.lensSpring) {
                            isThumbHovered = hovering
                        }
                    }
                }
                .frame(height: geo.size.height)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard isEnabled else { return }
                            if !isDragging {
                                withAnimation(GlisseTokens.Motion.lensSpring) {
                                    isDragging = true
                                }
                            }
                            let clampedX = max(idleW / 2, min(totalWidth - idleW / 2, gesture.location.x))
                            let pct = (clampedX - idleW / 2) / usableWidth
                            let raw = range.lowerBound + Double(pct) * (range.upperBound - range.lowerBound)
                            let stepped: Double
                            if let step, step > 0 {
                                stepped = (raw / step).rounded() * step
                            } else {
                                stepped = raw
                            }
                            value = max(range.lowerBound, min(range.upperBound, stepped))
                        }
                        .onEnded { _ in
                            withAnimation(GlisseTokens.Motion.lensSpring) {
                                isDragging = false
                            }
                        }
                )
            }
            .frame(height: 28)

            if let valueLabel {
                Text(valueLabel(value))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .frame(minWidth: 50)
                    .background(
                        Capsule(style: .continuous)
                            .fill(palette.controlFill(isHovered: false))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(palette.recessedWellBorder, lineWidth: 0.65)
                            )
                    )
            }
        }
        .opacity(isEnabled ? 1.0 : 0.40)
        .focusEffectDisabled()
    }
}

// MARK: - Glisse Segmented Control

/// `0kzh/glisse` `.lg-segmented`: 32px full capsule track with 2px-inset sliding glass thumb.
public struct GlisseSegmentedControl<SelectionValue: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Namespace private var lensNamespace

    @Binding public var selection: SelectionValue
    public let options: [GlisseOption<SelectionValue>]
    public var accent: Color?

    @State private var hoveredValue: SelectionValue?

    public init(
        selection: Binding<SelectionValue>,
        options: [GlisseOption<SelectionValue>],
        accent: Color? = nil
    ) {
        self._selection = selection
        self.options = options
        self.accent = accent
    }

    public var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)

        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = selection == option.value
                let isHovered = hoveredValue == option.value

                Button {
                    withAnimation(GlisseTokens.Motion.lensSpring) {
                        selection = option.value
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let icon = option.icon {
                            Image(systemName: icon)
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text(option.title)
                            .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? .primary : (isHovered ? .primary : .secondary))
                    .padding(.horizontal, 11)
                    .frame(height: 28)
                    .frame(maxWidth: .infinity)
                    .background {
                        if isSelected {
                            GlisseSegmentedThumb()
                                .matchedGeometryEffect(id: "glisseSegmentThumb", in: lensNamespace)
                        } else if isHovered {
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(colorScheme == .dark ? 0.07 : 0.35))
                        }
                    }
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .onHover { hovering in
                    withAnimation(GlisseTokens.Motion.hoverEase) {
                        hoveredValue = hovering ? option.value : (hoveredValue == option.value ? nil : hoveredValue)
                    }
                }
            }
        }
        .padding(2)
        .frame(height: 32)
        .background(
            ZStack {
                Capsule(style: .continuous)
                    .fill(.thinMaterial)
                Capsule(style: .continuous)
                    .fill(palette.segmentTrackFill)
            }
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(palette.controlRim(isFocused: false, isHovered: false), lineWidth: 0.7)
        )
        .opacity(isEnabled ? 1.0 : 0.45)
        .focusEffectDisabled()
    }
}

// MARK: - Glisse Switch

/// `0kzh/glisse` `.lg-switch`: `--lg-on` track with oval white knob that lifts into clear lens on press.
public struct GlisseSwitch: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    @Binding public var isOn: Bool
    public var size: GlisseControlSize
    public var accent: Color?

    @State private var isHovered = false
    @State private var isPressed = false

    public init(
        isOn: Binding<Bool>,
        size: GlisseControlSize = .regular,
        accent: Color? = nil
    ) {
        self._isOn = isOn
        self.size = size
        self.accent = accent
    }

    public var body: some View {
        let onColor = accent ?? GlisseTokens.Status.on(colorScheme)
        let trackW: CGFloat = size == .mini ? 34 : 46
        let trackH: CGFloat = size == .mini ? 19 : 25
        let pad: CGFloat = size == .mini ? 2 : 2.5
        let knobH: CGFloat = trackH - pad * 2
        let knobW: CGFloat = isPressed ? knobH * 1.38 : knobH * 1.24
        let travel = trackW - pad * 2 - knobW
        let palette = GlisseTokens.Palette(colorScheme)

        ZStack(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(isOn ? onColor : palette.recessedWellFill)
                .overlay(
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isOn ? 0.22 : (colorScheme == .dark ? 0.04 : 0.12)),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            isOn ? onColor.opacity(0.6) : palette.recessedWellBorder,
                            lineWidth: 0.75
                        )
                )

            GlisseThumbPill(
                width: knobW,
                height: knobH,
                isLifted: isPressed,
                accent: isOn ? onColor : .clear
            )
            .offset(x: pad + (isOn ? travel : 0))
        }
        .frame(width: trackW, height: trackH)
        .contentShape(Capsule(style: .continuous))
        .opacity(isEnabled ? 1.0 : 0.40)
        .onHover { hovering in
            withAnimation(GlisseTokens.Motion.hoverEase) {
                isHovered = hovering
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard isEnabled, !isPressed else { return }
                    withAnimation(GlisseTokens.Motion.controlSpring) {
                        isPressed = true
                    }
                }
                .onEnded { gesture in
                    withAnimation(GlisseTokens.Motion.controlSpring) {
                        isPressed = false
                        if isEnabled,
                           gesture.location.x >= -10, gesture.location.x <= trackW + 10,
                           gesture.location.y >= -10, gesture.location.y <= trackH + 10 {
                            isOn.toggle()
                        }
                    }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn ? "Включено" : "Выключено")
        .focusEffectDisabled()
    }
}

// MARK: - Glisse Checkbox

/// `0kzh/glisse` `.lg-checkbox`: 19px 6pt-radius glass box, `--lg-fill` when checked, 0.92 active scale.
public struct GlisseCheckbox: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    public let title: String?
    public let subtitle: String?
    @Binding public var isOn: Bool
    public var accent: Color?

    @State private var isHovered = false
    @State private var isPressed = false

    public init(
        _ title: String? = nil,
        subtitle: String? = nil,
        isOn: Binding<Bool>,
        accent: Color? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self._isOn = isOn
        self.accent = accent
    }

    public var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let activeColor = accent ?? GlisseTokens.Status.fill(colorScheme)
        let boxShape = RoundedRectangle(cornerRadius: GlisseTokens.Radius.checkbox, style: .continuous)

        HStack(alignment: subtitle == nil ? .center : .top, spacing: 10) {
            ZStack {
                boxShape
                    .fill(isOn ? activeColor : palette.controlFill(isHovered: isHovered))

                boxShape
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isOn ? 0.30 : (colorScheme == .dark ? 0.10 : 0.45)),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )

                boxShape
                    .strokeBorder(
                        isOn
                            ? AnyShapeStyle(Color.white.opacity(0.45))
                            : AnyShapeStyle(palette.controlRim(isFocused: false, isHovered: isHovered, accent: activeColor)),
                        lineWidth: 0.75
                    )

                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(.scale(scale: 0.45).combined(with: .opacity))
                }
            }
            .frame(width: 19, height: 19)
            .scaleEffect(isPressed ? 0.92 : 1.0)
            .shadow(color: isOn ? activeColor.opacity(0.28) : .clear, radius: 4, x: 0, y: 1)

            if let title {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .opacity(isEnabled ? 1.0 : 0.40)
        .onHover { hovering in
            withAnimation(GlisseTokens.Motion.hoverEase) {
                isHovered = hovering
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard isEnabled, !isPressed else { return }
                    withAnimation(GlisseTokens.Motion.controlSpring) {
                        isPressed = true
                    }
                }
                .onEnded { gesture in
                    withAnimation(GlisseTokens.Motion.controlSpring) {
                        isPressed = false
                        if isEnabled, gesture.translation.width.magnitude < 24, gesture.translation.height.magnitude < 24 {
                            isOn.toggle()
                        }
                    }
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .focusEffectDisabled()
    }
}

// MARK: - Glisse Stepper

/// `0kzh/glisse` `.lg-stepper`: 32px full-pill glass capsule `[ − | value | + ]` with hairline separators.
public struct GlisseStepper: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    @Binding public var value: Int
    public let range: ClosedRange<Int>
    public var step: Int
    public var unitSuffix: String?
    public var formatValue: ((Int) -> String)?

    @State private var hoverMinus = false
    @State private var hoverPlus = false

    public init(
        value: Binding<Int>,
        in range: ClosedRange<Int>,
        step: Int = 1,
        unitSuffix: String? = nil,
        formatValue: ((Int) -> String)? = nil
    ) {
        self._value = value
        self.range = range
        self.step = max(1, step)
        self.unitSuffix = unitSuffix
        self.formatValue = formatValue
    }

    private var displayText: String {
        if let formatValue {
            return formatValue(value)
        }
        if let unitSuffix {
            return "\(value) \(unitSuffix)"
        }
        return "\(value)"
    }

    private var canDecrement: Bool {
        isEnabled && value > range.lowerBound
    }

    private var canIncrement: Bool {
        isEnabled && value < range.upperBound
    }

    public var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let activeColor = GlisseTokens.Status.fill(colorScheme)
        let isHovered = hoverMinus || hoverPlus

        HStack(spacing: 0) {
            Button {
                withAnimation(GlisseTokens.Motion.controlSpring) {
                    value = max(range.lowerBound, value - step)
                }
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(canDecrement ? .primary : .tertiary)
                    .frame(width: 34, height: 32)
                    .background(hoverMinus && canDecrement ? Color.white.opacity(colorScheme == .dark ? 0.12 : 0.55) : Color.clear)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canDecrement)
            .focusEffectDisabled()
            .onHover { hoverMinus = $0 }

            Rectangle()
                .fill(palette.dividerColor)
                .frame(width: 0.75, height: 16)

            Text(displayText)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .padding(.horizontal, 11)
                .frame(minWidth: 60)
                .frame(height: 32)

            Rectangle()
                .fill(palette.dividerColor)
                .frame(width: 0.75, height: 16)

            Button {
                withAnimation(GlisseTokens.Motion.controlSpring) {
                    value = min(range.upperBound, value + step)
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(canIncrement ? .primary : .tertiary)
                    .frame(width: 34, height: 32)
                    .background(hoverPlus && canIncrement ? Color.white.opacity(colorScheme == .dark ? 0.12 : 0.55) : Color.clear)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canIncrement)
            .focusEffectDisabled()
            .onHover { hoverPlus = $0 }
        }
        .background(
            GlisseFieldPillSurface(isFocused: false, isHovered: isHovered, accent: activeColor)
        )
        .clipShape(Capsule(style: .continuous))
        .opacity(isEnabled ? 1.0 : 0.45)
        .focusEffectDisabled()
    }
}

// MARK: - Glisse Input & Secure Input

/// `0kzh/glisse` `.lg-input`: 32px full-pill optical glass field with plain inner input and clear disc.
public struct GlisseInput: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var isFocused: Bool
    @State private var isHovered = false

    public let placeholder: String
    @Binding public var text: String
    public var systemImage: String?
    public var monospaced: Bool
    public var accent: Color?

    public init(
        _ placeholder: String,
        text: Binding<String>,
        systemImage: String? = nil,
        monospaced: Bool = false,
        accent: Color? = nil
    ) {
        self.placeholder = placeholder
        self._text = text
        self.systemImage = systemImage
        self.monospaced = monospaced
        self.accent = accent
    }

    public var body: some View {
        let activeColor = accent ?? GlisseTokens.Status.fill(colorScheme)

        HStack(spacing: 7) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isFocused ? activeColor : .secondary)
            }

            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, design: monospaced ? .monospaced : .default))
                .foregroundStyle(.primary)
                .focused($isFocused)
                .focusEffectDisabled()

            if !text.isEmpty && isEnabled {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary.opacity(0.75))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 32)
        .background(
            GlisseFieldPillSurface(isFocused: isFocused, isHovered: isHovered, accent: activeColor)
        )
        .clipShape(Capsule(style: .continuous))
        .opacity(isEnabled ? 1.0 : 0.50)
        .animation(GlisseTokens.Motion.hoverEase, value: isFocused)
        .onHover { hovering in
            withAnimation(GlisseTokens.Motion.hoverEase) {
                isHovered = hovering
            }
        }
    }
}

/// `0kzh/glisse` `.lg-input` secure field pill with reveal toggle.
public struct GlisseSecureInput: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var isFocused: Bool
    @State private var isHovered = false
    @State private var isRevealed = false

    public let placeholder: String
    @Binding public var text: String
    public var systemImage: String?
    public var accent: Color?

    public init(
        _ placeholder: String,
        text: Binding<String>,
        systemImage: String? = "key.fill",
        accent: Color? = nil
    ) {
        self.placeholder = placeholder
        self._text = text
        self.systemImage = systemImage
        self.accent = accent
    }

    public var body: some View {
        let activeColor = accent ?? GlisseTokens.Status.fill(colorScheme)

        HStack(spacing: 7) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isFocused ? activeColor : .secondary)
            }

            Group {
                if isRevealed {
                    TextField(placeholder, text: $text)
                } else {
                    SecureField(placeholder, text: $text)
                }
            }
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, design: isRevealed ? .monospaced : .default))
            .foregroundStyle(.primary)
            .focused($isFocused)
            .focusEffectDisabled()

            Button {
                isRevealed.toggle()
            } label: {
                Image(systemName: isRevealed ? "eye.slash" : "eye")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help(isRevealed ? "Скрыть" : "Показать")
        }
        .padding(.horizontal, 13)
        .frame(height: 32)
        .background(
            GlisseFieldPillSurface(isFocused: isFocused, isHovered: isHovered, accent: activeColor)
        )
        .clipShape(Capsule(style: .continuous))
        .opacity(isEnabled ? 1.0 : 0.50)
        .animation(GlisseTokens.Motion.hoverEase, value: isFocused)
        .onHover { hovering in
            withAnimation(GlisseTokens.Motion.hoverEase) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - Glisse Select

/// `0kzh/glisse` `.lg-select`: 32px full-pill field trigger + translucent floating glass menu.
public struct GlisseSelect<SelectionValue: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    @Binding public var selection: SelectionValue
    public let options: [GlisseOption<SelectionValue>]
    public var placeholder: String
    public var accent: Color?
    public var minPopoverWidth: CGFloat

    @State private var isOpen = false
    @State private var isHovered = false

    public init(
        selection: Binding<SelectionValue>,
        options: [GlisseOption<SelectionValue>],
        placeholder: String = "Выбрать",
        accent: Color? = nil,
        minPopoverWidth: CGFloat = 210
    ) {
        self._selection = selection
        self.options = options
        self.placeholder = placeholder
        self.accent = accent
        self.minPopoverWidth = minPopoverWidth
    }

    private var selectedOption: GlisseOption<SelectionValue>? {
        options.first { $0.value == selection }
    }

    public var body: some View {
        let activeColor = accent ?? GlisseTokens.Status.fill(colorScheme)

        Button {
            isOpen.toggle()
        } label: {
            HStack(spacing: 7) {
                if let swatch = selectedOption?.swatch {
                    Circle()
                        .fill(swatch)
                        .frame(width: 8.5, height: 8.5)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5))
                } else if let icon = selectedOption?.icon {
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(activeColor)
                }

                Text(selectedOption?.title ?? placeholder)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(selectedOption == nil ? .secondary : .primary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .animation(GlisseTokens.Motion.controlSpring, value: isOpen)
            }
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(
                GlisseFieldPillSurface(isFocused: isOpen, isHovered: isHovered, accent: activeColor)
            )
            .clipShape(Capsule(style: .continuous))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .opacity(isEnabled ? 1.0 : 0.45)
        .onHover { hovering in
            withAnimation(GlisseTokens.Motion.hoverEase) {
                isHovered = hovering
            }
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            GlissePopoverContainer(minWidth: minPopoverWidth) {
                ForEach(options) { option in
                    GlisseMenuOptionRow(
                        isSelected: option.value == selection,
                        accent: activeColor
                    ) {
                        selection = option.value
                        isOpen = false
                    } label: {
                        if let swatch = option.swatch {
                            Circle()
                                .fill(swatch)
                                .frame(width: 8.5, height: 8.5)
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5))
                        } else if let icon = option.icon {
                            Image(systemName: icon)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(activeColor)
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            Text(option.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.primary)
                            if let subtitle = option.subtitle {
                                Text(subtitle)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Glisse Combobox (Free-text Presets + Searchable Discrete Selection)

/// `0kzh/glisse` `.lg-combobox`: pill input with rotating chevron toggle and 20px-radius glass dropdown list.
public struct GlisseCombobox: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var isFocused: Bool

    @Binding public var text: String
    public let options: [GlisseOption<String>]
    public var placeholder: String
    public var systemImage: String?
    public var accent: Color?

    @State private var isOpen = false
    @State private var isHovered = false
    @State private var searchQuery = ""

    public init(
        text: Binding<String>,
        options: [GlisseOption<String>],
        placeholder: String,
        systemImage: String? = nil,
        accent: Color? = nil
    ) {
        self._text = text
        self.options = options
        self.placeholder = placeholder
        self.systemImage = systemImage
        self.accent = accent
    }

    private var filteredOptions: [GlisseOption<String>] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return options }
        return options.filter {
            $0.title.localizedCaseInsensitiveContains(q)
                || $0.value.localizedCaseInsensitiveContains(q)
        }
    }

    public var body: some View {
        let activeColor = accent ?? GlisseTokens.Status.fill(colorScheme)

        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isFocused ? activeColor : .secondary)
            }

            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary)
                .focused($isFocused)
                .focusEffectDisabled()

            Button {
                searchQuery = ""
                isOpen.toggle()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .animation(GlisseTokens.Motion.controlSpring, value: isOpen)
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Выбрать из списка")
        }
        .padding(.leading, 13)
        .padding(.trailing, 6)
        .frame(height: 32)
        .background(
            GlisseFieldPillSurface(isFocused: isFocused || isOpen, isHovered: isHovered, accent: activeColor)
        )
        .clipShape(Capsule(style: .continuous))
        .opacity(isEnabled ? 1.0 : 0.45)
        .onHover { hovering in
            withAnimation(GlisseTokens.Motion.hoverEase) {
                isHovered = hovering
            }
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            GlissePopoverContainer(minWidth: 230) {
                GlisseInput("Поиск или свой вариант...", text: $searchQuery, systemImage: "magnifyingglass", accent: activeColor)
                    .padding(.bottom, 3)

                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredOptions) { option in
                            GlisseMenuOptionRow(
                                isSelected: text.caseInsensitiveCompare(option.value) == .orderedSame,
                                accent: activeColor
                            ) {
                                text = option.value
                                isOpen = false
                            } label: {
                                if let icon = option.icon {
                                    Image(systemName: icon)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(activeColor)
                                }
                                Text(option.title)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.primary)
                            }
                        }

                        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmedQuery.isEmpty,
                           !options.contains(where: { $0.value.caseInsensitiveCompare(trimmedQuery) == .orderedSame }) {
                            GlisseMenuOptionRow(isSelected: false, accent: activeColor) {
                                text = trimmedQuery
                                isOpen = false
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(activeColor)
                                Text("Использовать «\(trimmedQuery)»")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
                .frame(maxHeight: 195)
            }
        }
    }
}

/// Searchable Liquid Glass Combobox bound to a discrete `SelectionValue`.
public struct GlisseSearchCombobox<SelectionValue: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    @Binding public var selection: SelectionValue
    public let options: [GlisseOption<SelectionValue>]
    public var placeholder: String
    public var searchPlaceholder: String
    public var accent: Color?
    public var minPopoverWidth: CGFloat

    @State private var isOpen = false
    @State private var isHovered = false
    @State private var searchQuery = ""

    public init(
        selection: Binding<SelectionValue>,
        options: [GlisseOption<SelectionValue>],
        placeholder: String = "Выбрать...",
        searchPlaceholder: String = "Поиск...",
        accent: Color? = nil,
        minPopoverWidth: CGFloat = 240
    ) {
        self._selection = selection
        self.options = options
        self.placeholder = placeholder
        self.searchPlaceholder = searchPlaceholder
        self.accent = accent
        self.minPopoverWidth = minPopoverWidth
    }

    private var selectedOption: GlisseOption<SelectionValue>? {
        options.first { $0.value == selection }
    }

    private var filteredOptions: [GlisseOption<SelectionValue>] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return options }
        return options.filter {
            $0.title.localizedCaseInsensitiveContains(q)
                || ($0.subtitle?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    public var body: some View {
        let activeColor = accent ?? GlisseTokens.Status.fill(colorScheme)

        Button {
            searchQuery = ""
            isOpen.toggle()
        } label: {
            HStack(spacing: 7) {
                if let swatch = selectedOption?.swatch {
                    Circle()
                        .fill(swatch)
                        .frame(width: 8.5, height: 8.5)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5))
                } else {
                    Image(systemName: selectedOption?.icon ?? "magnifyingglass")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(selectedOption == nil ? .secondary : activeColor)
                }

                Text(selectedOption?.title ?? placeholder)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(selectedOption == nil ? .secondary : .primary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .animation(GlisseTokens.Motion.controlSpring, value: isOpen)
            }
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(
                GlisseFieldPillSurface(isFocused: isOpen, isHovered: isHovered, accent: activeColor)
            )
            .clipShape(Capsule(style: .continuous))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .opacity(isEnabled ? 1.0 : 0.45)
        .onHover { hovering in
            withAnimation(GlisseTokens.Motion.hoverEase) {
                isHovered = hovering
            }
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            GlissePopoverContainer(minWidth: minPopoverWidth) {
                GlisseInput(searchPlaceholder, text: $searchQuery, systemImage: "magnifyingglass", accent: activeColor)
                    .padding(.bottom, 3)

                if filteredOptions.isEmpty {
                    Text("Ничего не найдено")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(filteredOptions) { option in
                                GlisseMenuOptionRow(
                                    isSelected: option.value == selection,
                                    accent: option.swatch ?? activeColor
                                ) {
                                    selection = option.value
                                    isOpen = false
                                } label: {
                                    if let swatch = option.swatch {
                                        Circle()
                                            .fill(swatch)
                                            .frame(width: 8.5, height: 8.5)
                                            .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5))
                                    } else if let icon = option.icon {
                                        Image(systemName: icon)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(activeColor)
                                    }
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(option.title)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(.primary)
                                        if let subtitle = option.subtitle {
                                            Text(subtitle)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 210)
                }
            }
        }
    }
}

// MARK: - Glisse Disclosure

/// Liquid Glass expandable disclosure section replacing stock `DisclosureGroup`.
public struct GlisseDisclosure<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    public let title: String
    public var systemImage: String?
    @Binding public var isExpanded: Bool
    private let content: Content

    @State private var isHeaderHovered = false

    public init(
        _ title: String,
        systemImage: String? = nil,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self._isExpanded = isExpanded
        self.content = content()
    }

    public var body: some View {
        GlisseCard(cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(GlisseTokens.Motion.layoutSpring) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 7) {
                        if let systemImage {
                            Image(systemName: systemImage)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    }
                    .padding(12)
                    .background(
                        isHeaderHovered
                            ? Color.white.opacity(colorScheme == .dark ? 0.05 : 0.30)
                            : Color.clear
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .onHover { hovering in
                    withAnimation(GlisseTokens.Motion.hoverEase) {
                        isHeaderHovered = hovering
                    }
                }

                if isExpanded {
                    Rectangle()
                        .fill(GlisseTokens.Palette(colorScheme).dividerColor)
                        .frame(height: 0.75)
                        .padding(.horizontal, 12)

                    content
                        .padding(12)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }
}

// MARK: - Glisse Toolbar

/// `0kzh/glisse` `.lg-toolbar`: floating 36px glass groups (`.lg-toolbar-group`) + 15px semibold window title + center segmented tab bar.
public struct GlisseToolbar<TabValue: Hashable, Trailing: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var tabNamespace

    public let title: String
    public var subtitle: String?
    @Binding public var selection: TabValue
    public let tabs: [GlisseOption<TabValue>]
    public var accent: Color?
    private let trailing: Trailing

    @State private var hoveredTab: TabValue?

    public init(
        title: String,
        subtitle: String? = nil,
        selection: Binding<TabValue>,
        tabs: [GlisseOption<TabValue>],
        accent: Color? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self._selection = selection
        self.tabs = tabs
        self.accent = accent
        self.trailing = trailing()
    }

    public var body: some View {
        let activeColor = accent ?? GlisseTokens.Status.fill(colorScheme)

        HStack(spacing: 10) {
            // Leading window title (`.lg-toolbar-title`: 15px semibold)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 16)

            Spacer(minLength: 8)

            // Center 36px floating glass toolbar group for tabs
            HStack(spacing: 4) {
                ForEach(tabs) { tab in
                    let isSelected = selection == tab.value
                    let isHovered = hoveredTab == tab.value

                    Button {
                        withAnimation(GlisseTokens.Motion.lensSpring) {
                            selection = tab.value
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if let icon = tab.icon {
                                Image(systemName: icon)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(isSelected ? activeColor : .secondary)
                            }
                            Text(tab.title)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .primary : (isHovered ? .primary : .secondary))
                        }
                        .padding(.horizontal, 13)
                        .frame(height: 28)
                        .background {
                            if isSelected {
                                GlisseSegmentedThumb()
                                    .matchedGeometryEffect(id: "glisseToolbarLens", in: tabNamespace)
                            } else if isHovered {
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.45))
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .onHover { hovering in
                        withAnimation(GlisseTokens.Motion.hoverEase) {
                            hoveredTab = hovering ? tab.value : (hoveredTab == tab.value ? nil : hoveredTab)
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            .frame(height: 36)
            .background(
                GlisseFieldPillSurface(accent: activeColor)
            )

            Spacer(minLength: 8)

            // Trailing 36px floating glass action group
            HStack(spacing: 4) {
                trailing
            }
            .padding(.horizontal, 5)
            .frame(height: 36)
            .background(
                GlisseFieldPillSurface(accent: activeColor)
            )
            .padding(.trailing, 14)
        }
        .padding(.top, 9)
        .padding(.bottom, 6)
    }
}

// MARK: - Glisse Sidebar & Row

/// `0kzh/glisse` `.lg-sidebar`: floating translucent `--lg-sidebar-glass` panel beside content.
public struct GlisseSidebar<Content: View, Footer: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    private let content: Content
    private let footer: Footer

    public init(
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.content = content()
        self.footer = footer()
    }

    public var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)

        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 4) {
                    content
                }
                .padding(8)
            }

            Rectangle()
                .fill(palette.dividerColor)
                .frame(height: 0.75)

            footer
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(
            ZStack {
                shape.fill(.thinMaterial)
                shape.fill(palette.sidebarGlassFill)
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.08 : 0.35),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .center
                    )
                )
            }
        )
        .overlay(
            shape.strokeBorder(palette.shellRimGradient(), lineWidth: 0.8)
        )
        .clipShape(shape)
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.10),
            radius: 8,
            x: 0,
            y: 3
        )
        .focusEffectDisabled()
    }
}

/// Interactive sidebar item matching macOS Liquid Glass `--lg-sidebar-selection` highlight.
public struct GlisseSidebarRow<Leading: View, Trailing: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    public let id: String
    public let title: String
    public let subtitle: String
    public let accent: Color
    public let statusColor: Color?
    public let isSelected: Bool
    public let isDropTarget: Bool
    public let selectionNamespace: Namespace.ID
    public let onSelect: () -> Void
    private let leading: Leading
    private let trailing: Trailing

    @State private var isHovered = false

    public init(
        id: String,
        title: String,
        subtitle: String,
        accent: Color,
        statusColor: Color? = nil,
        isSelected: Bool,
        isDropTarget: Bool = false,
        selectionNamespace: Namespace.ID,
        onSelect: @escaping () -> Void,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.accent = accent
        self.statusColor = statusColor
        self.isSelected = isSelected
        self.isDropTarget = isDropTarget
        self.selectionNamespace = selectionNamespace
        self.onSelect = onSelect
        self.leading = leading()
        self.trailing = trailing()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)

        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .help("Перетащите, чтобы изменить порядок")

            leading
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if let statusColor {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 5.5, height: 5.5)
                    }
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            trailing
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background {
            if isSelected {
                GlisseSegmentedThumb(cornerRadius: 11)
                    .overlay(
                        shape.fill(accent.opacity(colorScheme == .dark ? 0.16 : 0.10))
                    )
                    .matchedGeometryEffect(id: "glisseSidebarSelection", in: selectionNamespace)
            } else if isHovered {
                shape
                    .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.48))
            }
        }
        .overlay(
            shape.strokeBorder(
                isDropTarget ? accent : Color.clear,
                lineWidth: isDropTarget ? 1.5 : 0
            )
        )
        .contentShape(shape)
        .onTapGesture {
            withAnimation(GlisseTokens.Motion.lensSpring) {
                onSelect()
            }
        }
        .onHover { hovering in
            withAnimation(GlisseTokens.Motion.hoverEase) {
                isHovered = hovering
            }
        }
        .focusEffectDisabled()
    }
}
