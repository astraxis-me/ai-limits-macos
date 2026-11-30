import SwiftUI
import AppKit
import AILimitsCore

public struct MenuBarPopoverView: View {
    @ObservedObject public var manager: UsageManager

    public init(manager: UsageManager) {
        self.manager = manager
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: "#38BDF8"))
                VStack(alignment: .leading, spacing: 1) {
                    Text("AI Лимиты")
                        .font(.system(size: 13, weight: .semibold))
                    Text(Formatting.relativeUpdatedString(from: manager.lastRefreshDate))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button {
                    Task { await manager.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(manager.isRefreshing ? 360 : 0))
                }
                .buttonStyle(.plain)
                .disabled(manager.isRefreshing)
                .help("Обновить")
            }
            .padding(.horizontal, 12)
            .padding(.top, 11)
            .padding(.bottom, 8)

            VStack(spacing: 6) {
                if manager.enabledProviders.isEmpty {
                    Text("Включите провайдера в настройках")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 10)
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
            .padding(.horizontal, 10)

            HStack(spacing: 10) {
                Button {
                    manager.settings.showDesktopWidget.toggle()
                    manager.saveSettings()
                } label: {
                    Label(
                        manager.settings.showDesktopWidget ? "Скрыть виджет" : "Виджет",
                        systemImage: manager.settings.showDesktopWidget ? "eye.slash" : "macwindow"
                    )
                    .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    Task { await AppUpdater.shared.checkForUpdates(interactive: true) }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .help("Проверить обновления")

                Button {
                    manager.onOpenSettings?()
                } label: {
                    Label("Настройки", systemImage: "gearshape")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .help("Выйти")
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .foregroundStyle(.secondary)
        }
        .frame(width: 292)
        .background(
            GlassBackground(cornerRadius: 16, style: .menuTray)
        )
    }
}
