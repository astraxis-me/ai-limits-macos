import AppKit
import SwiftUI
import AILimitsCore

@MainActor
public final class BrowserAuthWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var currentProviderId: String?
    private let manager: UsageManager
    private let sessionBox = OAuthSessionBox()

    public init(manager: UsageManager) {
        self.manager = manager
        super.init()
    }

    public func show(providerId: String) {
        if let existing = window, currentProviderId == providerId {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            sessionBox.triggerStart?()
            return
        }

        let providerName = manager.settings.providers.first { $0.id == providerId }?.displayTitle ?? providerId
        let view = BrowserAuthView(
            manager: manager,
            sessionBox: sessionBox,
            providerId: providerId
        ) { [weak self] in
            self?.window?.close()
        }

        if let existing = window {
            existing.contentViewController = NSHostingController(rootView: view)
            existing.title = "Авторизация \(providerName)"
            currentProviderId = providerId
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: view)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 484, height: 276),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.contentViewController = hosting
        win.title = "Авторизация \(providerName)"
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()
        self.window = win
        self.currentProviderId = providerId

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    public func windowWillClose(_ notification: Notification) {
        sessionBox.cancelCurrent()
        currentProviderId = nil
    }
}

@MainActor
private final class OAuthSessionBox {
    var current: GrokOAuthSession?
    var triggerStart: (() -> Void)?

    func cancelCurrent() {
        current?.cancel()
        current = nil
    }
}

private struct BrowserAuthView: View {
    @ObservedObject var manager: UsageManager
    let sessionBox: OAuthSessionBox
    let providerId: String
    let onClose: () -> Void

    @State private var isRunning = false
    @State private var statusText: String = "Подготовка авторизации..."
    @State private var errorMessage: String?
    @State private var lastAuthURL: URL?
    @State private var pastedAuthCode: String = ""
    @State private var awaitingManualCode: Bool = false
    @State private var copiedLinkNotice: Bool = false

    private var providerConfig: ProviderConfig? {
        manager.settings.providers.first { $0.id == providerId }
    }

    private var providerKind: ProviderKind {
        providerConfig?.kind ?? .grok
    }

    private var providerName: String {
        providerConfig?.displayTitle ?? providerId
    }

    private var accent: Color {
        Color(hex: providerConfig?.accentHex ?? "#38BDF8")
    }

    private var defaultBrowserName: String {
        BrowserCookieReader.defaultBrowserDisplayName()
    }

    private var supportsBrowserOAuth: Bool {
        switch providerKind {
        case .grok, .chatgpt, .geminiAntigravity, .claude:
            return true
        case .zcode, .customHTTP, .customScript:
            return false
        }
    }

    private var usesManualAuthCode: Bool {
        false
    }

    private var subtitle: String {
        switch providerKind {
        case .grok:
            return "Войдите в свой аккаунт подписки xAI / SuperGrok в открывшемся окне браузера."
        case .chatgpt:
            return "Вход через браузер по умолчанию для аккаунта ChatGPT / Codex."
        case .geminiAntigravity:
            return "Вход через браузер для Antigravity (квоты Gemini Models)."
        case .claude:
            return "Войдите в Claude.ai и подтвердите доступ — окно закроется автоматически."
        case .zcode:
            return "Для ZCode укажите API-ключ Z.ai / BigModel в настройках провайдера."
        default:
            return "Настройте подключение в параметрах провайдера."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(accent.opacity(0.16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(accent.opacity(0.32), lineWidth: 0.75)
                        )
                    if let config = providerConfig {
                        ProviderLogoView(config: config, size: 22)
                    } else {
                        Image(systemName: "safari.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(accent)
                    }
                }
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Авторизация \(providerName)")
                            .font(.system(size: 15, weight: .bold))
                        GlisseBadge(defaultBrowserName, systemImage: "safari", tone: .tinted(accent))
                    }
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            GlisseCard(cornerRadius: GlisseTokens.Radius.card, accent: accent) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if isRunning {
                            GlisseSpinner(size: 15, tint: accent)
                        } else if errorMessage != nil {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(GlisseTokens.Status.warning)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(GlisseTokens.Status.healthy)
                        }
                        Text(statusText)
                            .font(.system(size: 12, weight: .medium))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if isRunning {
                        GlisseLinearProgress(value: nil, height: 5, accent: accent)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 11.5))
                            .foregroundStyle(GlisseTokens.Status.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if usesManualAuthCode, isRunning, awaitingManualCode {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Код со страницы Anthropic (`code` или `code#state`):")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            GlisseInput(
                                "Вставьте код сюда",
                                text: $pastedAuthCode,
                                systemImage: "key.fill",
                                monospaced: true,
                                accent: accent
                            )
                            Button("Подтвердить код") {
                                let code = pastedAuthCode
                                sessionBox.current?.submitAuthorizationCode(code)
                            }
                            .buttonStyle(.glisse(.prominent(accent: accent)))
                            .disabled(pastedAuthCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }

                    HStack(spacing: 8) {
                        if supportsBrowserOAuth {
                            if isRunning {
                                if let lastAuthURL {
                                    Button("Открыть снова") {
                                        NSWorkspace.shared.open(lastAuthURL)
                                    }
                                    .buttonStyle(.glisse(.prominent(accent: accent)))

                                    Button(copiedLinkNotice ? "Скопировано" : "Скопировать ссылку") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(lastAuthURL.absoluteString, forType: .string)
                                        copiedLinkNotice = true
                                    }
                                    .buttonStyle(.glisse(.glass))
                                    .help("Откройте ссылку в окне Инкогнито или другом профиле браузера для второго аккаунта")
                                }

                                Button("Отмена") {
                                    sessionBox.cancelCurrent()
                                    isRunning = false
                                    awaitingManualCode = false
                                    errorMessage = "Авторизация отменена."
                                    statusText = "Ожидание действия"
                                }
                                .buttonStyle(.glisse(.glass))
                            } else {
                                Button("Повторить вход") {
                                    Task { await beginBrowserOAuth() }
                                }
                                .buttonStyle(.glisse(.prominent(accent: accent)))
                            }
                        }
                    }

                    if supportsBrowserOAuth && isRunning && lastAuthURL != nil {
                        Text("Для второго аккаунта можно скопировать ссылку и открыть её в режиме Инкогнито или другом профиле браузера.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .frame(width: 484)
        .background(GlisseWindowSurface())
        .focusEffectDisabled()
        .onAppear {
            sessionBox.triggerStart = {
                if supportsBrowserOAuth, !isRunning {
                    Task { await beginBrowserOAuth() }
                }
            }
            if supportsBrowserOAuth {
                Task { await beginBrowserOAuth() }
            } else {
                applyUnsupportedProviderStatus()
            }
        }
    }

    private func applyUnsupportedProviderStatus() {
        statusText = "Недоступно"
        errorMessage = "Провайдер пока не подключён"
    }

    private func beginBrowserOAuth() async {
        guard supportsBrowserOAuth, !isRunning else { return }
        sessionBox.cancelCurrent()

        isRunning = true
        errorMessage = nil
        lastAuthURL = nil
        pastedAuthCode = ""
        awaitingManualCode = usesManualAuthCode
        copiedLinkNotice = false
        statusText = "Открываем \(defaultBrowserName)..."

        let session = GrokOAuthSession()
        sessionBox.current = session

        let result = await ProviderBrowserAuth.start(
            providerId: providerId,
            kind: providerKind,
            configStore: manager.configStore,
            session: session,
            onOpenURL: { url in
                Task { @MainActor in
                    lastAuthURL = url
                    NSWorkspace.shared.open(url)
                }
            },
            onStatus: { msg in
                Task { @MainActor in
                    statusText = msg
                }
            }
        )

        sessionBox.current = nil
        isRunning = false
        awaitingManualCode = false

        switch result {
        case .success(let login):
            let emailSuffix = login?.email.map { " (\($0))" } ?? ""
            statusText = "Вход выполнен\(emailSuffix)! Загружаем лимиты..."
            manager.recordDetectedAccountEmail(login?.email, for: providerId)
            await manager.refreshCredentialStatus()
            await manager.refreshProvider(providerId)
            if case .connected = manager.states[providerId] {
                statusText = "Готово! Подписка \(providerName) подключена."
                try? await Task.sleep(nanoseconds: 450_000_000)
                onClose()
            } else if case .error(let msg) = manager.states[providerId] {
                errorMessage = "Токен получен, но проверка лимитов вернула: \(msg)"
                statusText = "Проверьте подписку и попробуйте снова"
            } else {
                onClose()
            }

        case .failure(let error):
            statusText = "Вход не завершён"
            errorMessage = error.localizedDescription
        }
    }
}
