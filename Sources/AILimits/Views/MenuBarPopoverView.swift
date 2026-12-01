import SwiftUI
import AppKit
import AILimitsCore

public struct MenuBarPopoverView: View {
    @ObservedObject public var manager: UsageManager
    @ObservedObject private var updater = AppUpdater.shared
    @Environment(\.colorScheme) private var colorScheme

    public init(manager: UsageManager) {
        self.manager = manager
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 12)
                .padding(.top, 11)
                .padding(.bottom, 8)

            GlisseSegmentedControl(
                selection: Binding(
                    get: { manager.settings.showRemainingPercent },
                    set: {
                        manager.settings.showRemainingPercent = $0
                        manager.saveSettings()
                    }
                ),
                options: [
                    GlisseOption(value: true, title: "Осталось %"),
                    GlisseOption(value: false, title: "Использовано %")
                ]
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 9)

            cardsBody
                .padding(.horizontal, 10)

            footerBar
                .padding(.horizontal, 10)
                .padding(.top, 9)
                .padding(.bottom, 10)
        }
        .frame(width: 312)
        .focusEffectDisabled()
        .background(
            GlisseSurface(
                cornerRadius: GlisseTokens.Radius.menuTrayShell,
                style: .menuTray
            )
        )
    }

    private var headerBar: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let accent = GlisseTokens.Status.fill(colorScheme)

        return HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                accent.opacity(colorScheme == .dark ? 0.24 : 0.20),
                                GlisseTokens.Status.cyanDispersion.opacity(colorScheme == .dark ? 0.10 : 0.12)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(colorScheme == .dark ? 0.38 : 0.72),
                                        accent.opacity(0.30)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.7
                            )
                    )
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text("AI Лимиты")
                    .font(GlisseTokens.Typography.shellTitle)
                    .foregroundStyle(.primary)
                Text(Formatting.relativeUpdatedString(from: manager.lastRefreshDate))
                    .font(GlisseTokens.Typography.shellSubtitle)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            // Glisse floating glass toolbar pill group
            HStack(spacing: 3) {
                Button {
                    Task { await manager.refreshAll() }
                } label: {
                    if manager.isRefreshing {
                        GlisseSpinner(size: 11, tint: accent)
                            .frame(width: 24, height: 24)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.85))
                    }
                }
                .buttonStyle(.glisse(.icon, size: 24))
                .disabled(manager.isRefreshing)
                .help("Обновить")

                Button {
                    manager.onOpenSettings?()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                }
                .buttonStyle(.glisse(.icon, size: 24))
                .help("Настройки")
            }
            .padding(.horizontal, 4)
            .frame(height: 30)
            .background(
                Capsule(style: .continuous)
                    .fill(palette.controlFill(isHovered: false))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(palette.controlRim(isFocused: false, isHovered: false), lineWidth: 0.7)
                    )
            )
        }
    }

    private var cardsBody: some View {
        VStack(spacing: 7) {
            if manager.enabledProviders.isEmpty {
                GlisseCard(cornerRadius: GlisseTokens.Radius.cardCompact) {
                    VStack(spacing: 8) {
                        Text("Включите провайдера в настройках")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Button("Открыть настройки") {
                            manager.onOpenSettings?()
                        }
                        .buttonStyle(.glisse(.prominent(accent: GlisseTokens.Status.fill(colorScheme))))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 10)
                }
            } else {
                ForEach(manager.enabledProviders) { provider in
                    ProviderCardView(
                        config: provider,
                        snapshot: manager.snapshots[provider.id],
                        state: manager.states[provider.id] ?? .needsAuth,
                        showRemaining: manager.settings.showRemainingPercent,
                        compact: true,
                        onAuthenticate: { manager.onOpenWebAuth?(provider.id) },
                        onRefresh: { Task { await manager.refreshProvider(provider.id) } },
                        onOpenSettings: { manager.onOpenSettings?() }
                    )
                }
            }
        }
    }

    private var footerBar: some View {
        let palette = GlisseTokens.Palette(colorScheme)
        let accent = GlisseTokens.Status.fill(colorScheme)

        return HStack(spacing: 6) {
            // Glisse glass pill with interactive mini GlisseSwitch for desktop widget
            HStack(spacing: 7) {
                Text("Виджет")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.9))
                GlisseSwitch(
                    isOn: Binding(
                        get: { manager.settings.showDesktopWidget },
                        set: {
                            manager.settings.showDesktopWidget = $0
                            manager.saveSettings()
                        }
                    ),
                    size: .mini
                )
            }
            .padding(.leading, 10)
            .padding(.trailing, 5)
            .frame(height: 30)
            .background(
                Capsule(style: .continuous)
                    .fill(palette.controlFill(isHovered: false))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(palette.controlRim(isFocused: false, isHovered: false), lineWidth: 0.7)
                    )
            )

            Spacer(minLength: 2)

            HStack(spacing: 3) {
                Button {
                    Task { await AppUpdater.shared.checkForUpdates(interactive: true) }
                } label: {
                    if updater.isChecking || updater.isInstalling {
                        GlisseSpinner(size: 11, tint: accent)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(updater.availableUpdate != nil ? accent : .secondary)
                    }
                }
                .buttonStyle(.glisse(.icon, size: 24))
                .disabled(updater.isChecking || updater.isInstalling)
                .help("Обновления")

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.glisse(.icon, size: 24))
                .help("Выйти")
            }
            .padding(.horizontal, 4)
            .frame(height: 30)
            .background(
                Capsule(style: .continuous)
                    .fill(palette.controlFill(isHovered: false))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(palette.controlRim(isFocused: false, isHovered: false), lineWidth: 0.7)
                    )
            )
        }
    }
}
