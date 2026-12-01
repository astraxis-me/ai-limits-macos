import SwiftUI
import AILimitsCore

public struct DesktopWidgetView: View {
    @ObservedObject public var manager: UsageManager
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    public init(manager: UsageManager) {
        self.manager = manager
    }

    private var isCompact: Bool {
        manager.settings.compactWidget
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 8 : 10) {
            headerDragBar

            if manager.enabledProviders.isEmpty {
                GlisseCard(cornerRadius: GlisseTokens.Radius.card) {
                    VStack(spacing: 8) {
                        Text("Нет активных провайдеров")
                            .font(.system(size: 12, weight: .medium))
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
                VStack(spacing: isCompact ? 6.5 : 8.5) {
                    ForEach(manager.enabledProviders) { provider in
                        ProviderCardView(
                            config: provider,
                            snapshot: manager.snapshots[provider.id],
                            state: manager.states[provider.id] ?? .needsAuth,
                            showRemaining: manager.settings.showRemainingPercent,
                            compact: isCompact,
                            onAuthenticate: { manager.onOpenWebAuth?(provider.id) },
                            onRefresh: { Task { await manager.refreshProvider(provider.id) } },
                            onOpenSettings: { manager.onOpenSettings?() }
                        )
                    }
                }
            }

            if !isCompact {
                footerStrip
            }
        }
        .padding(isCompact ? 10 : 12)
        .frame(width: isCompact ? 280 : 332)
        .animation(GlisseTokens.Motion.layoutSpring, value: isCompact)
        .focusEffectDisabled()
        .background(
            GlisseSurface(
                cornerRadius: GlisseTokens.Radius.desktopShell,
                style: .desktop
            )
        )
        .onHover { hovering in
            withAnimation(GlisseTokens.Motion.hoverEase) {
                isHovering = hovering
            }
        }
    }

    private var headerDragBar: some View {
        let palette = GlisseTokens.Palette(colorScheme)

        return HStack(spacing: 6) {
            // Left floating Glisse pill drag handle
            HStack(spacing: 6) {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.30 : 0.24))
                    .frame(width: 12, height: 3.5)

                Text("AI Лимиты")
                    .font(.system(size: isCompact ? 12 : 13, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                Capsule(style: .continuous)
                    .fill(palette.controlFill(isHovered: false))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(palette.controlRim(isFocused: false, isHovered: false), lineWidth: 0.7)
                    )
            )

            Spacer(minLength: 4)

            // Right Glisse floating toolbar pill group
            HStack(spacing: 3) {
                Button {
                    Task { await manager.refreshAll() }
                } label: {
                    if manager.isRefreshing {
                        GlisseSpinner(size: 11, tint: GlisseTokens.Status.fill(colorScheme))
                            .frame(width: 22, height: 22)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.85))
                            .frame(width: 22, height: 22)
                    }
                }
                .buttonStyle(.glisse(.icon, size: 22))
                .disabled(manager.isRefreshing)
                .help("Обновить сейчас")

                Button {
                    withAnimation(GlisseTokens.Motion.layoutSpring) {
                        manager.settings.compactWidget.toggle()
                        manager.saveSettings()
                    }
                } label: {
                    Image(systemName: isCompact ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                }
                .buttonStyle(.glisse(.icon, size: 22))
                .help(isCompact ? "Подробный вид" : "Компактный вид")

                Button {
                    manager.settings.widgetLevel = manager.settings.widgetLevel == .desktopPinned
                        ? .floatingAboveWindows
                        : .desktopPinned
                    manager.saveSettings()
                } label: {
                    Image(systemName: manager.settings.widgetLevel == .floatingAboveWindows ? "pin.fill" : "pin")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(
                            manager.settings.widgetLevel == .floatingAboveWindows
                                ? GlisseTokens.Status.fill(colorScheme)
                                : .primary.opacity(0.85)
                        )
                }
                .buttonStyle(.glisse(.icon, size: 22))
                .help(
                    manager.settings.widgetLevel == .floatingAboveWindows
                        ? "Закрепить на рабочем столе"
                        : "Поверх всех окон"
                )

                Button {
                    manager.onOpenSettings?()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                }
                .buttonStyle(.glisse(.icon, size: 22))
                .help("Настройки")
            }
            .padding(.horizontal, 4)
            .frame(height: 28)
            .background(
                Capsule(style: .continuous)
                    .fill(palette.controlFill(isHovered: isHovering))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(palette.controlRim(isFocused: false, isHovered: isHovering), lineWidth: 0.7)
                    )
            )
            .opacity(isHovering || manager.isRefreshing ? 1.0 : 0.76)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WindowDragHandle())
        .help("Перетащите за заголовок")
    }

    private var footerStrip: some View {
        HStack(spacing: 8) {
            GlisseBadge(
                Formatting.relativeUpdatedString(from: manager.lastRefreshDate),
                systemImage: "clock",
                tone: .subtle
            )

            Spacer(minLength: 4)

            GlisseSegmentedControl(
                selection: Binding(
                    get: { manager.settings.showRemainingPercent },
                    set: {
                        manager.settings.showRemainingPercent = $0
                        manager.saveSettings()
                    }
                ),
                options: [
                    GlisseOption(value: true, title: "Осталось"),
                    GlisseOption(value: false, title: "Потрачено")
                ]
            )
            .frame(width: 172)
            .scaleEffect(0.86, anchor: .trailing)
        }
        .padding(.top, 1)
    }
}
