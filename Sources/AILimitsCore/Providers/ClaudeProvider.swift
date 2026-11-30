import Foundation

/// Placeholder until Claude / Anthropic browser OAuth + usage API is wired.
public struct ClaudeProvider: UsageProvider {
    public let config: ProviderConfig

    public init(config: ProviderConfig, configStore: ConfigStore) {
        self.config = config
        _ = configStore
    }

    public func fetchUsage() async -> UsageFetchResult {
        .planned(note: "Подключение Claude появится после подписки — следите за обновлениями")
    }
}
