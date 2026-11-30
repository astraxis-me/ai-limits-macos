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
            // Header
            HStack(spacing: 8) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: "#0284C7"))
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI Лимиты")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(white: 0.12))
                    Text("Обновлено: \(Formatting.relativeUpdatedString(from: manager.lastRefreshDate))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(white: 0.42))
                }
                Spacer()
                Button {
                    Task { await manager.refreshAll() }
                } label: {
                    HStack(spacing: 4) {
                        if manager.isRefreshing {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text("Обновить")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(manager.isRefreshing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            Divider()

            ScrollView {
                VStack(spacing: 11) {
                    if manager.enabledProviders.isEmpty {
                        Text("Включите хотя бы одного провайдера в настройках")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 20)
                    } else {
                        ForEach(manager.enabledProviders) { provider in
                            ProviderCardView(
                                config: provider,
                                snapshot: manager.snapshots[provider.id],
                                state: manager.states[provider.id] ?? .needsAuth,
                                showRemaining: manager.settings.showRemainingPercent,
                                compact: false,
                                onAuthenticate: { manager.onOpenWebAuth?(provider.id) },
                                onRefresh: { Task { await manager.refreshProvider(provider.id) } },
                                onOpenSettings: { manager.onOpenSettings?() }
                            )
                        }
                    }

                    // Show inactive built-in providers subtly so user can jump straight to settings
                    let plannedInactive = manager.settings.providers.filter { !$0.isEnabled }
                    if !plannedInactive.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text("В очереди: \(plannedInactive.map(\.name).joined(separator: ", "))")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button("Подключить") {
                                manager.onOpenSettings?()
                            }
                            .buttonStyle(.link)
                            .font(.system(size: 10.5))
                        }
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                    }
                }
                .padding(12)
            }
            .frame(maxHeight: 380)

            Divider()

            // Footer actions
            HStack(spacing: 8) {
                Button {
                    manager.settings.showDesktopWidget.toggle()
                    manager.saveSettings()
                } label: {
                    Label(
                        manager.settings.showDesktopWidget ? "Скрыть виджет" : "Показать виджет",
                        systemImage: manager.settings.showDesktopWidget ? "eye.slash" : "macwindow"
                    )
                    .font(.system(size: 11.5))
                }
                .buttonStyle(.borderless)

                Spacer()

                Button {
                    manager.onOpenSettings?()
                } label: {
                    Label("Настройки", systemImage: "gearshape")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.borderless)

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.borderless)
                .help("Выйти")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .foregroundStyle(Color(white: 0.25))
        }
        .frame(width: 348)
        .background(GlassBackground(cornerRadius: 16))
        .environment(\.colorScheme, .light)
    }
}
