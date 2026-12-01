import Foundation

public enum ProviderFactory {
    public static func makeProvider(for config: ProviderConfig, configStore: ConfigStore) -> any UsageProvider {
        switch config.kind {
        case .grok:
            return GrokProvider(config: config, configStore: configStore)
        case .chatgpt:
            return ChatGPTProvider(config: config, configStore: configStore)
        case .geminiAntigravity:
            return GeminiAntigravityProvider(config: config, configStore: configStore)
        case .claude:
            return ClaudeProvider(config: config, configStore: configStore)
        case .zcode:
            return ZCodeProvider(config: config, configStore: configStore)
        case .customHTTP:
            return CustomHTTPProvider(config: config, configStore: configStore)
        case .customScript:
            return CustomScriptProvider(config: config)
        }
    }
}
