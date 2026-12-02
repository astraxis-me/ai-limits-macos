import Foundation
import SwiftUI
import ServiceManagement
import AILimitsCore

@MainActor
public final class UsageManager: ObservableObject {
    @Published public var settings: AppSettings
    @Published public var snapshots: [String: UsageSnapshot]
    @Published public var states: [String: ProviderConnectionState] = [:]
    @Published public var isRefreshing: Bool = false
    @Published public var lastRefreshDate: Date?
    @Published public var lastSecretError: String?
    @Published public var hasGrokWebCookies: Bool = false
    @Published public var grokOAuthEmail: String?
    @Published public var chatgptOAuthEmail: String?
    @Published public var geminiOAuthEmail: String?
    @Published public var claudeOAuthEmail: String?

    public var hasGrokOAuthTokens: Bool {
        GrokOAuthService.loadTokens(from: configStore) != nil
    }

    public var hasChatGPTOAuthTokens: Bool {
        ChatGPTOAuthService.loadTokens(from: configStore) != nil
    }

    public var hasGeminiOAuthTokens: Bool {
        AntigravityOAuthService.loadTokens(from: configStore) != nil
    }

    public var hasClaudeOAuthTokens: Bool {
        ClaudeOAuthService.loadTokens(from: configStore) != nil
    }

    public var hasCodexCLIAuthOnDisk: Bool {
        ChatGPTOAuthService.hasCodexCredentialsOnDisk()
    }

    public var hasClaudeCodeAuthOnDisk: Bool {
        ClaudeOAuthService.hasClaudeCodeCredentialsOnDisk()
    }

    public let configStore: ConfigStore
    private var refreshTimer: Timer?
    private var inFlightProviders: Set<String> = []
    private var sessionGenerations: [String: Int] = [:]

    public var onOpenWebAuth: ((String) -> Void)?
    public var onOpenSettings: (() -> Void)?
    public var onWidgetSettingsChanged: (() -> Void)?

    public init(configStore: ConfigStore = ConfigStore()) {
        self.configStore = configStore
        let loadedSettings = configStore.loadSettings()
        self.settings = loadedSettings
        self.snapshots = configStore.loadCache()

        for provider in loadedSettings.providers {
            states[provider.id] = Self.hasStoredCredentials(for: provider, configStore: configStore)
                ? .connected
                : .needsAuth
        }

        Task {
            await refreshGrokCookieStatus()
            if hasGrokWebCookies,
               let grokProvider = settings.providers.first(where: { $0.id == "grok" }),
               grokProvider.grokAuthMode != .manualCookie,
               grokProvider.grokAuthMode != .cli,
               states[grokProvider.id] == .needsAuth {
                states[grokProvider.id] = .connected
            }
        }
        startAutoRefreshTimer()
    }

    private static func hasStoredCredentials(for provider: ProviderConfig, configStore: ConfigStore) -> Bool {
        switch provider.kind {
        case .grok:
            if GrokOAuthService.loadTokens(from: configStore) != nil {
                return true
            }
            if configStore.secret(for: provider.id) != nil {
                return true
            }
            if GrokCLISource.loadIdentity() != nil && GrokCLISource.findGrokExecutable() != nil {
                return true
            }
            return false
        case .chatgpt:
            return ChatGPTOAuthService.loadTokens(from: configStore) != nil
        case .geminiAntigravity:
            return AntigravityOAuthService.loadTokens(from: configStore) != nil
        case .claude:
            if ClaudeOAuthService.loadTokens(from: configStore) != nil {
                return true
            }
            return !(configStore.secret(for: provider.id)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        case .zcode:
            return !(configStore.secret(for: provider.id)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        case .customHTTP:
            if configStore.secret(for: provider.id) != nil {
                return true
            }
            let hasURL = !(provider.customHTTP?.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            let needsSecretHeader = !(provider.customHTTP?.secretHeaderName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            return hasURL && !needsSecretHeader
        case .customScript:
            return !(provider.customScript?.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
    }

    public var enabledProviders: [ProviderConfig] {
        settings.providers.filter(\.isEnabled)
    }

    public func refreshGrokCookieStatus() async {
        hasGrokWebCookies = await GrokWebFetcher.shared.hasGrokSessionCookies()
        grokOAuthEmail = GrokOAuthService.loadTokens(from: configStore)?.email
        chatgptOAuthEmail = ChatGPTOAuthService.loadTokens(from: configStore)?.email
        geminiOAuthEmail = AntigravityOAuthService.loadTokens(from: configStore)?.email
        claudeOAuthEmail = ClaudeOAuthService.loadTokens(from: configStore)?.email
    }

    public func hasAnyGrokCredentials() async -> Bool {
        if GrokOAuthService.loadTokens(from: configStore) != nil {
            return true
        }
        if GrokCLISource.loadIdentity() != nil && GrokCLISource.findGrokExecutable() != nil {
            return true
        }
        if await GrokWebFetcher.shared.hasGrokSessionCookies() {
            return true
        }
        if configStore.secret(for: "grok") != nil {
            return true
        }
        return false
    }

    public func hasAnyProviderCredentials() async -> Bool {
        if await hasAnyGrokCredentials() {
            return true
        }
        if hasChatGPTOAuthTokens {
            return true
        }
        if hasGeminiOAuthTokens {
            return true
        }
        if hasClaudeOAuthTokens {
            return true
        }
        for provider in settings.providers where provider.isEnabled {
            switch provider.kind {
            case .customHTTP, .customScript:
                if Self.hasStoredCredentials(for: provider, configStore: configStore) {
                    return true
                }
            default:
                break
            }
        }
        return false
    }

    public func startAutoRefreshTimer() {
        refreshTimer?.invalidate()
        let interval = TimeInterval(max(30, settings.refreshIntervalSeconds))
        refreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshAll()
            }
        }
    }

    public func saveSettings() {
        configStore.saveSettings(settings)
        startAutoRefreshTimer()
        onWidgetSettingsChanged?()
    }

    private func recordSecretResult(_ error: Error?) {
        lastSecretError = error?.localizedDescription
    }

    private func invalidateSession(for providerId: String) {
        sessionGenerations[providerId, default: 0] += 1
        inFlightProviders.remove(providerId)
    }

    public func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        await refreshGrokCookieStatus()

        var anySucceeded = false
        for provider in settings.providers where provider.isEnabled {
            if await performRefreshProvider(provider.id) {
                anySucceeded = true
            }
        }
        if anySucceeded {
            lastRefreshDate = Date()
        }
    }

    public func refreshProvider(_ providerId: String) async {
        _ = await performRefreshProvider(providerId)
    }

    @discardableResult
    private func performRefreshProvider(_ providerId: String) async -> Bool {
        guard !inFlightProviders.contains(providerId) else { return false }
        guard let config = settings.providers.first(where: { $0.id == providerId }) else { return false }

        inFlightProviders.insert(providerId)
        let gen = sessionGenerations[providerId, default: 0]
        defer {
            if sessionGenerations[providerId, default: 0] == gen {
                inFlightProviders.remove(providerId)
            }
        }

        states[providerId] = .loading

        let adapter = ProviderFactory.makeProvider(for: config, configStore: configStore)
        let result = await adapter.fetchUsage()

        guard sessionGenerations[providerId, default: 0] == gen,
              settings.providers.contains(where: { $0.id == providerId }) else {
            return false
        }

        var succeeded = false
        switch result {
        case .success(let snapshot):
            snapshots[providerId] = snapshot
            states[providerId] = .connected
            configStore.saveCache(snapshots)
            succeeded = true
        case .needsAuth(let reason):
            // Keep cached snapshot visible so UI can display stale bars + reconnect CTA.
            states[providerId] = .needsAuth
            _ = reason
        case .failure(let message, let rawDebug):
            if let existing = snapshots[providerId] {
                snapshots[providerId] = UsageSnapshot(
                    providerId: existing.providerId,
                    accountLabel: existing.accountLabel,
                    planName: existing.planName,
                    fiveHour: existing.fiveHour,
                    weekly: existing.weekly,
                    extraWindows: existing.extraWindows,
                    fetchedAt: existing.fetchedAt,
                    sourceLabel: existing.sourceLabel,
                    rawDebugJSON: rawDebug ?? existing.rawDebugJSON
                )
                // Bars stay up from cache; footnote shows the refresh error.
                states[providerId] = .error(message)
            } else if let rawDebug {
                snapshots[providerId] = UsageSnapshot(
                    providerId: providerId,
                    sourceLabel: config.name,
                    rawDebugJSON: rawDebug
                )
                states[providerId] = .error(message)
            } else {
                states[providerId] = .error(message)
            }
        case .planned:
            states[providerId] = .planned
        }

        await refreshGrokCookieStatus()
        return succeeded
    }

    public func updateProvider(_ updated: ProviderConfig) {
        if let idx = settings.providers.firstIndex(where: { $0.id == updated.id }) {
            settings.providers[idx] = updated
        } else {
            settings.providers.append(updated)
        }
        saveSettings()
    }

    public func addProvider(_ newProvider: ProviderConfig, secret: String?) {
        settings.providers.append(newProvider)
        if let secret, !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recordSecretResult(configStore.setSecret(secret, for: newProvider.id))
        }
        states[newProvider.id] = .needsAuth
        saveSettings()
        if newProvider.isEnabled {
            Task {
                await refreshProvider(newProvider.id)
            }
        }
    }

    public func deleteProvider(_ providerId: String) {
        invalidateSession(for: providerId)
        settings.providers.removeAll { $0.id == providerId }
        snapshots.removeValue(forKey: providerId)
        states.removeValue(forKey: providerId)
        recordSecretResult(configStore.setSecret(nil, for: providerId))
        configStore.saveCache(snapshots)
        saveSettings()
    }

    public func toggleProvider(_ providerId: String, enabled: Bool) {
        guard let idx = settings.providers.firstIndex(where: { $0.id == providerId }) else { return }
        settings.providers[idx].isEnabled = enabled
        saveSettings()
        if enabled {
            Task {
                await refreshProvider(providerId)
            }
        }
    }

    public func moveProviders(from source: IndexSet, to destination: Int) {
        settings.providers.move(fromOffsets: source, toOffset: destination)
        saveSettings()
    }

    public func clearGrokSession() async {
        invalidateSession(for: "grok")
        recordSecretResult(GrokOAuthService.clearTokens(in: configStore))
        await GrokWebFetcher.shared.clearGrokSessionCookies()
        if let err = configStore.setSecret(nil, for: "grok") {
            recordSecretResult(err)
        }
        snapshots.removeValue(forKey: "grok")
        configStore.saveCache(snapshots)
        states["grok"] = .needsAuth
        await refreshGrokCookieStatus()
    }

    public func clearChatGPTSession() async {
        invalidateSession(for: "chatgpt")
        recordSecretResult(ChatGPTOAuthService.clearTokens(in: configStore))
        snapshots.removeValue(forKey: "chatgpt")
        configStore.saveCache(snapshots)
        states["chatgpt"] = .needsAuth
        await refreshGrokCookieStatus()
    }

    public func clearGeminiSession() async {
        invalidateSession(for: "gemini-antigravity")
        recordSecretResult(AntigravityOAuthService.clearTokens(in: configStore))
        snapshots.removeValue(forKey: "gemini-antigravity")
        configStore.saveCache(snapshots)
        states["gemini-antigravity"] = .needsAuth
        await refreshGrokCookieStatus()
    }

    public func clearClaudeSession() async {
        invalidateSession(for: "claude")
        recordSecretResult(ClaudeOAuthService.clearTokens(in: configStore))
        if let err = configStore.setSecret(nil, for: "claude") {
            recordSecretResult(err)
        }
        snapshots.removeValue(forKey: "claude")
        configStore.saveCache(snapshots)
        states["claude"] = .needsAuth
        await refreshGrokCookieStatus()
    }

    public func applyClaudeWebCookieInput(_ rawInput: String) async -> String? {
        guard let cookie = ClaudeOAuthService.normalizedWebCookieHeader(from: rawInput) else {
            return "Не удалось распознать Cookie, sessionKey или команду cURL."
        }
        invalidateSession(for: "claude")
        let err = configStore.setSecret(cookie, for: "claude")
        recordSecretResult(err)
        if let err {
            return "Не удалось сохранить Cookie: \(err.localizedDescription)"
        }
        await refreshProvider("claude")
        if case .connected = states["claude"] {
            return nil
        }
        if case .error(let msg) = states["claude"] {
            return msg
        }
        if case .needsAuth = states["claude"] {
            return "claude.ai отклонил сессию (проверьте sessionKey / Cookie)."
        }
        return nil
    }

    public func applyZCodeAPIKey(_ rawKey: String, providerId: String = "zcode") async -> String? {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "Вставьте API-ключ Z.ai / ZCode."
        }
        invalidateSession(for: providerId)
        let err = configStore.setSecret(trimmed, for: providerId)
        recordSecretResult(err)
        if let err {
            return "Не удалось сохранить ключ: \(err.localizedDescription)"
        }
        await refreshProvider(providerId)
        if case .connected = states[providerId] {
            return nil
        }
        if case .error(let msg) = states[providerId] {
            return msg
        }
        if case .needsAuth = states[providerId] {
            return "Z.ai отклонил ключ (проверьте ключ и регион)."
        }
        return nil
    }

    public func clearZCodeSession(providerId: String = "zcode") async {
        invalidateSession(for: providerId)
        recordSecretResult(configStore.setSecret(nil, for: providerId))
        snapshots.removeValue(forKey: providerId)
        configStore.saveCache(snapshots)
        states[providerId] = .needsAuth
    }

    public func importChatGPTFromCodexCLI() async -> String? {
        guard let tokens = ChatGPTOAuthService.readCodexCLICredentials() else {
            return "Учётные данные Codex CLI (~/.codex/auth.json) не найдены."
        }
        invalidateSession(for: "chatgpt")
        let saveErr = ChatGPTOAuthService.saveTokens(tokens, to: configStore)
        recordSecretResult(saveErr)
        if let saveErr {
            return "Не удалось сохранить токен: \(saveErr.localizedDescription)"
        }
        await refreshGrokCookieStatus()
        await refreshProvider("chatgpt")
        if case .connected = states["chatgpt"] {
            return nil
        }
        if case .error(let msg) = states["chatgpt"] {
            return msg
        }
        return "Токен Codex CLI импортирован, но ChatGPT требует повторного входа."
    }

    public func importClaudeFromClaudeCode() async -> String? {
        guard let tokens = ClaudeOAuthService.readClaudeCodeCredentials() else {
            return "Учётные данные Claude Code (~/.claude/.credentials.json) не найдены."
        }
        invalidateSession(for: "claude")
        let saveErr = ClaudeOAuthService.saveTokens(tokens, to: configStore)
        recordSecretResult(saveErr)
        if let saveErr {
            return "Не удалось сохранить токен: \(saveErr.localizedDescription)"
        }
        await refreshGrokCookieStatus()
        await refreshProvider("claude")
        if case .connected = states["claude"] {
            return nil
        }
        if case .error(let msg) = states["claude"] {
            return msg
        }
        return "Токен Claude Code импортирован, но Claude требует повторного входа."
    }

    public func importClaudeSessionFromKeychainFreeBrowsers() async -> BrowserSyncFeedback {
        let result = await Task.detached(priority: .userInitiated) {
            BrowserCookieReader.importClaudeKeychainFreeCookies()
        }.value

        switch result {
        case .success(_, let cookieHeader, let browserName):
            if let err = await applyClaudeWebCookieInput(cookieHeader) {
                return .error("Сессия из \(browserName) найдена, но API вернул: \(err)")
            }
            return .success(browserName: browserName)
        case .needsFullDiskAccess(let browserName):
            return .needsFullDiskAccess(browserName: browserName)
        case .keychainDenied(let browserName):
            return .keychainDenied(browserName: browserName)
        case .notFound(let msg):
            return .error(msg)
        }
    }

    public enum BrowserSyncFeedback {
        case success(browserName: String)
        case needsFullDiskAccess(browserName: String)
        case keychainDenied(browserName: String)
        case error(String)
    }

    public func importGrokSessionFromBrowser(preferred: BrowserKind) async -> BrowserSyncFeedback {
        let result = await Task.detached(priority: .userInitiated) {
            BrowserCookieReader.importGrokCookies(preferred: preferred)
        }.value

        switch result {
        case .success(let cookies, let cookieHeader, let browserName):
            invalidateSession(for: "grok")
            await GrokWebFetcher.shared.importCookies(cookies)
            recordSecretResult(configStore.setSecret(cookieHeader, for: "grok"))
            await refreshGrokCookieStatus()
            await refreshProvider("grok")
            if case .connected = states["grok"] {
                return .success(browserName: browserName)
            }
            if case .error(let msg) = states["grok"] {
                return .error("Сессия из \(browserName) импортирована, но API вернул: \(msg)")
            }
            return .error("Сессия из \(browserName) импортирована, но Grok требует повторного входа.")

        case .needsFullDiskAccess(let browserName):
            return .needsFullDiskAccess(browserName: browserName)

        case .keychainDenied(let browserName):
            return .keychainDenied(browserName: browserName)

        case .notFound(let message):
            return .error(message)
        }
    }

    public func applyManualGrokCookieInput(_ rawInput: String) async -> String? {
        guard let extracted = CookieHeaderParser.extractCookieHeader(from: rawInput) else {
            return "Не удалось распознать Cookie или команду cURL."
        }
        invalidateSession(for: "grok")
        let err = configStore.setSecret(extracted, for: "grok")
        recordSecretResult(err)
        if let err {
            return "Не удалось сохранить Cookie: \(err.localizedDescription)"
        }
        await refreshProvider("grok")
        if case .connected = states["grok"] {
            return nil
        }
        if case .error(let msg) = states["grok"] {
            return msg
        }
        return "Cookie сохранён, но лимиты не получены — проверьте авторизацию на grok.com."
    }

    public var isLaunchAtLoginAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public var isLaunchAtLoginEnabled: Bool {
        guard isLaunchAtLoginAvailable else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        guard isLaunchAtLoginAvailable else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Ignore registration errors on unsigned/sandboxed runs
        }
    }
}
