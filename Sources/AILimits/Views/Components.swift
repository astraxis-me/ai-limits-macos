import SwiftUI
import AppKit
import AILimitsCore

public struct VisualEffectView: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode
    public let state: NSVisualEffectView.State
    /// AppKit blur ignores SwiftUI `clipShape` — mask the layer explicitly.
    public let cornerRadius: CGFloat

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .active,
        cornerRadius: CGFloat = 0
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
        self.cornerRadius = cornerRadius
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = ClippedVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.cornerRadius = cornerRadius
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
        if let clipped = nsView as? ClippedVisualEffectView {
            clipped.cornerRadius = cornerRadius
        } else {
            Self.applyCornerMask(nsView, radius: cornerRadius)
        }
    }

    fileprivate static func applyCornerMask(_ view: NSView, radius: CGFloat) {
        view.wantsLayer = true
        view.layer?.cornerRadius = radius
        view.layer?.masksToBounds = radius > 0
        view.layer?.cornerCurve = .continuous
    }
}

/// NSVisualEffectView that keeps a continuous corner mask after layout.
private final class ClippedVisualEffectView: NSVisualEffectView {
    var cornerRadius: CGFloat = 0 {
        didSet { applyMask() }
    }

    override func layout() {
        super.layout()
        applyMask()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.isOpaque = false
        window?.backgroundColor = .clear
        applyMask()
    }

    private func applyMask() {
        VisualEffectView.applyCornerMask(self, radius: cornerRadius)
    }
}

public enum GlassShellStyle {
    /// Desktop widget shell.
    case desktop
    /// Menu-bar tray panel (Control Center substrate).
    case menuTray
}

/// Frosted shell: delegates to `GlisseSurface` optical multi-layer glass.
public struct GlassBackground: View {
    public var cornerRadius: CGFloat = 20
    public var style: GlassShellStyle = .desktop

    public init(cornerRadius: CGFloat = 20, style: GlassShellStyle = .desktop) {
        self.cornerRadius = cornerRadius
        self.style = style
    }

    public var body: some View {
        GlisseSurface(cornerRadius: cornerRadius, style: style)
    }
}

/// Elevated glass tile on the shell substrate: delegates to `GlisseCardSurface`.
public struct GlassCardBackground: View {
    public var cornerRadius: CGFloat = 12
    public var accent: Color = .clear
    public var isStale: Bool = false

    public init(cornerRadius: CGFloat = 12, accent: Color = .clear, isStale: Bool = false) {
        self.cornerRadius = cornerRadius
        self.accent = accent
        self.isStale = isStale
    }

    public var body: some View {
        GlisseCardSurface(cornerRadius: cornerRadius, accent: accent, isStale: isStale)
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
    public var isStale: Bool = false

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

    public var body: some View {
        GlisseProgressBar(
            window: window,
            showRemaining: showRemaining,
            compact: compact,
            accentColor: accentColor,
            isStale: isStale
        )
    }
}

public struct PlaceholderLimitRow: View {
    @Environment(\.colorScheme) private var colorScheme
    public var compact: Bool

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        VStack(alignment: .leading, spacing: compact ? 4 : 5) {
            HStack {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color.primary.opacity(0.10))
                    .frame(width: 58, height: compact ? 9 : 10)
                Spacer()
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color.primary.opacity(0.10))
                    .frame(width: 34, height: compact ? 10 : 12)
            }
            Capsule(style: .continuous)
                .fill(palette.recessedWellFill)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(palette.recessedWellBorder, lineWidth: 0.6)
                )
                .frame(height: compact ? 6.5 : 7.5)
        }
    }
}

public struct ProviderCardView: View {
    @Environment(\.colorScheme) private var colorScheme

    public let config: ProviderConfig
    public let snapshot: UsageSnapshot?
    public let state: ProviderConnectionState
    public let showRemaining: Bool
    public let compact: Bool
    public let onAuthenticate: () -> Void
    public let onRefresh: () -> Void
    public let onOpenSettings: () -> Void

    public init(
        config: ProviderConfig,
        snapshot: UsageSnapshot?,
        state: ProviderConnectionState,
        showRemaining: Bool,
        compact: Bool,
        onAuthenticate: @escaping () -> Void,
        onRefresh: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.config = config
        self.snapshot = snapshot
        self.state = state
        self.showRemaining = showRemaining
        self.compact = compact
        self.onAuthenticate = onAuthenticate
        self.onRefresh = onRefresh
        self.onOpenSettings = onOpenSettings
    }

    private var accent: Color {
        Color(hex: config.accentHex)
    }

    private var usesBrowserConnect: Bool {
        switch config.kind {
        case .grok, .chatgpt, .geminiAntigravity, .claude:
            return true
        case .zcode, .customHTTP, .customScript:
            return false
        }
    }

    private var isStaleSession: Bool {
        if case .needsAuth = state, !visibleWindows.isEmpty {
            return true
        }
        return false
    }

    private var visibleWindows: [LimitWindow] {
        guard let snapshot else { return [] }
        var rows: [LimitWindow] = []
        if let fiveHour = snapshot.fiveHour { rows.append(fiveHour) }
        if let weekly = snapshot.weekly { rows.append(weekly) }
        let extrasLimit = compact ? 1 : 2
        let filteredExtras = snapshot.extraWindows.filter { window in
            if config.kind == .grok {
                // Grok productUsage (GrokBot / Cursor / AppBuilder) is a share of one weekly pool,
                // not separate limits — keep prepaid balance and rate windows, skip product shares.
                let lower = window.id.lowercased()
                return !lower.contains("grokbot") && !lower.contains("cursor") && !lower.contains("appbuilder")
            }
            return true
        }
        rows.append(contentsOf: filteredExtras.prefix(extrasLimit))
        return rows
    }

    public var body: some View {
        GlisseCard(
            cornerRadius: compact ? GlisseTokens.Radius.cardCompact : GlisseTokens.Radius.card,
            accent: accent,
            isStale: isStaleSession
        ) {
            VStack(alignment: .leading, spacing: compact ? 5 : 8) {
                headerRow
                contentBody
                footerMetadata
            }
            .padding(compact ? 9 : 11.5)
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: compact ? 6.5 : 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                accent.opacity(colorScheme == .dark ? 0.22 : 0.18),
                                accent.opacity(colorScheme == .dark ? 0.08 : 0.07)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: compact ? 6.5 : 8, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(colorScheme == .dark ? 0.34 : 0.75),
                                        accent.opacity(0.32)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.7
                            )
                    )
                ProviderLogoView(
                    config: config,
                    size: compact ? 12 : 14
                )
            }
            .frame(width: compact ? 20 : 24, height: compact ? 20 : 24)

            Text(config.displayTitle)
                .font(GlisseTokens.Typography.cardTitle(compact: compact))
                .foregroundStyle(.primary)
                .lineLimit(1)

            if let plan = snapshot?.planName,
               !plan.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               plan.caseInsensitiveCompare(config.name) != .orderedSame {
                GlisseBadge(plan, tone: .tinted(accent))
            }

            Spacer(minLength: 4)

            stateBadge
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        if case .planned = state, usesBrowserConnect {
            HStack(spacing: 8) {
                Text(needsAuthMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Button(action: onAuthenticate) {
                    Text("Подключить")
                        .fixedSize()
                }
                .buttonStyle(.glisse(.prominent(accent: accent)))
            }
            .padding(.vertical, 2)
        } else if case .planned = state {
            HStack(spacing: 8) {
                Image(systemName: "clock.badge.checkmark")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text("Скоро")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
            }
            .padding(.vertical, 2)
        } else if !visibleWindows.isEmpty {
            VStack(spacing: compact ? 6 : 7.5) {
                ForEach(visibleWindows) { window in
                    LimitProgressBar(
                        window: window,
                        showRemaining: showRemaining,
                        compact: compact,
                        accentColor: accent,
                        isStale: isStaleSession
                    )
                }
            }

            if case .needsAuth = state {
                staleSessionPillRow
            } else if case .error(let msg) = state {
                cachedErrorPillRow(message: msg)
            }
        } else if case .needsAuth = state {
            HStack(spacing: 8) {
                Text(needsAuthMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Button(action: usesBrowserConnect ? onAuthenticate : onOpenSettings) {
                    Text(usesBrowserConnect ? "Подключить" : "Настроить")
                        .fixedSize()
                }
                .buttonStyle(.glisse(.prominent(accent: accent)))
            }
            .padding(.vertical, 2)
        } else if case .error(let msg) = state {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(GlisseTokens.Status.warning)
                        .padding(.top, 1)
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(GlisseTokens.Status.warning)
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    if usesBrowserConnect {
                        Button("Подключить", action: onAuthenticate)
                            .buttonStyle(.glisse(.prominent(accent: accent)))
                            .fixedSize()
                    }
                    Button("Повторить", action: onRefresh)
                        .buttonStyle(.glisse(.pill))
                        .fixedSize()
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    GlisseSpinner(size: 12, tint: accent)
                    Text("Получение лимитов...")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                GlisseLinearProgress(value: nil, height: 5, accent: accent)
                if !compact {
                    PlaceholderLimitRow(compact: true)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var staleSessionPillRow: some View {
        let updatedText = Formatting.relativeUpdatedString(from: snapshot?.fetchedAt)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let amber = GlisseTokens.Status.warning

        return HStack(spacing: 6) {
            Image(systemName: "clock.badge.exclamationmark")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(amber)

            Text("Сессия истекла · \(updatedText)")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(colorScheme == .dark ? amber.opacity(0.95) : Color.primary.opacity(0.85))
                .lineLimit(2)
                .minimumScaleFactor(0.9)

            Spacer(minLength: 4)

            Button(action: usesBrowserConnect ? onAuthenticate : onOpenSettings) {
                Text("Войти заново")
                    .font(.system(size: 10, weight: .semibold))
                    .fixedSize()
            }
            .buttonStyle(.glisse(.prominent(accent: amber)))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            shape.fill(amber.opacity(colorScheme == .dark ? 0.14 : 0.12))
        )
        .overlay(
            shape.strokeBorder(amber.opacity(0.32), lineWidth: 0.65)
        )
    }

    private func cachedErrorPillRow(message: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let amber = GlisseTokens.Status.warning

        return HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(amber)

            Text(message)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button("Повторить", action: onRefresh)
                .buttonStyle(.glisse(.pill))
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .background(
            shape.fill(amber.opacity(colorScheme == .dark ? 0.11 : 0.09))
        )
        .overlay(
            shape.strokeBorder(amber.opacity(0.25), lineWidth: 0.6)
        )
    }

    @ViewBuilder
    private var footerMetadata: some View {
        if !compact, let snapshot, !visibleWindows.isEmpty {
            HStack(spacing: 6) {
                Text(snapshot.sourceLabel)
                    .font(GlisseTokens.Typography.caption)
                    .foregroundStyle(.tertiary)
                if let acc = snapshot.accountLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !acc.isEmpty,
                   config.resolvedAccountLabel?.caseInsensitiveCompare(acc) != .orderedSame {
                    Text("• \(acc)")
                        .font(GlisseTokens.Typography.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer()
                Text(Formatting.relativeUpdatedString(from: snapshot.fetchedAt))
                    .font(GlisseTokens.Typography.countdown)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var needsAuthMessage: String {
        switch config.kind {
        case .grok:
            return "Требуется вход в Grok"
        case .chatgpt:
            return "Требуется вход в ChatGPT"
        case .geminiAntigravity:
            return "Требуется вход в Antigravity"
        case .claude:
            return "Войдите в Claude"
        case .zcode:
            return "Добавьте API-ключ Z.ai"
        default:
            return "Требуется настройка"
        }
    }

    @ViewBuilder
    private var stateBadge: some View {
        switch state {
        case .loading:
            GlisseSpinner(size: 11, tint: accent)
        case .connected:
            EmptyView()
        case .needsAuth:
            Circle()
                .fill(GlisseTokens.Status.warning)
                .frame(width: 7, height: 7)
                .shadow(color: GlisseTokens.Status.warning.opacity(0.55), radius: 3)
                .help(isStaleSession ? "Сессия истекла" : "Нужен вход")
        case .error:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(GlisseTokens.Status.warning)
                .help("Ошибка обновления")
        case .planned:
            GlisseBadge("Скоро", tone: .subtle)
        }
    }
}
