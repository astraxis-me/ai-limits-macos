import SwiftUI
import AppKit
import AILimitsCore

public struct VisualEffectView: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode
    public let state: NSVisualEffectView.State

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .active
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

public struct GlassBackground: View {
    public var cornerRadius: CGFloat = 20

    public init(cornerRadius: CGFloat = 20) {
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, state: .active)
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.72),
                        Color.white.opacity(0.38),
                        Color.white.opacity(0.22)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            // Soft specular highlight along the top edge
            shape.fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.55), Color.white.opacity(0)],
                    startPoint: .top,
                    endPoint: .center
                )
            )
        }
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(Color.black.opacity(0.18), lineWidth: 1)
        )
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.95), Color.white.opacity(0.35)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.25
            )
            .padding(0.5)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 8)
    }
}

public struct GlassCardBackground: View {
    public var cornerRadius: CGFloat = 14
    public var accent: Color = .clear

    public init(cornerRadius: CGFloat = 14, accent: Color = .clear) {
        self.cornerRadius = cornerRadius
        self.accent = accent
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(Color.white.opacity(0.42))
            shape.fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.55), Color.white.opacity(0.12)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            if accent != .clear {
                shape.fill(accent.opacity(0.06))
            }
        }
        .overlay(
            shape.strokeBorder(Color.black.opacity(0.14), lineWidth: 1)
        )
        .overlay(
            shape.strokeBorder(Color.white.opacity(0.85), lineWidth: 1)
                .padding(0.6)
        )
    }
}

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (56, 189, 248)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

public struct LimitProgressBar: View {
    public let window: LimitWindow
    public let showRemaining: Bool
    public let compact: Bool
    public let accentColor: Color

    public init(window: LimitWindow, showRemaining: Bool, compact: Bool, accentColor: Color) {
        self.window = window
        self.showRemaining = showRemaining
        self.compact = compact
        self.accentColor = accentColor
    }

    private var displayedPercent: Double {
        showRemaining ? window.remainingPercent : window.usedPercent
    }

    private var statusColor: Color {
        let remaining = window.remainingPercent
        if remaining > 50 {
            return Color(hex: "#10B981")
        } else if remaining >= 20 {
            return Color(hex: "#F59E0B")
        } else {
            return Color(hex: "#EF4444")
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 5) {
            HStack(spacing: 6) {
                Text(window.title)
                    .font(.system(size: compact ? 11 : 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.primary.opacity(0.72))
                    .lineLimit(1)

                if let used = window.usedValue, let limit = window.limitValue {
                    let displayVal = showRemaining ? max(0, limit - used) : used
                    let unitText = window.unit.map { " \($0)" } ?? ""
                    Text("\(Formatting.formatCount(displayVal))/\(Formatting.formatCount(limit))\(unitText)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.primary.opacity(0.45))
                }

                Spacer(minLength: 4)

                if let resetsAt = window.resetsAt {
                    Text("↻ \(Formatting.countdownString(to: resetsAt))")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.primary.opacity(0.55))
                }

                Text(Formatting.formatPercent(displayedPercent))
                    .font(.system(size: compact ? 12.5 : 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(statusColor)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.12))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
                        )

                    let fraction = max(0.0, min(1.0, displayedPercent / 100.0))
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [statusColor.opacity(0.75), statusColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(fraction > 0 ? 5 : 0, geo.size.width * fraction))
                        .shadow(color: statusColor.opacity(0.35), radius: 2, x: 0, y: 0)
                }
            }
            .frame(height: compact ? 6 : 7.5)
        }
    }
}

public struct PlaceholderLimitRow: View {
    public let title: String

    public var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("—")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(0.08))
                .frame(height: 5)
        }
    }
}

public struct ProviderCardView: View {
    public let config: ProviderConfig
    public let snapshot: UsageSnapshot?
    public let state: ProviderConnectionState
    public let showRemaining: Bool
    public let compact: Bool
    public let onAuthenticate: () -> Void
    public let onRefresh: () -> Void
    public let onOpenSettings: () -> Void

    private var accent: Color {
        Color(hex: config.accentHex)
    }

    private var usesBrowserConnect: Bool {
        switch config.kind {
        case .grok, .chatgpt, .geminiAntigravity:
            return true
        default:
            return false
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: config.symbolName)
                    .font(.system(size: compact ? 12.5 : 13.5, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 22, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(accent.opacity(0.18))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(accent.opacity(0.35), lineWidth: 0.75)
                            )
                    )

                Text(config.name)
                    .font(.system(size: compact ? 13 : 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.primary.opacity(0.92))
                    .lineLimit(1)

                if let plan = snapshot?.planName {
                    Text(plan)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(accent.opacity(0.16))
                                .overlay(Capsule(style: .continuous).strokeBorder(accent.opacity(0.4), lineWidth: 0.75))
                        )
                        .foregroundStyle(accent)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                stateBadge
            }

            // Content by state
            if case .planned = state, usesBrowserConnect {
                HStack(spacing: 8) {
                    Text(needsAuthMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: onAuthenticate) {
                        Text("Подключить")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .fixedSize()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(accent)
                }
                .padding(.vertical, 2)
            } else if case .planned = state {
                HStack(spacing: 8) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("Скоро")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                }
                .padding(.vertical, 2)
            } else if let snapshot, (snapshot.fiveHour != nil || snapshot.weekly != nil || !snapshot.extraWindows.isEmpty) {
                VStack(spacing: compact ? 6 : 7) {
                    if let fiveHour = snapshot.fiveHour {
                        LimitProgressBar(
                            window: fiveHour,
                            showRemaining: showRemaining,
                            compact: compact,
                            accentColor: accent
                        )
                    } else {
                        PlaceholderLimitRow(title: "5ч")
                    }

                    if let weekly = snapshot.weekly {
                        LimitProgressBar(
                            window: weekly,
                            showRemaining: showRemaining,
                            compact: compact,
                            accentColor: accent
                        )
                    } else {
                        PlaceholderLimitRow(title: "Неделя")
                    }

                    if !compact && !snapshot.extraWindows.isEmpty {
                        ForEach(snapshot.extraWindows.prefix(2)) { extra in
                            LimitProgressBar(
                                window: extra,
                                showRemaining: showRemaining,
                                compact: true,
                                accentColor: accent
                            )
                        }
                    }
                }

                if case .error(let msg) = state {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                        Text(msg)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            } else if case .needsAuth = state {
                HStack(spacing: 8) {
                    Text(needsAuthMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: usesBrowserConnect ? onAuthenticate : onOpenSettings) {
                        Text(usesBrowserConnect ? "Подключить" : "Настроить")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .fixedSize()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(accent)
                }
                .padding(.vertical, 2)
            } else if case .error(let msg) = state {
                VStack(alignment: .leading, spacing: 5) {
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        if usesBrowserConnect {
                            Button("Подключить", action: onAuthenticate)
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .fixedSize()
                        }
                        Button("Повторить", action: onRefresh)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Получение лимитов...")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            if !compact, let snapshot, snapshot.fiveHour != nil || snapshot.weekly != nil || !snapshot.extraWindows.isEmpty {
                HStack(spacing: 6) {
                    Text(snapshot.sourceLabel)
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.primary.opacity(0.42))
                    if let acc = snapshot.accountLabel {
                        Text("• \(acc)")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.42))
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(Formatting.relativeUpdatedString(from: snapshot.fetchedAt))
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.primary.opacity(0.42))
                }
            }
        }
        .padding(compact ? 11 : 13)
        .background(GlassCardBackground(cornerRadius: 14, accent: accent))
    }

    private var needsAuthMessage: String {
        switch config.kind {
        case .grok:
            return "Требуется вход в Grok"
        case .chatgpt:
            return "Требуется вход в ChatGPT"
        case .geminiAntigravity:
            return "Требуется вход в Gemini"
        default:
            return "Требуется настройка"
        }
    }

    @ViewBuilder
    private var stateBadge: some View {
        switch state {
        case .loading:
            ProgressView()
                .controlSize(.mini)
        case .connected:
            Circle()
                .fill(Color(hex: "#10B981"))
                .frame(width: 7, height: 7)
        case .needsAuth:
            Circle()
                .fill(Color.orange)
                .frame(width: 7, height: 7)
        case .error:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
        case .planned:
            Text("План")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Color.primary.opacity(0.08), in: Capsule())
        }
    }
}
