import Foundation

public struct ChatGPTOAuthTokens: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date?
    public let accountId: String?
    public let email: String?

    public init(
        accessToken: String,
        refreshToken: String? = nil,
        expiresAt: Date? = nil,
        accountId: String? = nil,
        email: String? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.accountId = accountId
        self.email = email
    }
}

public enum ChatGPTOAuthService {
    public static let clientId = "app_EMoamEEZ73f0CkXaXp7hrann"
    public static let callbackPort: UInt16 = 1455
    public static let fallbackCallbackPort: UInt16 = 1457
    public static let callbackPath = "/auth/callback"
    public static let redirectURI = "http://127.0.0.1:1455/auth/callback"
    public static let fallbackRedirectURI = "http://127.0.0.1:1457/auth/callback"
    public static let authorizeEndpoint = "https://auth.openai.com/oauth/authorize"
    public static let tokenEndpoint = "https://auth.openai.com/oauth/token"
    public static let scope = "openid profile email offline_access api.connectors.read api.connectors.invoke"
    public static let usageURL = "https://chatgpt.com/backend-api/wham/usage"
    public static let legacyProviderId = "chatgpt"
    public static let secretKey = "chatgpt-oauth"
    private static let openAIAuthClaim = "https://api.openai.com/auth"

    public static func secretKey(for providerId: String) -> String {
        providerId == legacyProviderId ? secretKey : "\(secretKey).\(providerId)"
    }

    public static func redirectURI(forPort port: UInt16) -> String {
        "http://127.0.0.1:\(port)\(callbackPath)"
    }

    public static func buildAuthorizationURL(state: String, codeChallenge: String, redirectURI: String) -> URL? {
        guard var comps = URLComponents(string: authorizeEndpoint) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "id_token_add_organizations", value: "true"),
            URLQueryItem(name: "codex_cli_simplified_flow", value: "true"),
            URLQueryItem(name: "originator", value: "ai-limits")
        ]
        return comps.url
    }

    public static func parseCallbackRequestTarget(_ rawHTTPRequest: String) -> (code: String?, state: String?, error: String?)? {
        LoopbackOAuthServer.parseCallbackRequestTarget(rawHTTPRequest, pathPrefix: callbackPath)
    }

    public static func loadTokens(from configStore: ConfigStore, providerId: String = legacyProviderId) -> ChatGPTOAuthTokens? {
        guard let raw = configStore.secret(for: secretKey(for: providerId)),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(ChatGPTOAuthTokens.self, from: data)
    }

    @discardableResult
    public static func saveTokens(_ tokens: ChatGPTOAuthTokens, to configStore: ConfigStore, providerId: String = legacyProviderId) -> Error? {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(tokens),
           let str = String(data: data, encoding: .utf8) {
            return configStore.setSecret(str, for: secretKey(for: providerId))
        }
        return nil
    }

    @discardableResult
    public static func clearTokens(in configStore: ConfigStore, providerId: String = legacyProviderId) -> Error? {
        configStore.setSecret(nil, for: secretKey(for: providerId))
    }

    /// Deprecated automatic import hook kept as a no-op; use `importFromCodexCLI(configStore:)` explicitly.
    public static func importCodexAuthIfNeeded(configStore: ConfigStore) {
        _ = configStore
    }

    public static func readCodexCLICredentials() -> ChatGPTOAuthTokens? {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/auth.json")
        guard let data = try? Data(contentsOf: path),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let tokensDict = (root["tokens"] as? [String: Any]) ?? root
        guard let accessToken = tokensDict["access_token"] as? String, !accessToken.isEmpty else {
            return nil
        }
        let refreshToken = (tokensDict["refresh_token"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let idToken = tokensDict["id_token"] as? String
        let accountId = (tokensDict["account_id"] as? String) ?? decodeAccountIdFromIdToken(idToken)
        let email = decodeEmailFromJWT(idToken)
        return ChatGPTOAuthTokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
            accountId: accountId,
            email: email
        )
    }

    public static func hasCodexCredentialsOnDisk() -> Bool {
        readCodexCLICredentials() != nil
    }

    @discardableResult
    public static func importFromCodexCLI(configStore: ConfigStore, providerId: String = legacyProviderId) -> Bool {
        guard let tokens = readCodexCLICredentials() else { return false }
        return saveTokens(tokens, to: configStore, providerId: providerId) == nil
    }

    public static func decodeJWTPayload(_ jwt: String?) -> [String: Any]? {
        guard let jwt else { return nil }
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payloadB64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = payloadB64.count % 4
        if rem > 0 {
            payloadB64 += String(repeating: "=", count: 4 - rem)
        }
        guard let data = Data(base64Encoded: payloadB64),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return dict
    }

    public static func decodeEmailFromJWT(_ jwt: String?) -> String? {
        guard let dict = decodeJWTPayload(jwt) else { return nil }
        if let email = dict["email"] as? String, !email.isEmpty {
            return email
        }
        return nil
    }

    public static func decodeAccountIdFromIdToken(_ idToken: String?) -> String? {
        guard let dict = decodeJWTPayload(idToken),
              let auth = dict[openAIAuthClaim] as? [String: Any] else {
            return nil
        }
        if let accountId = auth["chatgpt_account_id"] as? String, !accountId.isEmpty {
            return accountId
        }
        return nil
    }

    public static func startBrowserLogin(
        configStore: ConfigStore,
        providerId: String = legacyProviderId,
        session: GrokOAuthSession? = nil,
        onOpenURL: @escaping @Sendable (URL) -> Void,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> Result<ChatGPTOAuthTokens, Error> {
        onStatus("Подготовка OAuth авторизации...")
        let pkce = PKCE.generate()
        let expectedState = PKCE.generateState()

        let ports: [UInt16] = [callbackPort, fallbackCallbackPort]
        var lastBindError: Error?

        for port in ports {
            let redirect = redirectURI(forPort: port)
            guard let authURL = buildAuthorizationURL(
                state: expectedState,
                codeChallenge: pkce.challenge,
                redirectURI: redirect
            ) else {
                return .failure(NSError(domain: "ChatGPTOAuthService", code: -1, userInfo: [
                    NSLocalizedDescriptionKey: "Не удалось сформировать OAuth URL"
                ]))
            }

            let server = LoopbackOAuthServer(port: port)
            let callbackResult: Result<(code: String?, state: String?, error: String?), Error> = await withCheckedContinuation { continuation in
                let lock = NSLock()
                var resumed = false
                var timeoutWork: DispatchWorkItem?

                @Sendable func finishOnce(_ res: Result<(code: String?, state: String?, error: String?), Error>) {
                    lock.lock()
                    if resumed {
                        lock.unlock()
                        return
                    }
                    resumed = true
                    timeoutWork?.cancel()
                    timeoutWork = nil
                    lock.unlock()
                    server.stop()
                    continuation.resume(returning: res)
                }

                session?.attach(server: server) {
                    finishOnce(.failure(NSError(domain: "ChatGPTOAuthService", code: -999, userInfo: [
                        NSLocalizedDescriptionKey: "Авторизация отменена."
                    ])))
                }

                do {
                    try server.start(pathPrefix: callbackPath) { res in
                        finishOnce(res)
                    }
                } catch {
                    finishOnce(.failure(error))
                    return
                }

                let work = DispatchWorkItem {
                    finishOnce(.failure(NSError(domain: "ChatGPTOAuthService", code: -1001, userInfo: [
                        NSLocalizedDescriptionKey: "Время ожидания входа в браузере истекло (180с)."
                    ])))
                }
                lock.lock()
                timeoutWork = work
                lock.unlock()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 180, execute: work)

                onOpenURL(authURL)
                onStatus("Подтвердите вход в открывшемся браузере...")
            }

            switch callbackResult {
            case .failure(let err):
                let nsErr = err as NSError
                if nsErr.domain == "LoopbackOAuthServer" && ports.count > 1 && port == callbackPort {
                    lastBindError = err
                    continue
                }
                return .failure(err)
            case .success(let payload):
                if let errorMsg = payload.error {
                    return .failure(NSError(domain: "ChatGPTOAuthService", code: -2, userInfo: [
                        NSLocalizedDescriptionKey: "OpenAI вернул ошибку: \(errorMsg)"
                    ]))
                }
                guard payload.state == expectedState else {
                    return .failure(NSError(domain: "ChatGPTOAuthService", code: -3, userInfo: [
                        NSLocalizedDescriptionKey: "Несовпадение OAuth state — попробуйте войти заново."
                    ]))
                }
                guard let code = payload.code, !code.isEmpty else {
                    return .failure(NSError(domain: "ChatGPTOAuthService", code: -4, userInfo: [
                        NSLocalizedDescriptionKey: "OpenAI не передал код авторизации."
                    ]))
                }

                onStatus("Обмен кода на токен подписки...")
                let exchangeResult = await exchangeCodeForTokens(
                    code: code,
                    codeVerifier: pkce.verifier,
                    redirectURI: redirect
                )
                if case .success(let tokens) = exchangeResult {
                    saveTokens(tokens, to: configStore, providerId: providerId)
                }
                return exchangeResult
            }
        }

        if let lastBindError {
            return .failure(lastBindError)
        }
        return .failure(NSError(domain: "ChatGPTOAuthService", code: -1, userInfo: [
            NSLocalizedDescriptionKey: "Не удалось запустить локальный OAuth callback"
        ]))
    }

    private static func exchangeCodeForTokens(
        code: String,
        codeVerifier: String,
        redirectURI: String
    ) async -> Result<ChatGPTOAuthTokens, Error> {
        let params: [(String, String)] = [
            ("grant_type", "authorization_code"),
            ("client_id", clientId),
            ("code", code),
            ("redirect_uri", redirectURI),
            ("code_verifier", codeVerifier)
        ]
        return await performTokenRequest(params: params, fallbackRefreshToken: nil, fallbackAccountId: nil, fallbackEmail: nil)
    }

    public static func refreshTokens(
        _ tokens: ChatGPTOAuthTokens,
        configStore: ConfigStore,
        providerId: String = legacyProviderId
    ) async -> ChatGPTOAuthTokens? {
        guard let refreshToken = tokens.refreshToken, !refreshToken.isEmpty else {
            return nil
        }
        let params: [(String, String)] = [
            ("grant_type", "refresh_token"),
            ("client_id", clientId),
            ("refresh_token", refreshToken)
        ]
        let res = await performTokenRequest(
            params: params,
            fallbackRefreshToken: refreshToken,
            fallbackAccountId: tokens.accountId,
            fallbackEmail: tokens.email
        )
        if case .success(let updated) = res {
            guard loadTokens(from: configStore, providerId: providerId)?.refreshToken == tokens.refreshToken else {
                return nil
            }
            saveTokens(updated, to: configStore, providerId: providerId)
            return updated
        }
        return nil
    }

    private static func performTokenRequest(
        params: [(String, String)],
        fallbackRefreshToken: String?,
        fallbackAccountId: String?,
        fallbackEmail: String?
    ) async -> Result<ChatGPTOAuthTokens, Error> {
        guard let url = URL(string: tokenEndpoint) else {
            return .failure(NSError(domain: "ChatGPTOAuthService", code: -5, userInfo: [
                NSLocalizedDescriptionKey: "Неверный token endpoint"
            ]))
        }

        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = formURLEncoded(params).data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                return .failure(NSError(domain: "ChatGPTOAuthService", code: status, userInfo: [
                    NSLocalizedDescriptionKey: "Token endpoint вернул не-JSON (HTTP \(status)): \(String(raw.prefix(200)))"
                ]))
            }
            if status < 200 || status >= 300 {
                let errDesc = (json["error_description"] as? String) ?? (json["error"] as? String) ?? "HTTP \(status)"
                return .failure(NSError(domain: "ChatGPTOAuthService", code: status, userInfo: [
                    NSLocalizedDescriptionKey: "Ошибка OAuth токена: \(errDesc)"
                ]))
            }
            guard let accessToken = json["access_token"] as? String, !accessToken.isEmpty else {
                return .failure(NSError(domain: "ChatGPTOAuthService", code: status, userInfo: [
                    NSLocalizedDescriptionKey: "Ответ OAuth не содержит access_token"
                ]))
            }
            let refreshToken = (json["refresh_token"] as? String) ?? fallbackRefreshToken
            let expiresIn = Formatting.parseDouble(json["expires_in"])
            let expiresAt = expiresIn.map { Date().addingTimeInterval($0) }
            let idToken = json["id_token"] as? String
            let accountId = decodeAccountIdFromIdToken(idToken)
                ?? (json["account_id"] as? String)
                ?? fallbackAccountId
            let email = decodeEmailFromJWT(idToken) ?? fallbackEmail

            return .success(ChatGPTOAuthTokens(
                accessToken: accessToken,
                refreshToken: refreshToken,
                expiresAt: expiresAt,
                accountId: accountId,
                email: email
            ))
        } catch {
            return .failure(error)
        }
    }

    private static func formURLEncoded(_ params: [(String, String)]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }

    public static func fetchUsage(configStore: ConfigStore, providerId: String = legacyProviderId) async -> UsageFetchResult {
        guard var tokens = loadTokens(from: configStore, providerId: providerId) else {
            return .needsAuth(reason: "Войдите в ChatGPT через браузер (OAuth)")
        }

        if let expiresAt = tokens.expiresAt, expiresAt.timeIntervalSinceNow < 60 {
            if let refreshed = await refreshTokens(tokens, configStore: configStore, providerId: providerId) {
                tokens = refreshed
            }
        }

        let firstAttempt = await performWhamUsageRequest(tokens: tokens, providerId: providerId)
        switch firstAttempt {
        case .unauthorized:
            if let refreshed = await refreshTokens(tokens, configStore: configStore, providerId: providerId) {
                let retry = await performWhamUsageRequest(tokens: refreshed, providerId: providerId)
                switch retry {
                case .success(let snapshot):
                    return .success(snapshot)
                case .unauthorized:
                    return .needsAuth(reason: "Сессия ChatGPT OAuth истекла — войдите заново")
                case .failure(let msg, let raw):
                    return .failure(msg, rawDebug: raw)
                case .missingAccountId:
                    return .needsAuth(reason: "Не найден ChatGPT Account Id — войдите заново")
                }
            }
            return .needsAuth(reason: "Сессия ChatGPT OAuth истекла — войдите заново")

        case .success(let snapshot):
            return .success(snapshot)

        case .failure(let msg, let raw):
            return .failure(msg, rawDebug: raw)

        case .missingAccountId:
            return .needsAuth(reason: "Не найден ChatGPT Account Id — войдите заново")
        }
    }

    private enum WhamCallResult {
        case success(UsageSnapshot)
        case unauthorized
        case missingAccountId
        case failure(String, rawDebug: String?)
    }

    private static func performWhamUsageRequest(tokens: ChatGPTOAuthTokens, providerId: String) async -> WhamCallResult {
        guard let accountId = tokens.accountId, !accountId.isEmpty else {
            return .missingAccountId
        }
        guard let url = URL(string: usageURL) else {
            return .failure("Неверный usage URL", rawDebug: nil)
        }

        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("Bearer \(tokens.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(accountId, forHTTPHeaderField: "ChatGPT-Account-Id")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let rawText = String(data: data, encoding: .utf8) ?? ""

            if status == 401 || status == 403 {
                return .unauthorized
            }
            guard status >= 200 && status < 300 else {
                return .failure("Wham usage HTTP \(status)", rawDebug: rawText)
            }
            guard let json = try? JSONSerialization.jsonObject(with: data) else {
                return .failure("Ответ wham/usage не является валидным JSON", rawDebug: rawText)
            }

            let accountFallback = tokens.email
            if let snapshot = ChatGPTUsageParser.parseWhamUsage(
                json: json,
                rawJSON: rawText,
                accountFallback: accountFallback,
                providerId: providerId
            ) {
                return .success(snapshot)
            }
            return .failure("Ответ ChatGPT не содержит распознанных лимитов", rawDebug: rawText)
        } catch {
            return .failure("Сетевая ошибка: \(error.localizedDescription)", rawDebug: nil)
        }
    }
}