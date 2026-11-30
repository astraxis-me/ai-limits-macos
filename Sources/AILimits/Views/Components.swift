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

/// Frosted shell: blur substrate + translucent glass tint on top.
public struct GlassBackground: View {
    public var cornerRadius: CGFloat = 20
    public var style: GlassShellStyle = .desktop

    public init(cornerRadius: CGFloat = 20, style: GlassShellStyle = .desktop) {
        self.cornerRadius = cornerRadius
        self.style = style
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let material: NSVisualEffectView.Material = .hudWindow
        ZStack {
            // Substrate (system blur). Must mask in AppKit — SwiftUI clipShape won't cut it.
            VisualEffectView(
                material: material,
                blendingMode: .behindWindow,
                state: .active,
                cornerRadius: cornerRadius
            )
            // Glass tint sitting on the substrate
            shape.fill(Color.primary.opacity(style == .menuTray ? 0.07 : 0.05))
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(style == .menuTray ? 0.14 : 0.10),
                        Color.white.opacity(0.02)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.42),
                        Color.white.opacity(0.10),
                        Color.primary.opacity(0.18)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.9
            )
        )
        // Soft depth only — hard black corner fill comes from an unmasked blur layer.
        .shadow(color: .black.opacity(0.18), radius: style == .menuTray ? 14 : 10, x: 0, y: 6)
    }
}

/// Elevated glass tile on the shell substrate.
public struct GlassCardBackground: View {
    public var cornerRadius: CGFloat = 12
    public var accent: Color = .clear

    public init(cornerRadius: CGFloat = 12, accent: Color = .clear) {
        self.cornerRadius = cornerRadius
        self.accent = accent
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(.thinMaterial)
            shape.fill(Color.white.opacity(0.10))
            if accent != .clear {
                shape.fill(accent.opacity(0.08))
            }
        }
        .overlay(
            shape.strokeBorder(Color.white.opacity(0.28), lineWidth: 0.7)
        )
        .shadow(color: .black.opacity(0.12), radius: 6, x: 0, y: 2)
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
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(1)

                if let used = window.usedValue, let limit = window.limitValue {
                    let displayVal = showRemaining ? max(0, limit - used) : used
                    let unitText = window.unit.map { " \($0)" } ?? ""
                    Text("\(Formatting.formatCount(displayVal))/\(Formatting.formatCount(limit))\(unitText)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                if let resetsAt = window.resetsAt {
                    Text("↻ \(Formatting.countdownString(to: resetsAt))")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Text(Formatting.formatPercent(displayedPercent))
                    .font(.system(size: compact ? 13 : 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(statusColor)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.12))

                    let fraction = max(0.0, min(1.0, displayedPercent / 100.0))
                    Capsule(style: .continuous)
                        .fill(statusColor)
                        .frame(width: max(fraction > 0 ? 5 : 0, geo.size.width * fraction))
                }
            }
            .frame(height: compact ? 6 : 7)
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
        case .grok, .chatgpt, .geminiAntigravity, .claude:
            return true
        case .customHTTP, .customScript:
            return false
        }
    }

    private var visibleWindows: [LimitWindow] {
        guard let snapshot else { return [] }
        var rows: [LimitWindow] = []
        if let fiveHour = snapshot.fiveHour { rows.append(fiveHour) }
        if let weekly = snapshot.weekly { rows.append(weekly) }
        // Grok productUsage (GrokBot / Cursor / AppBuilder) is a share of one weekly pool,
        // not separate limits — never show as progress bars.
        if config.kind != .grok {
            let extrasLimit = compact ? 1 : 2
            rows.append(contentsOf: snapshot.extraWindows.prefix(extrasLimit))
        }
        return rows
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 7) {
            // Header
            HStack(spacing: 7) {
                ProviderLogoView(
                    config: config,
                    size: compact ? 14 : 16
                )

                Text(config.name)
                    .font(.system(size: compact ? 12 : 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if let plan = snapshot?.planName,
                   !plan.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   plan.caseInsensitiveCompare(config.name) != .orderedSame {
                    Text(plan)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(accent.opacity(0.16))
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
                        .font(.system(size: 11, weight: .medium))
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
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                }
                .padding(.vertical, 2)
            } else if !visibleWindows.isEmpty {
                VStack(spacing: compact ? 6 : 7) {
                    ForEach(visibleWindows) { window in
                        LimitProgressBar(
                            window: window,
                            showRemaining: showRemaining,
                            compact: compact,
                            accentColor: accent
                        )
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
                        .font(.system(size: 11, weight: .medium))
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

            if !compact, let snapshot, !visibleWindows.isEmpty {
                HStack(spacing: 6) {
                    Text(snapshot.sourceLabel)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                    if let acc = snapshot.accountLabel {
                        Text("• \(acc)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(Formatting.relativeUpdatedString(from: snapshot.fetchedAt))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(compact ? 8 : 11)
        .background(GlassCardBackground(cornerRadius: compact ? 11 : 13, accent: accent))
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
            return "Требуется вход в Claude"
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
            // Connected is obvious from the bars — no green "status light".
            EmptyView()
        case .needsAuth:
            Circle()
                .fill(Color.orange)
                .frame(width: 7, height: 7)
                .help("Нужен вход")
        case .error:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
                .help("Ошибка обновления")
        case .planned:
            Text("Скоро")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Color.primary.opacity(0.08), in: Capsule())
        }
    }
}
