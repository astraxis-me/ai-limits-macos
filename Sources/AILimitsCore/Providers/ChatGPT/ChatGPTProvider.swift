import Foundation

public struct ChatGPTProvider: UsageProvider {
    public let config: ProviderConfig
    private let configStore: ConfigStore

    public init(config: ProviderConfig, configStore: ConfigStore) {
        self.config = config
        self.configStore = configStore
    }

    public func fetchUsage() async -> UsageFetchResult {
        ChatGPTOAuthService.importCodexAuthIfNeeded(configStore: configStore)
        guard ChatGPTOAuthService.loadTokens(from: configStore, providerId: config.id) != nil else {
            return .needsAuth(reason: "Войдите в ChatGPT через браузер")
        }
        return await ChatGPTOAuthService.fetchUsage(configStore: configStore, providerId: config.id)
    }
}