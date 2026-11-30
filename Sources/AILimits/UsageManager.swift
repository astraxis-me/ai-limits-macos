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

    public let configStore: ConfigStore
    private var refreshTimer: Timer?

    public var onOpenWebAuth: ((String) -> Void)?
    public var onOpenSettings: (() -> Void)?
    public var onWidgetSettingsChanged: (() -> Void)?

    public init(configStore: ConfigStore = ConfigStore()) {
        self.configStore = configStore
        let loadedSettings = configStore.loadSettings()
        self.settings = loadedSettings
        self.snapshots = configStore.loadCache()

        for provider in loadedSettings.providers {
            if snapshots[provider.id] != nil {
                states[provider.id] = .connected
            } else {
                states[provider.id] = .needsAuth
            }
        }

        Task {
            await refreshGrokCookieStatus()
        }
        startAutoRefreshTimer()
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
        if hasClaudeOAuthTokens || ClaudeOAuthService.hasClaudeCodeCredentialsOnDisk() {
            return true
        }
        for provider in settings.providers where provider.isEnabled {
            switch provider.kind {
            case .customHTTP, .customScript:
                if configStore.secret(for: provider.id) != nil {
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

    public func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        await refreshGrokCookieStatus()

        for provider in settings.providers where provider.isEnabled {
            await refreshProvider(provider.id)
        }
        lastRefreshDate = Date()
    }

    public func refreshProvider(_ providerId: String) async {
        guard let config = settings.providers.first(where: { $0.id == providerId }) else { return }
        states[providerId] = .loading

        let adapter = ProviderFactory.makeProvider(for: config, configStore: configStore)
        let result = await adapter.fetchUsage()

        switch result {
        case .success(let snapshot):
            snapshots[providerId] = snapshot
            states[providerId] = .connected
            configStore.saveCache(snapshots)
        case .needsAuth(let reason):
            // Keep last good Grok/etc. snapshot visible; only show connect CTA when empty.
            if snapshots[providerId] == nil {
                states[providerId] = .needsAuth
            } else {
                states[providerId] = .connected
            }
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
            configStore.setSecret(secret, for: newProvider.id)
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
        settings.providers.removeAll { $0.id == providerId }
        snapshots.removeValue(forKey: providerId)
        states.removeValue(forKey: providerId)
        configStore.setSecret(nil, for: providerId)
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
        GrokOAuthService.clearTokens(in: configStore)
        await GrokWebFetcher.shared.clearGrokSessionCookies()
        configStore.setSecret(nil, for: "grok")
        snapshots.removeValue(forKey: "grok")
        configStore.saveCache(snapshots)
        states["grok"] = .needsAuth
        await refreshGrokCookieStatus()
    }

    public func clearChatGPTSession() async {
        ChatGPTOAuthService.clearTokens(in: configStore)
        snapshots.removeValue(forKey: "chatgpt")
        configStore.saveCache(snapshots)
        states["chatgpt"] = .needsAuth
        await refreshGrokCookieStatus()
    }

    public func clearGeminiSession() async {
        AntigravityOAuthService.clearTokens(in: configStore)
        snapshots.removeValue(forKey: "gemini-antigravity")
        configStore.saveCache(snapshots)
        states["gemini-antigravity"] = .needsAuth
        await refreshGrokCookieStatus()
    }

    public func clearClaudeSession() async {
        ClaudeOAuthService.clearTokens(in: configStore)
        snapshots.removeValue(forKey: "claude")
        configStore.saveCache(snapshots)
        states["claude"] = .needsAuth
        await refreshGrokCookieStatus()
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
            await GrokWebFetcher.shared.importCookies(cookies)
            configStore.setSecret(cookieHeader, for: "grok")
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
        configStore.setSecret(extracted, for: "grok")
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
