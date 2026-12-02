import SwiftUI
import AppKit
import AILimitsCore

private enum SettingsTab: String, Hashable {
    case providers
    case widget
}

public struct SettingsView: View {
    @ObservedObject public var manager: UsageManager
    @ObservedObject private var updater = AppUpdater.shared
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var sidebarNamespace

    @State private var selectedTab: SettingsTab = .providers
    @State private var selectedProviderId: String? = "grok"
    @State private var dropTargetProviderId: String?
    @State private var showAddProviderSheet = false

    public init(manager: UsageManager) {
        self.manager = manager
    }

    public var body: some View {
        VStack(spacing: 0) {
            GlisseToolbar(
                title: "AI Лимиты",
                subtitle: "Настройки",
                selection: $selectedTab,
                tabs: [
                    GlisseOption(value: .providers, title: "Провайдеры", icon: "cpu"),
                    GlisseOption(value: .widget, title: "Виджет и меню-бар", icon: "macwindow")
                ]
            ) {
                Button {
                    manager.settings.showDesktopWidget.toggle()
                    manager.saveSettings()
                } label: {
                    Image(systemName: manager.settings.showDesktopWidget ? "macwindow" : "eye.slash")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(manager.settings.showDesktopWidget ? GlisseTokens.Status.fill(colorScheme) : .secondary)
                }
                .buttonStyle(.glisse(.icon, size: 26))
                .help(manager.settings.showDesktopWidget ? "Скрыть плавающий виджет" : "Показать плавающий виджет")

                Button {
                    Task { await manager.refreshAll() }
                } label: {
                    if manager.isRefreshing {
                        GlisseSpinner(size: 12, tint: GlisseTokens.Status.fill(colorScheme))
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.85))
                    }
                }
                .buttonStyle(.glisse(.icon, size: 26))
                .disabled(manager.isRefreshing)
                .help("Обновить все лимиты")
            }

            if let secretError = manager.lastSecretError, !secretError.isEmpty {
                secretErrorBanner(secretError)
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
            }

            Group {
                switch selectedTab {
                case .providers:
                    providersTab
                case .widget:
                    widgetTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 748, height: 556)
        .background(GlisseWindowSurface())
        .focusEffectDisabled()
        .sheet(isPresented: $showAddProviderSheet) {
            AddCustomProviderSheet(manager: manager)
        }
    }

    private func secretErrorBanner(_ message: String) -> some View {
        GlisseCard(cornerRadius: 11, accent: GlisseTokens.Status.warning) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(GlisseTokens.Status.warning)
                Text(message)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var providersTab: some View {
        HStack(spacing: 12) {
            GlisseSidebar {
                ForEach(Array(manager.settings.providers.enumerated()), id: \.element.id) { index, provider in
                    let isSelected = selectedProviderId == provider.id
                    let rowAccent = Color(hex: provider.accentHex)

                    GlisseSidebarRow(
                        id: provider.id,
                        title: provider.name,
                        subtitle: provider.kind.displayTypeName,
                        accent: rowAccent,
                        isSelected: isSelected,
                        isDropTarget: dropTargetProviderId == provider.id,
                        selectionNamespace: sidebarNamespace,
                        onSelect: {
                            selectedProviderId = provider.id
                        },
                        leading: {
                            ProviderLogoView(config: provider, size: 16)
                        },
                        trailing: {
                            GlisseSwitch(
                                isOn: Binding(
                                    get: { provider.isEnabled },
                                    set: { manager.toggleProvider(provider.id, enabled: $0) }
                                ),
                                size: .mini,
                                accent: rowAccent
                            )
                        }
                    )
                    .draggable(provider.id)
                    .dropDestination(for: String.self) { items, _ in
                        dropTargetProviderId = nil
                        guard let draggedId = items.first,
                              let fromIndex = manager.settings.providers.firstIndex(where: { $0.id == draggedId }),
                              let toIndex = manager.settings.providers.firstIndex(where: { $0.id == provider.id }),
                              fromIndex != toIndex else {
                            return false
                        }
                        withAnimation(GlisseTokens.Motion.layoutSpring) {
                            let targetOffset = fromIndex < toIndex ? toIndex + 1 : toIndex
                            manager.moveProviders(from: IndexSet(integer: fromIndex), to: targetOffset)
                        }
                        return true
                    } isTargeted: { targeted in
                        dropTargetProviderId = targeted ? provider.id : (dropTargetProviderId == provider.id ? nil : dropTargetProviderId)
                    }
                    .contextMenu {
                        if index > 0 {
                            Button("Переместить выше") {
                                withAnimation(GlisseTokens.Motion.layoutSpring) {
                                    manager.moveProviders(from: IndexSet(integer: index), to: index - 1)
                                }
                            }
                        }
                        if index < manager.settings.providers.count - 1 {
                            Button("Переместить ниже") {
                                withAnimation(GlisseTokens.Motion.layoutSpring) {
                                    manager.moveProviders(from: IndexSet(integer: index), to: index + 2)
                                }
                            }
                        }
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        showAddProviderSheet = true
                    } label: {
                        Label("Добавить свой", systemImage: "plus")
                    }
                    .buttonStyle(.glisse(.glass))

                    Text("Перетащите строки ⋮⋮ чтобы поменять порядок в виджете и трее.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: 258)

            // Detail pane inside floating glass card area
            ScrollView {
                if let selectedId = selectedProviderId,
                   let provider = manager.settings.providers.first(where: { $0.id == selectedId }) {
                    GlisseCard(cornerRadius: 15, accent: Color(hex: provider.accentHex)) {
                        ProviderDetailPane(manager: manager, provider: provider)
                            .padding(18)
                    }
                } else {
                    GlisseCard(cornerRadius: 15) {
                        VStack(spacing: 8) {
                            Text("Выберите провайдера слева")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 240)
                        .padding(40)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 14)
    }

    private var widgetTab: some View {
        let palette = GlisseTokens.Palette(colorScheme)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GlisseCard(cornerRadius: 15) {
                    VStack(alignment: .leading, spacing: 13) {
                        sectionHeader("Виджет на рабочем столе", systemImage: "macwindow")

                        HStack {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text("Показывать плавающий виджет")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("Отображает карточки лимитов прямо на рабочем столе.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            GlisseSwitch(
                                isOn: Binding(
                                    get: { manager.settings.showDesktopWidget },
                                    set: {
                                        manager.settings.showDesktopWidget = $0
                                        manager.saveSettings()
                                    }
                                )
                            )
                        }

                        Rectangle().fill(palette.dividerColor).frame(height: 0.75)

                        HStack(spacing: 12) {
                            Text("Слой отображения")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            GlisseSegmentedControl(
                                selection: Binding(
                                    get: { manager.settings.widgetLevel },
                                    set: {
                                        manager.settings.widgetLevel = $0
                                        manager.saveSettings()
                                    }
                                ),
                                options: WidgetLevelMode.allCases.map {
                                    GlisseOption(value: $0, title: $0.title)
                                }
                            )
                            .frame(width: 332)
                        }

                        Rectangle().fill(palette.dividerColor).frame(height: 0.75)

                        GlisseCheckbox(
                            "Компактный режим виджета",
                            subtitle: "Уменьшает отступы и скрывает нижнюю строку с источником.",
                            isOn: Binding(
                                get: { manager.settings.compactWidget },
                                set: {
                                    manager.settings.compactWidget = $0
                                    manager.saveSettings()
                                }
                            )
                        )

                        Rectangle().fill(palette.dividerColor).frame(height: 0.75)

                        HStack(spacing: 12) {
                            Text("Показывать проценты")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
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
                            .frame(width: 268)
                        }

                        Rectangle().fill(palette.dividerColor).frame(height: 0.75)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 12) {
                                Text("Прозрачность")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .frame(width: 110, alignment: .leading)
                                GlisseSlider(
                                    value: Binding(
                                        get: { manager.settings.widgetOpacity },
                                        set: {
                                            manager.settings.widgetOpacity = $0
                                            manager.saveSettings()
                                        }
                                    ),
                                    in: 0.40...1.0,
                                    step: 0.01,
                                    valueLabel: { "\(Int(($0 * 100).rounded()))%" }
                                )
                            }
                            Text("Действует на панель в трее и на плавающий виджет на рабочем столе.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(15)
                }

                GlisseCard(cornerRadius: 15) {
                    VStack(alignment: .leading, spacing: 13) {
                        sectionHeader("Меню-бар и автообновление", systemImage: "menubar.rectangle")

                        HStack(spacing: 12) {
                            Text("Вид в строке меню")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            GlisseSegmentedControl(
                                selection: Binding(
                                    get: { manager.settings.menuBarDisplayMode },
                                    set: {
                                        manager.settings.menuBarDisplayMode = $0
                                        manager.saveSettings()
                                    }
                                ),
                                options: MenuBarDisplayMode.allCases.map {
                                    GlisseOption(value: $0, title: $0.shortToolbarTitle)
                                }
                            )
                            .frame(width: 344)
                        }

                        Rectangle().fill(palette.dividerColor).frame(height: 0.75)

                        HStack(spacing: 12) {
                            Text("Провайдер в трее")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            GlisseSearchCombobox(
                                selection: Binding(
                                    get: { manager.settings.menuBarProviderId ?? "" },
                                    set: {
                                        manager.settings.menuBarProviderId = $0.isEmpty ? nil : $0
                                        manager.saveSettings()
                                    }
                                ),
                                options: trayProviderOptions,
                                placeholder: "Первый активный",
                                searchPlaceholder: "Поиск провайдера..."
                            )
                            .frame(width: 248)
                        }

                        Rectangle().fill(palette.dividerColor).frame(height: 0.75)

                        HStack(spacing: 12) {
                            Text("Какой % в трее")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            GlisseSelect(
                                selection: Binding(
                                    get: { manager.settings.menuBarMetric },
                                    set: {
                                        manager.settings.menuBarMetric = $0
                                        manager.saveSettings()
                                    }
                                ),
                                options: MenuBarMetric.allCases.map {
                                    GlisseOption(value: $0, title: $0.title)
                                },
                                minPopoverWidth: 230
                            )
                            .frame(width: 248)
                            .disabled(manager.settings.menuBarDisplayMode != .iconAndPercent)
                        }

                        Rectangle().fill(palette.dividerColor).frame(height: 0.75)

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text("Автообновление")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("Интервал фонового опроса провайдеров.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            GlisseStepper(
                                value: Binding(
                                    get: { max(1, min(60, manager.settings.refreshIntervalSeconds / 60)) },
                                    set: { minutes in
                                        manager.settings.refreshIntervalSeconds = max(1, min(60, minutes)) * 60
                                        manager.saveSettings()
                                    }
                                ),
                                in: 1...60,
                                step: 1,
                                formatValue: { "\($0) мин" }
                            )
                        }

                        Rectangle().fill(palette.dividerColor).frame(height: 0.75)

                        if manager.isLaunchAtLoginAvailable {
                            GlisseCheckbox(
                                "Запускать при входе в macOS",
                                subtitle: "Автоматически открывает AI Лимиты после перезагрузки.",
                                isOn: Binding(
                                    get: { manager.isLaunchAtLoginEnabled },
                                    set: { manager.setLaunchAtLogin($0) }
                                )
                            )
                        } else {
                            HStack {
                                Text("Автозапуск при входе")
                                    .font(.system(size: 12.5, weight: .medium))
                                Spacer()
                                GlisseBadge("Доступен из AI Limits.app", tone: .subtle)
                            }
                        }
                    }
                    .padding(15)
                }

                GlisseCard(cornerRadius: 15) {
                    VStack(alignment: .leading, spacing: 11) {
                        sectionHeader("Версия приложения", systemImage: "arrow.triangle.2.circlepath")

                        HStack {
                            Text("Текущая версия")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            GlisseBadge("v\(AppVersion.current)", tone: .tinted(GlisseTokens.Status.fill(colorScheme)))
                        }

                        if updater.isChecking || updater.isInstalling {
                            GlisseLinearProgress(value: nil, height: 6, accent: GlisseTokens.Status.fill(colorScheme))
                        }

                        HStack(spacing: 10) {
                            Button {
                                Task { await updater.checkForUpdates(interactive: true) }
                            } label: {
                                if updater.isChecking || updater.isInstalling {
                                    HStack(spacing: 7) {
                                        GlisseSpinner(size: 13, tint: .white)
                                        Text(updater.isInstalling ? "Установка..." : "Проверка...")
                                    }
                                } else {
                                    Label("Проверить обновления", systemImage: "arrow.triangle.2.circlepath")
                                }
                            }
                            .buttonStyle(.glisse(.prominent(accent: GlisseTokens.Status.fill(colorScheme))))
                            .disabled(updater.isChecking || updater.isInstalling)

                            if let msg = updater.lastMessage {
                                Text(msg)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Text("Обновления ставятся автоматически в /Applications с GitHub Releases.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(15)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 16)
        }
    }

    private var trayProviderOptions: [GlisseOption<String>] {
        var list = [
            GlisseOption(value: "", title: "Первый активный", subtitle: "Автовыбор по порядку", icon: "sparkles")
        ]
        for provider in manager.settings.providers where provider.isEnabled {
            list.append(
                GlisseOption(
                    value: provider.id,
                    title: provider.name,
                    subtitle: provider.kind.displayTypeName,
                    swatch: Color(hex: provider.accentHex)
                )
            )
        }
        return list
    }

    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GlisseTokens.Status.fill(colorScheme))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
        }
    }
}

private extension MenuBarDisplayMode {
    var shortToolbarTitle: String {
        switch self {
        case .iconAndPercent: return "Иконка + %"
        case .compactDual: return "5ч / Нед"
        case .iconOnly: return "Только иконка"
        }
    }
}

private struct ProviderDetailPane: View {
    @ObservedObject var manager: UsageManager
    let provider: ProviderConfig

    @Environment(\.colorScheme) private var colorScheme
    @State private var manualCookieInput: String = ""
    @State private var customSecretInput: String = ""
    @State private var grokSyncMessage: String?
    @State private var grokSyncSuccess: Bool = false
    @State private var grokAdvancedExpanded: Bool = false
    @State private var chatgptAuthMessage: String?
    @State private var chatgptAuthSuccess: Bool = false
    @State private var geminiAuthMessage: String?
    @State private var geminiAuthSuccess: Bool = false
    @State private var claudeAuthMessage: String?
    @State private var claudeAuthSuccess: Bool = false
    @State private var claudeCookieInput: String = ""
    @State private var claudeAdvancedExpanded: Bool = false
    @State private var zcodeKeyInput: String = ""
    @State private var zcodeAuthMessage: String?
    @State private var zcodeAuthSuccess: Bool = false

    private var accent: Color {
        Color(hex: provider.accentHex)
    }

    var body: some View {
        let palette = GlisseTokens.Palette(colorScheme)

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(accent.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(accent.opacity(0.28), lineWidth: 0.75)
                        )
                    ProviderLogoView(config: provider, size: 20)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.name)
                        .font(.system(size: 16, weight: .bold))
                    Text(provider.kind.displayTypeName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    Task { await manager.refreshProvider(provider.id) }
                } label: {
                    Label("Проверить сейчас", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.glisse(.prominent(accent: accent)))
            }

            Rectangle().fill(palette.dividerColor).frame(height: 0.75)

            switch provider.kind {
            case .grok:
                grokSection
            case .chatgpt:
                chatgptSection
            case .geminiAntigravity:
                geminiSection
            case .claude:
                claudeSection
            case .zcode:
                zcodeSection
            case .customHTTP:
                customHTTPSection
            case .customScript:
                customScriptSection
            }

            if provider.kind == .customHTTP || provider.kind == .customScript {
                Rectangle().fill(palette.dividerColor).frame(height: 0.75)
                HStack {
                    Spacer()
                    Button(role: .destructive) {
                        manager.deleteProvider(provider.id)
                    } label: {
                        Label("Удалить провайдера", systemImage: "trash")
                            .foregroundStyle(GlisseTokens.Status.destructive(colorScheme))
                    }
                    .buttonStyle(.glisse(.glass))
                }
            }
        }
        .onAppear {
            manualCookieInput = manager.configStore.secret(for: provider.id) ?? ""
            customSecretInput = manager.configStore.secret(for: provider.id) ?? ""
            claudeCookieInput = manager.configStore.secret(for: provider.id) ?? ""
            zcodeKeyInput = manager.configStore.secret(for: provider.id) ?? ""
        }
        .onChange(of: provider.id) { _, newId in
            manualCookieInput = manager.configStore.secret(for: newId) ?? ""
            customSecretInput = manager.configStore.secret(for: newId) ?? ""
            claudeCookieInput = manager.configStore.secret(for: newId) ?? ""
            zcodeKeyInput = manager.configStore.secret(for: newId) ?? ""
        }
    }

    private var grokSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            GlisseCard(cornerRadius: 12, accent: accent) {
                VStack(alignment: .leading, spacing: 6) {
                    let hasOAuth = manager.hasGrokOAuthTokens
                    HStack(spacing: 7) {
                        Image(systemName: hasOAuth ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(hasOAuth ? GlisseTokens.Status.healthy : .secondary)
                        if hasOAuth {
                            let emailSuffix = manager.grokOAuthEmail.map { " (\($0))" } ?? ""
                            Text("Grok OAuth подключён\(emailSuffix)")
                                .font(.system(size: 12, weight: .medium))
                        } else {
                            Text("Grok OAuth не авторизован")
                                .font(.system(size: 12, weight: .medium))
                        }
                    }

                    let hasCLI = GrokCLISource.loadIdentity() != nil && GrokCLISource.findGrokExecutable() != nil
                    if hasCLI {
                        HStack(spacing: 7) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(GlisseTokens.Status.healthy)
                            Text("Найден локальный ~/.grok/auth.json")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                Button {
                    manager.onOpenWebAuth?(provider.id)
                } label: {
                    Label("Войти в браузере", systemImage: "safari")
                }
                .buttonStyle(.glisse(.prominent(accent: accent)))

                Button {
                    Task {
                        await manager.clearGrokSession()
                        grokSyncSuccess = false
                        grokSyncMessage = "Сессия Grok сброшена."
                    }
                } label: {
                    Text("Выйти")
                }
                .buttonStyle(.glisse(.glass))
            }

            if let grokSyncMessage {
                feedbackRow(grokSyncMessage, success: grokSyncSuccess)
            }

            Text("Основной вход — OAuth в браузере по умолчанию (`auth.x.ai`). Лимиты 5ч и неделя.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            GlisseDisclosure("Дополнительно", systemImage: "slider.horizontal.3", isExpanded: $grokAdvancedExpanded) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 10) {
                        Text("Источник данных")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        GlisseSelect(
                            selection: Binding(
                                get: { provider.grokAuthMode ?? .webSession },
                                set: { newMode in
                                    var updated = provider
                                    updated.grokAuthMode = newMode
                                    manager.updateProvider(updated)
                                }
                            ),
                            options: GrokAuthMode.allCases.map {
                                GlisseOption(value: $0, title: $0.title)
                            },
                            accent: accent,
                            minPopoverWidth: 250
                        )
                        .frame(width: 240)
                    }

                    Text("Резервный Cookie или Copy as cURL (если удобнее вставить вручную):")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        GlisseSecureInput(
                            "sso=...; sso-rw=... или curl ...",
                            text: $manualCookieInput,
                            systemImage: "key.fill",
                            accent: accent
                        )
                        Button("Сохранить") {
                            Task {
                                if let err = await manager.applyManualGrokCookieInput(manualCookieInput) {
                                    grokSyncSuccess = false
                                    grokSyncMessage = err
                                } else {
                                    grokSyncSuccess = true
                                    grokSyncMessage = "Cookie сохранён, лимиты обновлены."
                                }
                            }
                        }
                        .buttonStyle(.glisse(.glass))
                    }
                }
            }
        }
    }

    private var chatgptSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            GlisseCard(cornerRadius: 12, accent: accent) {
                VStack(alignment: .leading, spacing: 6) {
                    let hasOAuth = manager.hasChatGPTOAuthTokens
                    HStack(spacing: 7) {
                        Image(systemName: hasOAuth ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(hasOAuth ? GlisseTokens.Status.healthy : .secondary)
                        if hasOAuth {
                            let emailSuffix = manager.chatgptOAuthEmail.map { " (\($0))" } ?? ""
                            Text("ChatGPT OAuth подключён\(emailSuffix)")
                                .font(.system(size: 12, weight: .medium))
                        } else {
                            Text("ChatGPT OAuth не авторизован")
                                .font(.system(size: 12, weight: .medium))
                        }
                    }

                    if manager.hasCodexCLIAuthOnDisk {
                        HStack(spacing: 7) {
                            Image(systemName: "doc.text.fill")
                                .foregroundStyle(accent)
                            Text("Найден ~/.codex/auth.json на диске")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                Button {
                    manager.onOpenWebAuth?(provider.id)
                } label: {
                    Label("Войти в браузере", systemImage: "safari")
                }
                .buttonStyle(.glisse(.prominent(accent: accent)))

                if manager.hasCodexCLIAuthOnDisk {
                    Button {
                        Task {
                            if let err = await manager.importChatGPTFromCodexCLI() {
                                chatgptAuthSuccess = false
                                chatgptAuthMessage = err
                            } else {
                                chatgptAuthSuccess = true
                                chatgptAuthMessage = "Токен импортирован из Codex CLI, лимиты обновлены."
                            }
                        }
                    } label: {
                        Label("Импортировать из Codex CLI", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.glisse(.glass))
                }

                Button {
                    Task {
                        await manager.clearChatGPTSession()
                        chatgptAuthSuccess = true
                        chatgptAuthMessage = "Сессия ChatGPT сброшена."
                    }
                } label: {
                    Text("Выйти")
                }
                .buttonStyle(.glisse(.glass))
            }

            if let chatgptAuthMessage {
                feedbackRow(chatgptAuthMessage, success: chatgptAuthSuccess)
            }

            Text("Лимиты 5ч и неделя через Codex OAuth (`wham/usage`), совместимо с входом Codex CLI.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var geminiSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            GlisseCard(cornerRadius: 12, accent: accent) {
                VStack(alignment: .leading, spacing: 6) {
                    let hasOAuth = manager.hasGeminiOAuthTokens
                    HStack(spacing: 7) {
                        Image(systemName: hasOAuth ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(hasOAuth ? GlisseTokens.Status.healthy : .secondary)
                        if hasOAuth {
                            let emailSuffix = manager.geminiOAuthEmail.map { " (\($0))" } ?? ""
                            Text("Google / Antigravity OAuth подключён\(emailSuffix)")
                                .font(.system(size: 12, weight: .medium))
                        } else {
                            Text("Google / Antigravity OAuth не авторизован")
                                .font(.system(size: 12, weight: .medium))
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                Button {
                    manager.onOpenWebAuth?(provider.id)
                } label: {
                    Label("Войти в браузере", systemImage: "safari")
                }
                .buttonStyle(.glisse(.prominent(accent: accent)))

                Button {
                    Task {
                        await manager.clearGeminiSession()
                        geminiAuthSuccess = true
                        geminiAuthMessage = "Сессия Gemini / Antigravity сброшена."
                    }
                } label: {
                    Text("Выйти")
                }
                .buttonStyle(.glisse(.glass))
            }

            if let geminiAuthMessage {
                feedbackRow(geminiAuthMessage, success: geminiAuthSuccess)
            }

            Text("Лимиты Gemini Models (5ч + неделя) через Antigravity Cloud Code (`retrieveUserQuotaSummary`).")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var claudeSection: some View {
        let hasOAuth = manager.hasClaudeOAuthTokens
        let hasCookie = !(manager.configStore.secret(for: provider.id)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty ?? true)
        let hasAny = hasOAuth || hasCookie

        return VStack(alignment: .leading, spacing: 12) {
            GlisseCard(cornerRadius: 12, accent: accent) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: hasAny ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(hasAny ? GlisseTokens.Status.healthy : .secondary)
                        if hasOAuth {
                            let emailSuffix = manager.claudeOAuthEmail.map { " (\($0))" } ?? ""
                            Text("Claude подключён через OAuth\(emailSuffix)")
                                .font(.system(size: 12, weight: .medium))
                        } else if hasCookie {
                            Text("Claude подключён через Cookie (claude.ai)")
                                .font(.system(size: 12, weight: .medium))
                        } else {
                            Text("Claude не подключён")
                                .font(.system(size: 12, weight: .medium))
                        }
                    }

                    if manager.hasClaudeCodeAuthOnDisk {
                        HStack(spacing: 7) {
                            Image(systemName: "doc.text.fill")
                                .foregroundStyle(accent)
                            Text("Найдены credentials Claude Code (~/.claude/.credentials.json)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                Button {
                    manager.onOpenWebAuth?(provider.id)
                } label: {
                    Label("Войти в браузере", systemImage: "safari")
                }
                .buttonStyle(.glisse(.prominent(accent: accent)))

                if manager.hasClaudeCodeAuthOnDisk {
                    Button {
                        Task {
                            if let err = await manager.importClaudeFromClaudeCode() {
                                claudeAuthSuccess = false
                                claudeAuthMessage = err
                            } else {
                                claudeAuthSuccess = true
                                claudeAuthMessage = "Токен импортирован из Claude Code, лимиты обновлены."
                            }
                        }
                    } label: {
                        Label("Из Claude Code", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.glisse(.glass))
                }

                Button {
                    Task {
                        claudeCookieInput = ""
                        await manager.clearClaudeSession()
                        claudeAuthSuccess = true
                        claudeAuthMessage = "Сессия Claude сброшена."
                    }
                } label: {
                    Text("Выйти")
                }
                .buttonStyle(.glisse(.glass))
                .disabled(!hasAny)
            }

            if let claudeAuthMessage {
                feedbackRow(claudeAuthMessage, success: claudeAuthSuccess)
            }

            Text("Нажмите «Войти в браузере» — откроется ваш браузер по умолчанию (работают Passkey / Touch ID / Google), после подтверждения лимиты подхватятся автоматически.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            GlisseDisclosure("Дополнительно", isExpanded: $claudeAdvancedExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        Task {
                            let feedback = await manager.importClaudeSessionFromKeychainFreeBrowsers()
                            switch feedback {
                            case .success(let browserName):
                                claudeAuthSuccess = true
                                claudeAuthMessage = "Сессия claude.ai импортирована из \(browserName), лимиты обновлены."
                            case .needsFullDiskAccess(let browserName):
                                claudeAuthSuccess = false
                                claudeAuthMessage = "Для чтения cookies \(browserName) нужен «Полный доступ к диску» в Системных настройках."
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                    NSWorkspace.shared.open(url)
                                }
                            case .keychainDenied(let browserName):
                                claudeAuthSuccess = false
                                claudeAuthMessage = "Доступ к связке ключей для \(browserName) не используется."
                            case .error(let msg):
                                claudeAuthSuccess = false
                                claudeAuthMessage = msg
                            }
                        }
                    } label: {
                        Label("Импортировать из Safari / Firefox", systemImage: "arrow.down.doc")
                    }
                    .buttonStyle(.glisse(.glass))

                    HStack(spacing: 8) {
                        GlisseSecureInput(
                            "sessionKey=..., sk-ant-sid... или Copy as cURL",
                            text: $claudeCookieInput,
                            systemImage: "key.fill",
                            accent: accent
                        )

                        Button {
                            if let clip = NSPasteboard.general.string(forType: .string) {
                                claudeCookieInput = clip
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                        }
                        .buttonStyle(.glisse(.glass))
                        .help("Вставить из буфера обмена")
                    }

                    Button {
                        Task {
                            if let err = await manager.applyClaudeWebCookieInput(claudeCookieInput) {
                                claudeAuthSuccess = false
                                claudeAuthMessage = err
                            } else {
                                claudeAuthSuccess = true
                                claudeAuthMessage = "Сессия claude.ai сохранена, лимиты обновлены."
                            }
                        }
                    } label: {
                        Label("Сохранить Cookie", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(.glisse(.glass))
                }
            }
        }
    }

    private var zcodeSection: some View {
        let hasKey = !(manager.configStore.secret(for: provider.id)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty ?? true)
        let region = provider.zcodeRegion ?? .global

        return VStack(alignment: .leading, spacing: 12) {
            GlisseCard(cornerRadius: 12, accent: accent) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: hasKey ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(hasKey ? GlisseTokens.Status.healthy : .secondary)
                        Text(hasKey ? "API-ключ Z.ai / ZCode сохранён" : "API-ключ Z.ai / ZCode не указан")
                            .font(.system(size: 12, weight: .medium))
                    }
                    Text("Регион: \(region.title)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 10) {
                Text("Платформа")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                GlisseSelect(
                    selection: Binding(
                        get: { provider.zcodeRegion ?? .global },
                        set: { newRegion in
                            var updated = provider
                            updated.zcodeRegion = newRegion
                            manager.updateProvider(updated)
                        }
                    ),
                    options: ZCodeRegion.allCases.map {
                        GlisseOption(value: $0, title: $0.title)
                    },
                    accent: accent,
                    minPopoverWidth: 210
                )
                .frame(width: 210)
            }

            HStack(spacing: 8) {
                GlisseSecureInput(
                    "API-ключ Z.ai / GLM Coding Plan",
                    text: $zcodeKeyInput,
                    systemImage: "key.fill",
                    accent: accent
                )

                Button {
                    if let clip = NSPasteboard.general.string(forType: .string)?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                       !clip.isEmpty {
                        zcodeKeyInput = clip
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.glisse(.icon, size: 30))
                .help("Вставить из буфера обмена")

                Button("Сохранить") {
                    Task {
                        if let err = await manager.applyZCodeAPIKey(zcodeKeyInput, providerId: provider.id) {
                            zcodeAuthSuccess = false
                            zcodeAuthMessage = err
                        } else {
                            zcodeAuthSuccess = true
                            zcodeAuthMessage = "Ключ сохранён, лимиты ZCode обновлены."
                        }
                    }
                }
                .buttonStyle(.glisse(.prominent(accent: accent)))
                .disabled(zcodeKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack(spacing: 8) {
                Button {
                    let urlString = region == .china
                        ? "https://bigmodel.cn/usercenter/proj-mgmt/apikeys"
                        : "https://z.ai/manage-apikey/apikey-list"
                    if let url = URL(string: urlString) {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("Открыть ключи \(region == .china ? "bigmodel.cn" : "z.ai")", systemImage: "safari")
                }
                .buttonStyle(.glisse(.glass))

                if hasKey {
                    Button {
                        Task {
                            await manager.clearZCodeSession(providerId: provider.id)
                            zcodeKeyInput = ""
                            zcodeAuthSuccess = true
                            zcodeAuthMessage = "Ключ ZCode удалён."
                        }
                    } label: {
                        Text("Выйти")
                    }
                    .buttonStyle(.glisse(.glass))
                }
            }

            if let zcodeAuthMessage {
                feedbackRow(zcodeAuthMessage, success: zcodeAuthSuccess)
            }

            Text("Лимиты GLM Coding Plan (5ч окно и квота MCP/Search) через `/api/monitor/usage/quota/limit`.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var customHTTPSection: some View {
        let http = provider.customHTTP ?? CustomHTTPConfig()
        return GlisseCard(cornerRadius: 12, accent: accent) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    GlisseSelect(
                        selection: Binding(
                            get: { http.method.isEmpty ? "GET" : http.method },
                            set: { val in
                                var updated = provider
                                var cfg = updated.customHTTP ?? CustomHTTPConfig()
                                cfg.method = val
                                updated.customHTTP = cfg
                                manager.updateProvider(updated)
                            }
                        ),
                        options: [
                            GlisseOption(value: "GET", title: "GET"),
                            GlisseOption(value: "POST", title: "POST")
                        ],
                        accent: accent,
                        minPopoverWidth: 110
                    )
                    .frame(width: 96)

                    GlisseInput(
                        "https://api.example.com/usage",
                        text: Binding(
                            get: { http.url },
                            set: { val in
                                var updated = provider
                                var cfg = updated.customHTTP ?? CustomHTTPConfig()
                                cfg.url = val
                                updated.customHTTP = cfg
                                manager.updateProvider(updated)
                            }
                        ),
                        systemImage: "link",
                        monospaced: true,
                        accent: accent
                    )
                }

                HStack(spacing: 8) {
                    GlisseInput(
                        "JSONPath 5ч (%)",
                        text: Binding(
                            get: { http.fiveHourUsedPath ?? "" },
                            set: { val in
                                var updated = provider
                                var cfg = updated.customHTTP ?? CustomHTTPConfig()
                                cfg.fiveHourUsedPath = val.isEmpty ? nil : val
                                updated.customHTTP = cfg
                                manager.updateProvider(updated)
                            }
                        ),
                        monospaced: true,
                        accent: accent
                    )

                    GlisseInput(
                        "JSONPath Неделя (%)",
                        text: Binding(
                            get: { http.weeklyUsedPath ?? "" },
                            set: { val in
                                var updated = provider
                                var cfg = updated.customHTTP ?? CustomHTTPConfig()
                                cfg.weeklyUsedPath = val.isEmpty ? nil : val
                                updated.customHTTP = cfg
                                manager.updateProvider(updated)
                            }
                        ),
                        monospaced: true,
                        accent: accent
                    )
                }

                GlisseCombobox(
                    text: Binding(
                        get: { http.secretHeaderName ?? "Authorization" },
                        set: { val in
                            var updated = provider
                            var cfg = updated.customHTTP ?? CustomHTTPConfig()
                            cfg.secretHeaderName = val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : val
                            updated.customHTTP = cfg
                            manager.updateProvider(updated)
                        }
                    ),
                    options: Self.headerPresetOptions,
                    placeholder: "Заголовок (Authorization / Cookie)",
                    systemImage: "tag",
                    accent: accent
                )

                HStack(spacing: 8) {
                    GlisseSecureInput(
                        "Секретный токен или Cookie",
                        text: $customSecretInput,
                        systemImage: "key.fill",
                        accent: accent
                    )
                    Button("Сохранить") {
                        let err = manager.configStore.setSecret(customSecretInput, for: provider.id)
                        manager.lastSecretError = err?.localizedDescription
                    }
                    .buttonStyle(.glisse(.glass))
                }
            }
            .padding(13)
        }
    }

    private var customScriptSection: some View {
        let script = provider.customScript ?? CustomScriptConfig()
        return GlisseCard(cornerRadius: 12, accent: accent) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Shell-команда (должна вывести JSON в stdout):")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)

                GlisseInput(
                    "python3 ~/scripts/check_limits.py",
                    text: Binding(
                        get: { script.command },
                        set: { val in
                            var updated = provider
                            updated.customScript = CustomScriptConfig(command: val, timeoutSeconds: script.timeoutSeconds)
                            manager.updateProvider(updated)
                        }
                    ),
                    systemImage: "terminal",
                    monospaced: true,
                    accent: accent
                )

                HStack {
                    Text("Таймаут выполнения")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    GlisseStepper(
                        value: Binding(
                            get: { script.timeoutSeconds },
                            set: { val in
                                var updated = provider
                                updated.customScript = CustomScriptConfig(command: script.command, timeoutSeconds: val)
                                manager.updateProvider(updated)
                            }
                        ),
                        in: 5...120,
                        step: 5,
                        unitSuffix: "сек"
                    )
                }
            }
            .padding(13)
        }
    }

    private static let headerPresetOptions: [GlisseOption<String>] = [
        GlisseOption(value: "Authorization", title: "Authorization", icon: "lock.shield"),
        GlisseOption(value: "Cookie", title: "Cookie", icon: "person.badge.key"),
        GlisseOption(value: "X-API-Key", title: "X-API-Key", icon: "key"),
        GlisseOption(value: "X-Auth-Token", title: "X-Auth-Token", icon: "key.horizontal")
    ]

    private func feedbackRow(_ text: String, success: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(success ? GlisseTokens.Status.healthy : GlisseTokens.Status.warning)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(success ? GlisseTokens.Status.healthy : GlisseTokens.Status.warning)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct AddCustomProviderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var manager: UsageManager

    @State private var name: String = ""
    @State private var mode: Int = 0 // 0 = HTTP JSON, 1 = Script
    @State private var accentHex: String = "#F59E0B"

    // HTTP fields
    @State private var url: String = "https://"
    @State private var method: String = "GET"
    @State private var secretHeaderName: String = "Authorization"
    @State private var secretValue: String = ""
    @State private var fiveHourUsedPath: String = "fiveHour.usedPercent"
    @State private var fiveHourResetPath: String = "fiveHour.resetsAt"
    @State private var weeklyUsedPath: String = "weekly.usedPercent"
    @State private var weeklyResetPath: String = "weekly.resetsAt"
    @State private var planPath: String = "plan"

    // Script fields
    @State private var scriptCommand: String = ""
    @State private var scriptTimeoutSeconds: Int = 15

    @State private var isTesting: Bool = false
    @State private var testStatus: String?

    private static let colorOptions: [GlisseOption<String>] = [
        GlisseOption(value: "#38BDF8", title: "Голубой", swatch: Color(hex: "#38BDF8")),
        GlisseOption(value: "#10B981", title: "Изумрудный", swatch: Color(hex: "#10B981")),
        GlisseOption(value: "#F59E0B", title: "Янтарный", swatch: Color(hex: "#F59E0B")),
        GlisseOption(value: "#A855F7", title: "Фиолетовый", swatch: Color(hex: "#A855F7")),
        GlisseOption(value: "#EC4899", title: "Розовый", swatch: Color(hex: "#EC4899"))
    ]

    private static let headerOptions: [GlisseOption<String>] = [
        GlisseOption(value: "Authorization", title: "Authorization", icon: "lock.shield"),
        GlisseOption(value: "Cookie", title: "Cookie", icon: "person.badge.key"),
        GlisseOption(value: "X-API-Key", title: "X-API-Key", icon: "key"),
        GlisseOption(value: "X-Auth-Token", title: "X-Auth-Token", icon: "key.horizontal")
    ]

    var body: some View {
        let accent = Color(hex: accentHex)

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(accent)
                Text("Добавить свой подписочный ИИ-агент")
                    .font(.system(size: 16, weight: .bold))
            }

            GlisseSegmentedControl(
                selection: $mode,
                options: [
                    GlisseOption(value: 0, title: "HTTP JSON API", icon: "network"),
                    GlisseOption(value: 1, title: "Свой скрипт / CLI", icon: "terminal")
                ],
                accent: accent
            )

            GlisseCard(cornerRadius: 13, accent: accent) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        GlisseInput(
                            "Название (например: Cursor, Perplexity)",
                            text: $name,
                            systemImage: "sparkles",
                            accent: accent
                        )
                        GlisseSelect(
                            selection: $accentHex,
                            options: Self.colorOptions,
                            accent: accent,
                            minPopoverWidth: 165
                        )
                        .frame(width: 148)
                    }

                    if mode == 0 {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                GlisseSelect(
                                    selection: $method,
                                    options: [
                                        GlisseOption(value: "GET", title: "GET"),
                                        GlisseOption(value: "POST", title: "POST")
                                    ],
                                    accent: accent,
                                    minPopoverWidth: 105
                                )
                                .frame(width: 96)

                                GlisseInput("URL эндпоинта", text: $url, systemImage: "link", monospaced: true, accent: accent)
                            }
                            HStack(spacing: 8) {
                                GlisseCombobox(
                                    text: $secretHeaderName,
                                    options: Self.headerOptions,
                                    placeholder: "Заголовок (Authorization / Cookie)",
                                    systemImage: "tag",
                                    accent: accent
                                )
                                .frame(width: 224)

                                GlisseSecureInput(
                                    "Токен или Cookie",
                                    text: $secretValue,
                                    systemImage: "key.fill",
                                    accent: accent
                                )
                            }
                            HStack(spacing: 8) {
                                GlisseInput("JSONPath 5ч (used%)", text: $fiveHourUsedPath, monospaced: true, accent: accent)
                                GlisseInput("JSONPath 5ч сброс", text: $fiveHourResetPath, monospaced: true, accent: accent)
                            }
                            HStack(spacing: 8) {
                                GlisseInput("JSONPath Неделя (used%)", text: $weeklyUsedPath, monospaced: true, accent: accent)
                                GlisseInput("JSONPath Неделя сброс", text: $weeklyResetPath, monospaced: true, accent: accent)
                            }
                            GlisseInput("JSONPath тарифа (опционально)", text: $planPath, monospaced: true, accent: accent)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            GlisseInput(
                                "Команда (zsh), например: python3 ~/my_agent_limits.py",
                                text: $scriptCommand,
                                systemImage: "terminal",
                                monospaced: true,
                                accent: accent
                            )

                            HStack {
                                Text("Таймаут выполнения")
                                    .font(.system(size: 12, weight: .medium))
                                Spacer()
                                GlisseStepper(
                                    value: $scriptTimeoutSeconds,
                                    in: 5...120,
                                    step: 5,
                                    unitSuffix: "сек"
                                )
                            }

                            Text(#"Ожидаемый JSON: {"plan":"Pro","fiveHour":{"usedPercent":25,"resetsAt":"2026-12-01T12:00:00Z"},"weekly":{"usedPercent":40}}"#)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(13)
            }

            if let testStatus {
                HStack(spacing: 8) {
                    if isTesting {
                        GlisseSpinner(size: 12, tint: accent)
                    }
                    Text(testStatus)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(testStatus.hasPrefix("Успех") ? GlisseTokens.Status.healthy : (isTesting ? .secondary : GlisseTokens.Status.warning))
                }
            }

            HStack(spacing: 8) {
                Button("Тест") {
                    Task { await runTest() }
                }
                .buttonStyle(.glisse(.glass))
                .disabled(isTesting)

                Spacer()

                Button("Отмена") {
                    dismiss()
                }
                .buttonStyle(.glisse(.glass))

                Button("Добавить") {
                    let config = buildConfig(id: "custom-\(UUID().uuidString.prefix(8).lowercased())")
                    manager.addProvider(config, secret: mode == 0 ? secretValue : nil)
                    dismiss()
                }
                .buttonStyle(.glisse(.prominent(accent: accent)))
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
        .background(GlisseWindowSurface())
        .focusEffectDisabled()
    }

    private func buildConfig(id: String) -> ProviderConfig {
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Мой агент" : name.trimmingCharacters(in: .whitespacesAndNewlines)
        if mode == 0 {
            return ProviderConfig(
                id: id,
                name: finalName,
                kind: .customHTTP,
                isEnabled: true,
                accentHex: accentHex,
                symbolName: "network",
                customHTTP: CustomHTTPConfig(
                    url: url,
                    method: method,
                    fiveHourUsedPath: fiveHourUsedPath.isEmpty ? nil : fiveHourUsedPath,
                    fiveHourResetPath: fiveHourResetPath.isEmpty ? nil : fiveHourResetPath,
                    weeklyUsedPath: weeklyUsedPath.isEmpty ? nil : weeklyUsedPath,
                    weeklyResetPath: weeklyResetPath.isEmpty ? nil : weeklyResetPath,
                    planPath: planPath.isEmpty ? nil : planPath,
                    secretHeaderName: secretHeaderName.isEmpty ? nil : secretHeaderName
                )
            )
        } else {
            return ProviderConfig(
                id: id,
                name: finalName,
                kind: .customScript,
                isEnabled: true,
                accentHex: accentHex,
                symbolName: "terminal.fill",
                customScript: CustomScriptConfig(command: scriptCommand, timeoutSeconds: scriptTimeoutSeconds)
            )
        }
    }

    private func runTest() async {
        isTesting = true
        testStatus = "Выполняется проверка..."
        defer { isTesting = false }
        let tempId = "test-\(UUID().uuidString)"
        let config = buildConfig(id: tempId)
        if mode == 0 && !secretValue.isEmpty {
            _ = manager.configStore.setSecret(secretValue, for: tempId)
        }
        let provider = ProviderFactory.makeProvider(for: config, configStore: manager.configStore)
        let result = await provider.fetchUsage()
        if mode == 0 {
            _ = manager.configStore.setSecret(nil, for: tempId)
        }
        switch result {
        case .success(let snap):
            let f = snap.fiveHour.map { "5ч: \(Formatting.formatPercent($0.remainingPercent))" } ?? "5ч: —"
            let w = snap.weekly.map { "Нед: \(Formatting.formatPercent($0.remainingPercent))" } ?? "Нед: —"
            testStatus = "Успех! \(f), \(w)"
        case .needsAuth(let reason):
            testStatus = "Нужна авторизация: \(reason)"
        case .failure(let msg, _):
            testStatus = "Ошибка: \(msg)"
        case .planned(let note):
            testStatus = note
        }
    }
}
