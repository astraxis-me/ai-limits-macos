import Foundation

public struct ClaudeProvider: UsageProvider {
    public let config: ProviderConfig
    private let configStore: ConfigStore

    public init(config: ProviderConfig, configStore: ConfigStore) {
        self.config = config
        self.configStore = configStore
    }

    public func fetchUsage() async -> UsageFetchResult {
        await ClaudeOAuthService.fetchUsage(configStore: configStore, providerId: config.id)
    }
}
