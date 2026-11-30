import Foundation

public struct ChatGPTProvider: UsageProvider {
    public let config: ProviderConfig

    public init(config: ProviderConfig) {
        self.config = config
    }

    public func fetchUsage() async -> UsageFetchResult {
        let codexAuth = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/auth.json")
        if FileManager.default.fileExists(atPath: codexAuth.path) {
            return .planned(note: "Найден ~/.codex/auth.json — подключим на шаге 2 (5ч + неделя)")
        }
        return .planned(note: "Подключим на шаге 2: ChatGPT / Codex (5ч + неделя)")
    }
}

public struct GeminiAntigravityProvider: UsageProvider {
    public let config: ProviderConfig

    public init(config: ProviderConfig) {
        self.config = config
    }

    public func fetchUsage() async -> UsageFetchResult {
        return .planned(note: "Подключим на шаге 3: Gemini / Antigravity")
    }
}
