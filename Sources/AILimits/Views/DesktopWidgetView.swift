import SwiftUI
import AILimitsCore

public struct DesktopWidgetView: View {
    @ObservedObject public var manager: UsageManager
    @State private var isHovering = false

    public init(manager: UsageManager) {
        self.manager = manager
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: manager.settings.compactWidget ? 8 : 12) {
            // Drag header — grab the ≡ / title area to move the widget
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)

                Text("AI Лимиты")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)

                if !manager.settings.compactWidget {
                    Text(manager.settings.showRemainingPercent ? "осталось" : "использовано")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                if isHovering || manager.isRefreshing {
                    HStack(spacing: 4) {
                        Button {
                            Task { await manager.refreshAll() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .semibold))
                                .rotationEffect(.degrees(manager.isRefreshing ? 360 : 0))
                        }
                        .buttonStyle(.plain)
                        .help("Обновить сейчас")

                        Button {
                            manager.settings.compactWidget.toggle()
                            manager.saveSettings()
                        } label: {
                            Image(systemName: manager.settings.compactWidget ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .help(manager.settings.compactWidget ? "Подробный вид" : "Компактный вид")

                        Button {
                            manager.settings.widgetLevel = manager.settings.widgetLevel == .desktopPinned ? .floatingAboveWindows : .desktopPinned
                            manager.saveSettings()
                        } label: {
                            Image(systemName: manager.settings.widgetLevel == .floatingAboveWindows ? "pin.fill" : "pin")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(manager.settings.widgetLevel == .floatingAboveWindows ? Color(hex: "#38BDF8") : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(manager.settings.widgetLevel == .floatingAboveWindows ? "Закрепить на рабочем столе" : "Поверх всех окон")

                        Button {
                            manager.onOpenSettings?()
                        } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .help("Настройки")
                    }
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
                }
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WindowDragHandle())
            .help("Перетащите за заголовок")

            if manager.enabledProviders.isEmpty {
                VStack(spacing: 6) {
                    Text("Нет активных провайдеров")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Button("Открыть настройки") {
                        manager.onOpenSettings?()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            } else {
                VStack(spacing: manager.settings.compactWidget ? 6 : 8) {
                    ForEach(manager.enabledProviders) { provider in
                        ProviderCardView(
                            config: provider,
                            snapshot: manager.snapshots[provider.id],
                            state: manager.states[provider.id] ?? .needsAuth,
                            showRemaining: manager.settings.showRemainingPercent,
                            compact: manager.settings.compactWidget,
                            onAuthenticate: { manager.onOpenWebAuth?(provider.id) },
                            onRefresh: { Task { await manager.refreshProvider(provider.id) } },
                            onOpenSettings: { manager.onOpenSettings?() }
                        )
                    }
                }
            }
        }
        .padding(manager.settings.compactWidget ? 10 : 12)
        .frame(width: manager.settings.compactWidget ? 268 : 318)
        .background(GlassBackground(cornerRadius: 18))
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }
}
