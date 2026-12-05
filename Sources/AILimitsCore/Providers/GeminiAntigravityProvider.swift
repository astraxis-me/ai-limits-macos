import Foundation

public struct GeminiAntigravityProvider: UsageProvider {
    public let config: ProviderConfig
    private let configStore: ConfigStore

    public init(config: ProviderConfig, configStore: ConfigStore) {
        self.config = config
        self.configStore = configStore
    }

    public func fetchUsage() async -> UsageFetchResult {
        await AntigravityOAuthService.fetchUsage(configStore: configStore, providerId: config.id)
    }
}