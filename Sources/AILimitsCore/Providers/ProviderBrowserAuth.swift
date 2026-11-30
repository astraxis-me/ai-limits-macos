import Foundation

public enum ProviderBrowserAuth {
  public static func start(
    providerId _: String,
    kind: ProviderKind,
    configStore: ConfigStore,
    session: GrokOAuthSession?,
    onOpenURL: @escaping @Sendable (URL) -> Void,
    onStatus: @escaping @Sendable (String) -> Void
  ) async -> Result<GrokOAuthTokens?, Error> {
    switch kind {
    case .grok:
      let loginSession = session ?? GrokOAuthSession()
      let result = await GrokOAuthService.startBrowserLogin(
        configStore: configStore,
        session: loginSession,
        onOpenURL: onOpenURL,
        onStatus: onStatus
      )
      switch result {
      case .success(let tokens):
        return .success(tokens)
      case .failure(let error):
        return .failure(error)
      }
    case .chatgpt, .geminiAntigravity:
      return .failure(
        NSError(
          domain: "ProviderBrowserAuth",
          code: 1,
          userInfo: [
            NSLocalizedDescriptionKey: "Подключение этого провайдера появится в следующем шаге",
          ]
        )
      )
    case .customHTTP, .customScript:
      return .failure(
        NSError(
          domain: "ProviderBrowserAuth",
          code: 2,
          userInfo: [
            NSLocalizedDescriptionKey: "Провайдер пока не подключён",
          ]
        )
      )
    }
  }
}