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
    @Published public var grokWebCookieAccounts: Set<String> = []
    @Published public var oauthEmails: [String: String] = [:]
    @Published public var oauthConnectedIds: Set<String> = []

    public func hasOAuthTokens(for provider: ProviderConfig) -> Bool {
        switch provider.kind {
        case .grok:
            return GrokOAuthService.loadTokens(from: configStore, providerId: provider.id) != nil
        case .chatgpt:
            return ChatGPTOAuthService.loadTokens(from: configStore, providerId: provider.id) != nil
        case .geminiAntigravity:
            return AntigravityOAuthService.loadTokens(from: configStore, providerId: provider.id) != nil
        case .claude:
            return ClaudeOAuthService.loadTokens(from: configStore, providerId: provider.id) != nil
        case .zcode, .customHTTP, .customScript:
            return false
        }
    }

    public func oauthEmail(for provider: ProviderConfig) -> String? {
        if let email = oauthEmails[provider.id], !email.isEmpty {
            return email
        }
        if let email = provider.accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
            return email
        }
        return nil
    }

    public func hasWebCookies(for providerId: String) -> Bool {
        grokWebCookieAccounts.contains(providerId)
    }

    public var hasCodexCLIAuthOnDisk: Bool {
        ChatGPTOAuthService.hasCodexCredentialsOnDisk()
    }

    public var hasClaudeCodeAuthOnDisk: Bool {
        ClaudeOAuthService.hasClaudeCodeCredentialsOnDisk()
    }

    public var hasGrokCLIAuthOnDisk: Bool {
        GrokCLISource.loadIdentity() != nil && GrokCLISource.findGrokExecutable() != nil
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
            await refreshCredentialStatus()
            for provider in settings.providers
            where provider.kind == .grok
                && grokWebCookieAccounts.contains(provider.id)
                && provider.grokAuthMode != .manualCookie
                && provider.grokAuthMode != .cli
                && states[provider.id] == .needsAuth {
                states[provider.id] = .connected
            }
        }
        startAutoRefreshTimer()
    }

    private static func hasStoredCredentials(for provider: ProviderConfig, configStore: ConfigStore) -> Bool {
        switch provider.kind {
        case .grok:
            if GrokOAuthService.loadTokens(from: configStore, providerId: provider.id) != nil {
                return true
            }
            if configStore.secret(for: provider.id) != nil {
                return true
            }
            let mode = provider.grokAuthMode ?? .auto
            if (mode == .cli || mode == .auto)
                && GrokCLISource.loadIdentity() != nil
                && GrokCLISource.findGrokExecutable() != nil {
                return true
            }
            return false
        case .chatgpt:
            return ChatGPTOAuthService.loadTokens(from: configStore, providerId: provider.id) != nil
        case .geminiAntigravity:
            return AntigravityOAuthService.loadTokens(from: configStore, providerId: provider.id) != nil
        case .claude:
            if ClaudeOAuthService.loadTokens(from: configStore, providerId: provider.id) != nil {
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

    public func refreshCredentialStatus() async {
        var newConnected: Set<String> = []
        var newEmails: [String: String] = [:]
        var newWebCookieAccounts: Set<String> = []
        var didMutateEmail = false

        let currentProviders = settings.providers
        for provider in currentProviders {
            var detectedEmail: String?
            var hasOAuth = false
            switch provider.kind {
            case .grok:
                if let tokens = GrokOAuthService.loadTokens(from: configStore, providerId: provider.id) {
                    hasOAuth = true
                    detectedEmail = tokens.email
                }
                if await GrokWebFetcher.shared.hasGrokSessionCookies(for: provider.id) {
                    newWebCookieAccounts.insert(provider.id)
                }
            case .chatgpt:
                if let tokens = ChatGPTOAuthService.loadTokens(from: configStore, providerId: provider.id) {
                    hasOAuth = true
                    detectedEmail = tokens.email
                }
            case .geminiAntigravity:
                if let tokens = AntigravityOAuthService.loadTokens(from: configStore, providerId: provider.id) {
                    hasOAuth = true
                    detectedEmail = tokens.email
                }
            case .claude:
                if let tokens = ClaudeOAuthService.loadTokens(from: configStore, providerId: provider.id) {
                    hasOAuth = true
                    detectedEmail = tokens.email
                }
            case .zcode, .customHTTP, .customScript:
                break
            }

            if hasOAuth {
                newConnected.insert(provider.id)
            }
            if let email = detectedEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
                newEmails[provider.id] = email
                if let idx = settings.providers.firstIndex(where: { $0.id == provider.id }),
                   settings.providers[idx].accountEmail != email {
                    settings.providers[idx].accountEmail = email
                    didMutateEmail = true
                }
            }
        }

        oauthConnectedIds = newConnected
        oauthEmails = newEmails
        grokWebCookieAccounts = newWebCookieAccounts
        if didMutateEmail {
            saveSettings()
        }
    }

    public func recordDetectedAccountEmail(_ email: String?, for providerId: String) {
        guard let trimmed = email?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty,
              let idx = settings.providers.firstIndex(where: { $0.id == providerId }),
              settings.providers[idx].accountEmail != trimmed else {
            return
        }
        settings.providers[idx].accountEmail = trimmed
        saveSettings()
    }

    private func clearDetectedAccountEmail(for providerId: String) {
        guard let idx = settings.providers.firstIndex(where: { $0.id == providerId }),
              settings.providers[idx].accountEmail != nil else {
            return
        }
        settings.providers[idx].accountEmail = nil
        saveSettings()
    }

    public func hasAnyProviderCredentials() async -> Bool {
        for provider in settings.providers where provider.isEnabled {
            if Self.hasStoredCredentials(for: provider, configStore: configStore) {
                return true
            }
            if provider.kind == .grok,
               await GrokWebFetcher.shared.hasGrokSessionCookies(for: provider.id) {
                return true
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

        await refreshCredentialStatus()

        let targetIds = enabledProviders.map(\.id)
        var anySucceeded = false
        await withTaskGroup(of: Bool.self) { group in
            for providerId in targetIds {
                group.addTask { @MainActor [weak self] in
                    guard let self else { return false }
                    return await self.performRefreshProvider(providerId)
                }
            }
            for await ok in group where ok {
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
            recordDetectedAccountEmail(snapshot.accountLabel, for: providerId)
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

        await refreshCredentialStatus()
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

    @discardableResult
    public func addAccount(
        kind: ProviderKind,
        accountLabel: String? = nil,
        zcodeRegion: ZCodeRegion? = nil
    ) -> ProviderConfig {
        let account = ProviderConfig.makeAccount(
            kind: kind,
            accountLabel: accountLabel,
            zcodeRegion: zcodeRegion
        )
        if let lastSameKindIndex = settings.providers.lastIndex(where: { $0.kind == kind }) {
            settings.providers.insert(account, at: lastSameKindIndex + 1)
        } else {
            settings.providers.append(account)
        }
        states[account.id] = .needsAuth
        saveSettings()
        return account
    }

    public func renameAccount(_ providerId: String, accountLabel: String?, name: String? = nil) {
        guard let idx = settings.providers.firstIndex(where: { $0.id == providerId }) else { return }
        let trimmedLabel = accountLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.providers[idx].accountLabel = (trimmedLabel?.isEmpty == false) ? trimmedLabel : nil
        if let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmedName.isEmpty {
            settings.providers[idx].name = trimmedName
        }
        saveSettings()
    }

    public func addProvider(_ newProvider: ProviderConfig, secret: String?) {
        if let lastSameKindIndex = settings.providers.lastIndex(where: { $0.kind == newProvider.kind }) {
            settings.providers.insert(newProvider, at: lastSameKindIndex + 1)
        } else {
            settings.providers.append(newProvider)
        }
        if let secret, !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recordSecretResult(configStore.setSecret(secret, for: newProvider.id))
        }
        states[newProvider.id] = Self.hasStoredCredentials(for: newProvider, configStore: configStore)
            ? .connected
            : .needsAuth
        saveSettings()
        if newProvider.isEnabled {
            Task {
                await refreshProvider(newProvider.id)
            }
        }
    }

    public func deleteProvider(_ providerId: String) {
        let existingKind = settings.providers.first(where: { $0.id == providerId })?.kind
        invalidateSession(for: providerId)
        settings.providers.removeAll { $0.id == providerId }
        if settings.menuBarProviderId == providerId {
            settings.menuBarProviderId = nil
        }
        snapshots.removeValue(forKey: providerId)
        states.removeValue(forKey: providerId)
        oauthEmails.removeValue(forKey: providerId)
        oauthConnectedIds.remove(providerId)
        grokWebCookieAccounts.remove(providerId)
        recordSecretResult(configStore.clearAllSecrets(for: providerId, kind: existingKind))
        if existingKind == .grok {
            Task {
                await GrokWebFetcher.shared.clearGrokSessionCookies(for: providerId)
            }
        }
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

    public func clearGrokSession(providerId: String) async {
        invalidateSession(for: providerId)
        recordSecretResult(GrokOAuthService.clearTokens(in: configStore, providerId: providerId))
        await GrokWebFetcher.shared.clearGrokSessionCookies(for: providerId)
        if let err = configStore.setSecret(nil, for: providerId) {
            recordSecretResult(err)
        }
        clearDetectedAccountEmail(for: providerId)
        snapshots.removeValue(forKey: providerId)
        configStore.saveCache(snapshots)
        states[providerId] = .needsAuth
        await refreshCredentialStatus()
    }

    public func clearChatGPTSession(providerId: String) async {
        invalidateSession(for: providerId)
        recordSecretResult(ChatGPTOAuthService.clearTokens(in: configStore, providerId: providerId))
        clearDetectedAccountEmail(for: providerId)
        snapshots.removeValue(forKey: providerId)
        configStore.saveCache(snapshots)
        states[providerId] = .needsAuth
        await refreshCredentialStatus()
    }

    public func clearGeminiSession(providerId: String) async {
        invalidateSession(for: providerId)
        recordSecretResult(AntigravityOAuthService.clearTokens(in: configStore, providerId: providerId))
        clearDetectedAccountEmail(for: providerId)
        snapshots.removeValue(forKey: providerId)
        configStore.saveCache(snapshots)
        states[providerId] = .needsAuth
        await refreshCredentialStatus()
    }

    public func clearClaudeSession(providerId: String) async {
        invalidateSession(for: providerId)
        recordSecretResult(ClaudeOAuthService.clearTokens(in: configStore, providerId: providerId))
        if let err = configStore.setSecret(nil, for: providerId) {
            recordSecretResult(err)
        }
        clearDetectedAccountEmail(for: providerId)
        snapshots.removeValue(forKey: providerId)
        configStore.saveCache(snapshots)
        states[providerId] = .needsAuth
        await refreshCredentialStatus()
    }

    public func applyClaudeWebCookieInput(_ rawInput: String, providerId: String) async -> String? {
        guard let cookie = ClaudeOAuthService.normalizedWebCookieHeader(from: rawInput) else {
            return "Не удалось распознать Cookie, sessionKey или команду cURL."
        }
        invalidateSession(for: providerId)
        let err = configStore.setSecret(cookie, for: providerId)
        recordSecretResult(err)
        if let err {
            return "Не удалось сохранить Cookie: \(err.localizedDescription)"
        }
        await refreshProvider(providerId)
        if case .connected = states[providerId] {
            return nil
        }
        if case .error(let msg) = states[providerId] {
            return msg
        }
        if case .needsAuth = states[providerId] {
            return "claude.ai отклонил сессию (проверьте sessionKey / Cookie)."
        }
        return nil
    }

    public func applyZCodeAPIKey(_ rawKey: String, providerId: String) async -> String? {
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

    public func clearZCodeSession(providerId: String) async {
        invalidateSession(for: providerId)
        recordSecretResult(configStore.setSecret(nil, for: providerId))
        snapshots.removeValue(forKey: providerId)
        configStore.saveCache(snapshots)
        states[providerId] = .needsAuth
    }

    public func importChatGPTFromCodexCLI(providerId: String) async -> String? {
        guard let tokens = ChatGPTOAuthService.readCodexCLICredentials() else {
            return "Учётные данные Codex CLI (~/.codex/auth.json) не найдены."
        }
        invalidateSession(for: providerId)
        let saveErr = ChatGPTOAuthService.saveTokens(tokens, to: configStore, providerId: providerId)
        recordSecretResult(saveErr)
        if let saveErr {
            return "Не удалось сохранить токен: \(saveErr.localizedDescription)"
        }
        recordDetectedAccountEmail(tokens.email, for: providerId)
        await refreshCredentialStatus()
        await refreshProvider(providerId)
        if case .connected = states[providerId] {
            return nil
        }
        if case .error(let msg) = states[providerId] {
            return msg
        }
        return "Токен Codex CLI импортирован, но ChatGPT требует повторного входа."
    }

    public func importClaudeFromClaudeCode(providerId: String) async -> String? {
        guard let tokens = ClaudeOAuthService.readClaudeCodeCredentials() else {
            return "Учётные данные Claude Code (~/.claude/.credentials.json) не найдены."
        }
        invalidateSession(for: providerId)
        let saveErr = ClaudeOAuthService.saveTokens(tokens, to: configStore, providerId: providerId)
        recordSecretResult(saveErr)
        if let saveErr {
            return "Не удалось сохранить токен: \(saveErr.localizedDescription)"
        }
        recordDetectedAccountEmail(tokens.email, for: providerId)
        await refreshCredentialStatus()
        await refreshProvider(providerId)
        if case .connected = states[providerId] {
            return nil
        }
        if case .error(let msg) = states[providerId] {
            return msg
        }
        return "Токен Claude Code импортирован, но Claude требует повторного входа."
    }

    public func useGrokCLI(for providerId: String) async -> String? {
        guard hasGrokCLIAuthOnDisk else {
            return "Grok CLI или ~/.grok/auth.json не найден."
        }
        if let idx = settings.providers.firstIndex(where: { $0.id == providerId }) {
            settings.providers[idx].grokAuthMode = .cli
            saveSettings()
        }
        await refreshProvider(providerId)
        if case .connected = states[providerId] {
            return nil
        }
        if case .error(let msg) = states[providerId] {
            return msg
        }
        return "Grok CLI подключён, но требует повторной авторизации."
    }

    public func importClaudeSessionFromKeychainFreeBrowsers(providerId: String) async -> BrowserSyncFeedback {
        let result = await Task.detached(priority: .userInitiated) {
            BrowserCookieReader.importClaudeKeychainFreeCookies()
        }.value

        switch result {
        case .success(_, let cookieHeader, let browserName):
            if let err = await applyClaudeWebCookieInput(cookieHeader, providerId: providerId) {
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

    public func importGrokSessionFromBrowser(preferred: BrowserKind, providerId: String) async -> BrowserSyncFeedback {
        let result = await Task.detached(priority: .userInitiated) {
            BrowserCookieReader.importGrokCookies(preferred: preferred)
        }.value

        switch result {
        case .success(let cookies, let cookieHeader, let browserName):
            invalidateSession(for: providerId)
            await GrokWebFetcher.shared.importCookies(cookies, for: providerId)
            recordSecretResult(configStore.setSecret(cookieHeader, for: providerId))
            await refreshCredentialStatus()
            await refreshProvider(providerId)
            if case .connected = states[providerId] {
                return .success(browserName: browserName)
            }
            if case .error(let msg) = states[providerId] {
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

    public func applyManualGrokCookieInput(_ rawInput: String, providerId: String) async -> String? {
        guard let extracted = CookieHeaderParser.extractCookieHeader(from: rawInput) else {
            return "Не удалось распознать Cookie или команду cURL."
        }
        invalidateSession(for: providerId)
        let err = configStore.setSecret(extracted, for: providerId)
        recordSecretResult(err)
        if let err {
            return "Не удалось сохранить Cookie: \(err.localizedDescription)"
        }
        await refreshProvider(providerId)
        if case .connected = states[providerId] {
            return nil
        }
        if case .error(let msg) = states[providerId] {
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
