import Foundation

public struct GeminiAntigravityProvider: UsageProvider {
    public let config: ProviderConfig

    public init(config: ProviderConfig) {
        self.config = config
    }

    public func fetchUsage() async -> UsageFetchResult {
        return .planned(note: "Подключим на шаге 3: Gemini / Antigravity")
    }
}
