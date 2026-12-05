import Foundation

public struct GrokProvider: UsageProvider {
    public let config: ProviderConfig
    private let configStore: ConfigStore

    public init(config: ProviderConfig, configStore: ConfigStore) {
        self.config = config
        self.configStore = configStore
    }

    public func fetchUsage() async -> UsageFetchResult {
        let mode = config.grokAuthMode ?? .auto
        let manualCookie = configStore.secret(for: config.id)

        switch mode {
        case .cli:
            return await GrokCLISource.fetchUsage(providerId: config.id)

        case .webSession:
            if GrokOAuthService.loadTokens(from: configStore, providerId: config.id) != nil {
                return await GrokOAuthService.fetchBillingUsage(configStore: configStore, providerId: config.id)
            }
            if let manualCookie, !manualCookie.isEmpty {
                return await GrokWebFetcher.shared.fetchWithManualCookie(cookieHeader: manualCookie, providerId: config.id)
            }
            return .needsAuth(reason: "Нажмите «Подключить» и войдите в браузере")

        case .manualCookie:
            guard let manualCookie, !manualCookie.isEmpty else {
                return .needsAuth(reason: "Вставьте cURL или Cookie с grok.com в настройках провайдера")
            }
            return await GrokWebFetcher.shared.fetchWithManualCookie(cookieHeader: manualCookie, providerId: config.id)

        case .auto:
            // 1. Native browser OAuth (zero CLI, zero cookies/permissions needed)
            if GrokOAuthService.loadTokens(from: configStore, providerId: config.id) != nil {
                let oauthResult = await GrokOAuthService.fetchBillingUsage(configStore: configStore, providerId: config.id)
                if case .success = oauthResult {
                    return oauthResult
                }
                if case .failure = oauthResult {
                    return oauthResult
                }
            }

            // 2. Passive Grok CLI fallback if already configured on disk
            if GrokCLISource.loadIdentity() != nil && GrokCLISource.findGrokExecutable() != nil {
                let cliResult = await GrokCLISource.fetchUsage(providerId: config.id)
                if case .success = cliResult {
                    return cliResult
                }
            }

            // 3. Imported WebKit cookies if present
            let hasCookies = await GrokWebFetcher.shared.hasGrokSessionCookies(for: config.id)
            if hasCookies {
                let webResult = await GrokWebFetcher.shared.fetchUsageFromWebSession(providerId: config.id)
                if case .success = webResult {
                    return webResult
                }
            }

            // 4. Manual Cookie / cURL fallback
            if let manualCookie, !manualCookie.isEmpty {
                return await GrokWebFetcher.shared.fetchWithManualCookie(cookieHeader: manualCookie, providerId: config.id)
            }

            return .needsAuth(reason: "Войдите в Grok через браузер")
        }
    }
}
