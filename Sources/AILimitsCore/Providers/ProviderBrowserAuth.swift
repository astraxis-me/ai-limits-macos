import Foundation

public struct BrowserAuthLoginResult: Sendable, Equatable {
    public let email: String?

    public init(email: String? = nil) {
        self.email = email
    }
}

public enum ProviderBrowserAuth {
  public static func start(
    providerId: String,
    kind: ProviderKind,
    configStore: ConfigStore,
    session: GrokOAuthSession?,
    onOpenURL: @escaping @Sendable (URL) -> Void,
    onStatus: @escaping @Sendable (String) -> Void
  ) async -> Result<BrowserAuthLoginResult?, Error> {
    switch kind {
    case .grok:
      let loginSession = session ?? GrokOAuthSession()
      let result = await GrokOAuthService.startBrowserLogin(
        configStore: configStore,
        providerId: providerId,
        session: loginSession,
        onOpenURL: onOpenURL,
        onStatus: onStatus
      )
      switch result {
      case .success(let tokens):
        return .success(BrowserAuthLoginResult(email: tokens.email))
      case .failure(let error):
        return .failure(error)
      }
    case .chatgpt:
      let loginSession = session ?? GrokOAuthSession()
      let result = await ChatGPTOAuthService.startBrowserLogin(
        configStore: configStore,
        providerId: providerId,
        session: loginSession,
        onOpenURL: onOpenURL,
        onStatus: onStatus
      )
      switch result {
      case .success(let tokens):
        return .success(BrowserAuthLoginResult(email: tokens.email))
      case .failure(let error):
        return .failure(error)
      }
    case .geminiAntigravity:
      let loginSession = session ?? GrokOAuthSession()
      let result = await AntigravityOAuthService.startBrowserLogin(
        configStore: configStore,
        providerId: providerId,
        session: loginSession,
        onOpenURL: onOpenURL,
        onStatus: onStatus
      )
      switch result {
      case .success(let tokens):
        return .success(BrowserAuthLoginResult(email: tokens.email))
      case .failure(let error):
        return .failure(error)
      }
    case .claude:
      let loginSession = session ?? GrokOAuthSession()
      let result = await ClaudeOAuthService.startBrowserLogin(
        configStore: configStore,
        providerId: providerId,
        session: loginSession,
        onOpenURL: onOpenURL,
        onStatus: onStatus
      )
      switch result {
      case .success(let tokens):
        return .success(BrowserAuthLoginResult(email: tokens.email))
      case .failure(let error):
        return .failure(error)
      }
    case .zcode:
      return .failure(
        NSError(
          domain: "ProviderBrowserAuth",
          code: 3,
          userInfo: [
            NSLocalizedDescriptionKey: "Для ZCode введите API-ключ Z.ai в настройках провайдера",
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