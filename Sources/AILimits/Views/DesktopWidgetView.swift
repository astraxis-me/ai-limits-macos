import SwiftUI
import AILimitsCore

public struct DesktopWidgetView: View {
    @ObservedObject public var manager: UsageManager
    @State private var isHovering = false

    public init(manager: UsageManager) {
        self.manager = manager
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Drag-anywhere header
            HStack(spacing: 8) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color(hex: "#0284C7"))

                Text("AI Лимиты")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.primary.opacity(0.92))

                if !manager.settings.compactWidget {
                    Text(manager.settings.showRemainingPercent ? "осталось" : "использовано")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.primary.opacity(0.45))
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
            .padding(.vertical, 2)
            .contentShape(Rectangle())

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
                VStack(spacing: 10) {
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
        .padding(15)
        .frame(width: manager.settings.compactWidget ? 282 : 318)
        .background(GlassBackground(cornerRadius: 22))
        .opacity(manager.settings.widgetOpacity)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }
}
