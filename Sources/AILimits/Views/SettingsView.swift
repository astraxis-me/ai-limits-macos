import SwiftUI
import AppKit
import AILimitsCore

public struct SettingsView: View {
    @ObservedObject public var manager: UsageManager
    @ObservedObject private var updater = AppUpdater.shared
    @State private var selectedProviderId: String? = "grok"
    @State private var showAddProviderSheet = false

    public init(manager: UsageManager) {
        self.manager = manager
    }

    public var body: some View {
        TabView {
            providersTab
                .tabItem {
                    Label("Провайдеры", systemImage: "cpu")
                }

            widgetTab
                .tabItem {
                    Label("Виджет и меню-бар", systemImage: "macwindow")
                }
        }
        .frame(width: 680, height: 500)
        .sheet(isPresented: $showAddProviderSheet) {
            AddCustomProviderSheet(manager: manager)
        }
    }

    private var providersTab: some View {
        HStack(spacing: 0) {
            // Sidebar list
            VStack(spacing: 0) {
                List(selection: $selectedProviderId) {
                    ForEach(manager.settings.providers) { provider in
                        HStack(spacing: 8) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .help("Перетащите, чтобы изменить порядок")

                            ProviderLogoView(config: provider, size: 15)
                                .frame(width: 18, height: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(provider.name)
                                    .font(.system(size: 12.5, weight: .medium))
                                Text(provider.kind.displayTypeName)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { provider.isEnabled },
                                set: { manager.toggleProvider(provider.id, enabled: $0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                        }
                        .tag(provider.id)
                        .padding(.vertical, 3)
                    }
                    .onMove { source, destination in
                        manager.moveProviders(from: source, to: destination)
                    }
                }
                .listStyle(.sidebar)

                Divider()

                HStack {
                    Button {
                        showAddProviderSheet = true
                    } label: {
                        Label("Добавить свой", systemImage: "plus")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)

                Text("Перетащите строки ⋮⋮ чтобы поменять порядок в виджете и трее.")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
            .frame(width: 245)

            Divider()

            // Detail pane
            ScrollView {
                if let selectedId = selectedProviderId,
                   let provider = manager.settings.providers.first(where: { $0.id == selectedId }) {
                    ProviderDetailPane(manager: manager, provider: provider)
                        .padding(18)
                } else {
                    VStack(spacing: 8) {
                        Text("Выберите провайдера слева")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(40)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var widgetTab: some View {
        Form {
            Section("Виджет на рабочем столе") {
                Toggle("Показывать плавающий виджет", isOn: Binding(
                    get: { manager.settings.showDesktopWidget },
                    set: {
                        manager.settings.showDesktopWidget = $0
                        manager.saveSettings()
                    }
                ))

                Picker("Слой отображения", selection: Binding(
                    get: { manager.settings.widgetLevel },
                    set: {
                        manager.settings.widgetLevel = $0
                        manager.saveSettings()
                    }
                )) {
                    ForEach(WidgetLevelMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Компактный режим виджета", isOn: Binding(
                    get: { manager.settings.compactWidget },
                    set: {
                        manager.settings.compactWidget = $0
                        manager.saveSettings()
                    }
                ))

                Picker("Показывать проценты", selection: Binding(
                    get: { manager.settings.showRemainingPercent },
                    set: {
                        manager.settings.showRemainingPercent = $0
                        manager.saveSettings()
                    }
                )) {
                    Text("Сколько осталось (%)").tag(true)
                    Text("Сколько использовано (%)").tag(false)
                }

                HStack {
                    Text("Прозрачность")
                    Slider(
                        value: Binding(
                            get: { manager.settings.widgetOpacity },
                            set: {
                                manager.settings.widgetOpacity = $0
                                manager.saveSettings()
                            }
                        ),
                        in: 0.40...1.0,
                        step: 0.01
                    )
                    Text("\(Int((manager.settings.widgetOpacity * 100).rounded()))%")
                        .monospacedDigit()
                        .frame(width: 42, alignment: .trailing)
                }
                Text("Действует на меню в трее и на виджет на рабочем столе.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Версия приложения") {
                HStack {
                    Text("Текущая версия")
                    Spacer()
                    Text(AppVersion.current)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Button {
                    Task { await updater.checkForUpdates(interactive: true) }
                } label: {
                    if updater.isChecking || updater.isInstalling {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Проверить обновления", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(updater.isChecking || updater.isInstalling)
                if let msg = updater.lastMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("Обновления ставятся автоматически в /Applications с GitHub Releases.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Меню-бар и обновления") {
                Picker("Вид в строке меню", selection: Binding(
                    get: { manager.settings.menuBarDisplayMode },
                    set: {
                        manager.settings.menuBarDisplayMode = $0
                        manager.saveSettings()
                    }
                )) {
                    ForEach(MenuBarDisplayMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Picker("Провайдер в трее", selection: Binding(
                    get: { manager.settings.menuBarProviderId ?? "" },
                    set: {
                        manager.settings.menuBarProviderId = $0.isEmpty ? nil : $0
                        manager.saveSettings()
                    }
                )) {
                    Text("Первый активный").tag("")
                    ForEach(manager.settings.providers.filter(\.isEnabled)) { provider in
                        Text(provider.name).tag(provider.id)
                    }
                }

                Picker("Какой % в трее", selection: Binding(
                    get: { manager.settings.menuBarMetric },
                    set: {
                        manager.settings.menuBarMetric = $0
                        manager.saveSettings()
                    }
                )) {
                    ForEach(MenuBarMetric.allCases, id: \.self) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .disabled(manager.settings.menuBarDisplayMode != .iconAndPercent)

                Picker("Автообновление", selection: Binding(
                    get: { manager.settings.refreshIntervalSeconds },
                    set: {
                        manager.settings.refreshIntervalSeconds = $0
                        manager.saveSettings()
                    }
                )) {
                    Text("Каждую 1 минуту").tag(60)
                    Text("Каждые 2 минуты").tag(120)
                    Text("Каждые 5 минут").tag(300)
                    Text("Каждые 10 минут").tag(600)
                    Text("Каждые 15 минут").tag(900)
                }

                if manager.isLaunchAtLoginAvailable {
                    Toggle("Запускать при входе в macOS", isOn: Binding(
                        get: { manager.isLaunchAtLoginEnabled },
                        set: { manager.setLaunchAtLogin($0) }
                    ))
                } else {
                    HStack {
                        Text("Автозапуск при входе")
                        Spacer()
                        Text("Доступен из AI Limits.app")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }
}

private struct ProviderDetailPane: View {
    @ObservedObject var manager: UsageManager
    let provider: ProviderConfig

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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ProviderLogoView(config: provider, size: 22)
                    .frame(width: 28, height: 28)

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
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            Divider()

            switch provider.kind {
            case .grok:
                grokSection
            case .chatgpt:
                chatgptSection
            case .geminiAntigravity:
                geminiSection
            case .claude:
                claudeSection
            case .customHTTP:
                customHTTPSection
            case .customScript:
                customScriptSection
            }

            if provider.kind == .customHTTP || provider.kind == .customScript {
                Divider()
                HStack {
                    Spacer()
                    Button(role: .destructive) {
                        manager.deleteProvider(provider.id)
                    } label: {
                        Label("Удалить провайдера", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .onAppear {
            manualCookieInput = manager.configStore.secret(for: provider.id) ?? ""
            customSecretInput = manager.configStore.secret(for: provider.id) ?? ""
        }
        .onChange(of: provider.id) { _, newId in
            manualCookieInput = manager.configStore.secret(for: newId) ?? ""
            customSecretInput = manager.configStore.secret(for: newId) ?? ""
        }
    }

    private var grokSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                let hasOAuth = manager.hasGrokOAuthTokens
                HStack(spacing: 6) {
                    Image(systemName: hasOAuth ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(hasOAuth ? .green : .secondary)
                    if hasOAuth {
                        let emailSuffix = manager.grokOAuthEmail.map { " (\($0))" } ?? ""
                        Text("Grok OAuth подключён\(emailSuffix)")
                            .font(.system(size: 11.5))
                    } else {
                        Text("Grok OAuth не авторизован")
                            .font(.system(size: 11.5))
                    }
                }

                let hasCLI = GrokCLISource.loadIdentity() != nil && GrokCLISource.findGrokExecutable() != nil
                if hasCLI {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("Найден локальный ~/.grok/auth.json")
                            .font(.system(size: 11.5))
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.75)
            )

            HStack(spacing: 8) {
                Button {
                    manager.onOpenWebAuth?(provider.id)
                } label: {
                    Label("Войти в браузере", systemImage: "safari")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    Task {
                        await manager.clearGrokSession()
                        grokSyncSuccess = false
                        grokSyncMessage = "Сессия Grok сброшена."
                    }
                } label: {
                    Text("Выйти")
                }
                .buttonStyle(.bordered)
            }

            if let grokSyncMessage {
                Text(grokSyncMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(grokSyncSuccess ? .green : .orange)
            }

            Text("Основной вход — OAuth в браузере по умолчанию (`auth.x.ai`). Лимиты 5ч и неделя.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            DisclosureGroup("Дополнительно", isExpanded: $grokAdvancedExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Источник данных", selection: Binding(
                        get: { provider.grokAuthMode ?? .webSession },
                        set: { newMode in
                            var updated = provider
                            updated.grokAuthMode = newMode
                            manager.updateProvider(updated)
                        }
                    )) {
                        ForEach(GrokAuthMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    Text("Резервный Cookie или Copy as cURL (если удобнее вставить вручную):")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        SecureField("sso=...; sso-rw=... или curl ...", text: $manualCookieInput)
                            .textFieldStyle(.roundedBorder)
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
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 6)
            }
            .font(.system(size: 12, weight: .medium))
        }
    }

    private var chatgptSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                let hasOAuth = manager.hasChatGPTOAuthTokens
                HStack(spacing: 6) {
                    Image(systemName: hasOAuth ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(hasOAuth ? .green : .secondary)
                    if hasOAuth {
                        let emailSuffix = manager.chatgptOAuthEmail.map { " (\($0))" } ?? ""
                        Text("ChatGPT OAuth подключён\(emailSuffix)")
                            .font(.system(size: 11.5))
                    } else {
                        Text("ChatGPT OAuth не авторизован")
                            .font(.system(size: 11.5))
                    }
                }

                let codexAuth = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent(".codex/auth.json")
                if !hasOAuth, FileManager.default.fileExists(atPath: codexAuth.path) {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text")
                            .foregroundStyle(.secondary)
                        Text("Найден ~/.codex/auth.json — будет использован при обновлении")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.75)
            )

            HStack(spacing: 8) {
                Button {
                    manager.onOpenWebAuth?(provider.id)
                } label: {
                    Label("Войти в браузере", systemImage: "safari")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    Task {
                        await manager.clearChatGPTSession()
                        chatgptAuthSuccess = true
                        chatgptAuthMessage = "Сессия ChatGPT сброшена."
                    }
                } label: {
                    Text("Выйти")
                }
                .buttonStyle(.bordered)
            }

            if let chatgptAuthMessage {
                Text(chatgptAuthMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(chatgptAuthSuccess ? .green : .orange)
            }

            Text("Лимиты 5ч и неделя через Codex OAuth (`wham/usage`), совместимо с входом Codex CLI.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var geminiSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                let hasOAuth = manager.hasGeminiOAuthTokens
                HStack(spacing: 6) {
                    Image(systemName: hasOAuth ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(hasOAuth ? .green : .secondary)
                    if hasOAuth {
                        let emailSuffix = manager.geminiOAuthEmail.map { " (\($0))" } ?? ""
                        Text("Google / Antigravity OAuth подключён\(emailSuffix)")
                            .font(.system(size: 11.5))
                    } else {
                        Text("Google / Antigravity OAuth не авторизован")
                            .font(.system(size: 11.5))
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.75)
            )

            HStack(spacing: 8) {
                Button {
                    manager.onOpenWebAuth?(provider.id)
                } label: {
                    Label("Войти в браузере", systemImage: "safari")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    Task {
                        await manager.clearGeminiSession()
                        geminiAuthSuccess = true
                        geminiAuthMessage = "Сессия Gemini / Antigravity сброшена."
                    }
                } label: {
                    Text("Выйти")
                }
                .buttonStyle(.bordered)
            }

            if let geminiAuthMessage {
                Text(geminiAuthMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(geminiAuthSuccess ? .green : .orange)
            }

            Text("Лимиты Gemini Models (5ч + неделя) через Antigravity Cloud Code (`retrieveUserQuotaSummary`).")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var claudeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                let hasOAuth = manager.hasClaudeOAuthTokens
                HStack(spacing: 6) {
                    Image(systemName: hasOAuth ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(hasOAuth ? .green : .secondary)
                    if hasOAuth {
                        let emailSuffix = manager.claudeOAuthEmail.map { " (\($0))" } ?? ""
                        Text("Claude OAuth подключён\(emailSuffix)")
                            .font(.system(size: 11.5))
                    } else {
                        Text("Claude OAuth не авторизован")
                            .font(.system(size: 11.5))
                    }
                }

                if !hasOAuth, ClaudeOAuthService.hasClaudeCodeCredentialsOnDisk() {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text")
                            .foregroundStyle(.secondary)
                        Text("Найдены credentials Claude Code — подхватятся при обновлении")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.75)
            )

            HStack(spacing: 8) {
                Button {
                    manager.onOpenWebAuth?(provider.id)
                } label: {
                    Label("Войти в браузере", systemImage: "safari")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    Task {
                        await manager.clearClaudeSession()
                        claudeAuthSuccess = true
                        claudeAuthMessage = "Сессия Claude сброшена."
                    }
                } label: {
                    Text("Выйти")
                }
                .buttonStyle(.bordered)
            }

            if let claudeAuthMessage {
                Text(claudeAuthMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(claudeAuthSuccess ? .green : .orange)
            }

            Text("Лимиты 5ч и неделя через Claude / Claude Code OAuth (`api/oauth/usage`). Можно войти в браузере или использовать уже авторизованный Claude Code.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var customHTTPSection: some View {
        let http = provider.customHTTP ?? CustomHTTPConfig()
        return VStack(alignment: .leading, spacing: 8) {
            TextField("URL", text: Binding(
                get: { http.url },
                set: { val in
                    var updated = provider
                    var cfg = updated.customHTTP ?? CustomHTTPConfig()
                    cfg.url = val
                    updated.customHTTP = cfg
                    manager.updateProvider(updated)
                }
            ))
            .textFieldStyle(.roundedBorder)

            HStack {
                TextField("JSONPath 5ч (%)", text: Binding(
                    get: { http.fiveHourUsedPath ?? "" },
                    set: { val in
                        var updated = provider
                        var cfg = updated.customHTTP ?? CustomHTTPConfig()
                        cfg.fiveHourUsedPath = val.isEmpty ? nil : val
                        updated.customHTTP = cfg
                        manager.updateProvider(updated)
                    }
                ))
                .textFieldStyle(.roundedBorder)

                TextField("JSONPath Неделя (%)", text: Binding(
                    get: { http.weeklyUsedPath ?? "" },
                    set: { val in
                        var updated = provider
                        var cfg = updated.customHTTP ?? CustomHTTPConfig()
                        cfg.weeklyUsedPath = val.isEmpty ? nil : val
                        updated.customHTTP = cfg
                        manager.updateProvider(updated)
                    }
                ))
                .textFieldStyle(.roundedBorder)
            }

            HStack {
                SecureField("Секретный заголовок (Authorization / Cookie)", text: $customSecretInput)
                    .textFieldStyle(.roundedBorder)
                Button("Сохранить") {
                    manager.configStore.setSecret(customSecretInput, for: provider.id)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var customScriptSection: some View {
        let script = provider.customScript ?? CustomScriptConfig()
        return VStack(alignment: .leading, spacing: 8) {
            Text("Shell-команда (должна вывести JSON в stdout):")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("python3 ~/scripts/check_limits.py", text: Binding(
                get: { script.command },
                set: { val in
                    var updated = provider
                    updated.customScript = CustomScriptConfig(command: val, timeoutSeconds: script.timeoutSeconds)
                    manager.updateProvider(updated)
                }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12, design: .monospaced))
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

    @State private var testStatus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Добавить свой подписочный ИИ-агент")
                .font(.system(size: 16, weight: .bold))

            Picker("Тип интеграции", selection: $mode) {
                Text("HTTP JSON API").tag(0)
                Text("Свой скрипт / CLI").tag(1)
            }
            .pickerStyle(.segmented)

            HStack {
                TextField("Название (например: Claude, Cursor, Perplexity)", text: $name)
                    .textFieldStyle(.roundedBorder)
                Picker("Цвет", selection: $accentHex) {
                    Text("Голубой").tag("#38BDF8")
                    Text("Изумрудный").tag("#10B981")
                    Text("Янтарный").tag("#F59E0B")
                    Text("Фиолетовый").tag("#A855F7")
                    Text("Розовый").tag("#EC4899")
                }
                .frame(width: 150)
            }

            if mode == 0 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("Метод", selection: $method) {
                            Text("GET").tag("GET")
                            Text("POST").tag("POST")
                        }
                        .frame(width: 110)
                        TextField("URL эндпоинта", text: $url)
                            .textFieldStyle(.roundedBorder)
                    }
                    HStack {
                        TextField("Заголовок (Authorization / Cookie)", text: $secretHeaderName)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 210)
                        SecureField("Токен или Cookie", text: $secretValue)
                            .textFieldStyle(.roundedBorder)
                    }
                    HStack {
                        TextField("JSONPath 5ч (used%)", text: $fiveHourUsedPath)
                            .textFieldStyle(.roundedBorder)
                        TextField("JSONPath 5ч сброс", text: $fiveHourResetPath)
                            .textFieldStyle(.roundedBorder)
                    }
                    HStack {
                        TextField("JSONPath Неделя (used%)", text: $weeklyUsedPath)
                            .textFieldStyle(.roundedBorder)
                        TextField("JSONPath Неделя сброс", text: $weeklyResetPath)
                            .textFieldStyle(.roundedBorder)
                    }
                    TextField("JSONPath тарифа (опционально)", text: $planPath)
                        .textFieldStyle(.roundedBorder)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Команда (zsh), например: python3 ~/my_agent_limits.py", text: $scriptCommand)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Text(#"Ожидаемый JSON: {"plan":"Pro","fiveHour":{"usedPercent":25,"resetsAt":"2026-12-01T12:00:00Z"},"weekly":{"usedPercent":40}}"#)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            if let testStatus {
                Text(testStatus)
                    .font(.system(size: 11.5))
                    .foregroundStyle(testStatus.hasPrefix("Успех") ? .green : .orange)
            }

            HStack {
                Button("Тест") {
                    Task { await runTest() }
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Отмена") {
                    dismiss()
                }
                .buttonStyle(.bordered)

                Button("Добавить") {
                    let config = buildConfig(id: "custom-\(UUID().uuidString.prefix(8).lowercased())")
                    manager.addProvider(config, secret: mode == 0 ? secretValue : nil)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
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
                customScript: CustomScriptConfig(command: scriptCommand, timeoutSeconds: 15)
            )
        }
    }

    private func runTest() async {
        testStatus = "Выполняется проверка..."
        let tempId = "test-\(UUID().uuidString)"
        let config = buildConfig(id: tempId)
        if mode == 0 && !secretValue.isEmpty {
            manager.configStore.setSecret(secretValue, for: tempId)
        }
        let provider = ProviderFactory.makeProvider(for: config, configStore: manager.configStore)
        let result = await provider.fetchUsage()
        if mode == 0 {
            manager.configStore.setSecret(nil, for: tempId)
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
