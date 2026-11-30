import Foundation
import Security

public struct ClaudeOAuthTokens: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date?
    public let email: String?
    public let subscriptionType: String?

    public init(
        accessToken: String,
        refreshToken: String? = nil,
        expiresAt: Date? = nil,
        email: String? = nil,
        subscriptionType: String? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.email = email
        self.subscriptionType = subscriptionType
    }
}

public enum ClaudeOAuthService {
    /// Public Claude Code OAuth client (PKCE, no confidential secret).
    public static let clientId = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"
    public static let authorizeEndpoint = "https://claude.ai/oauth/authorize"
    public static let tokenEndpoint = "https://platform.claude.com/v1/oauth/token"
    public static let redirectURI = "https://console.anthropic.com/oauth/code/callback"
    public static let usageURL = "https://api.anthropic.com/api/oauth/usage"
    public static let usageBetaHeader = "oauth-2025-04-20"
    public static let scope = "org:create_api_key user:profile user:inference user:sessions:claude_code user:mcp_servers user:file_upload"
    public static let secretKey = "claude-oauth"
    public static let keychainService = "Claude Code-credentials"

    public static func buildAuthorizationURL(state: String, codeChallenge: String) -> URL? {
        guard var comps = URLComponents(string: authorizeEndpoint) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "code", value: "true"),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state)
        ]
        return comps.url
    }

    public static func loadTokens(from configStore: ConfigStore) -> ClaudeOAuthTokens? {
        guard let raw = configStore.secret(for: secretKey),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(ClaudeOAuthTokens.self, from: data)
    }

    public static func saveTokens(_ tokens: ClaudeOAuthTokens, to configStore: ConfigStore) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(tokens),
           let str = String(data: data, encoding: .utf8) {
            configStore.setSecret(str, for: secretKey)
        }
    }

    public static func clearTokens(in configStore: ConfigStore) {
        configStore.setSecret(nil, for: secretKey)
    }

    /// Import from Claude Code Keychain / `~/.claude/.credentials.json` when app has no tokens yet.
    public static func importClaudeCodeAuthIfNeeded(configStore: ConfigStore) {
        guard loadTokens(from: configStore) == nil else { return }
        guard let imported = readClaudeCodeCredentials() else { return }
        saveTokens(imported, to: configStore)
    }

    public static func hasClaudeCodeCredentialsOnDisk() -> Bool {
        readClaudeCodeCredentials() != nil
    }

    public static func readClaudeCodeCredentials() -> ClaudeOAuthTokens? {
        if let data = readKeychainCredentialsData(),
           let tokens = parseClaudeCodeCredentialsJSON(data) {
            return tokens
        }
        let fileURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/.credentials.json")
        guard let data = try? Data(contentsOf: fileURL),
              let tokens = parseClaudeCodeCredentialsJSON(data) else {
            return nil
        }
        return tokens
    }

    public static func parseClaudeCodeCredentialsJSON(_ data: Data) -> ClaudeOAuthTokens? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let oauth = (root["claudeAiOauth"] as? [String: Any]) ?? root
        guard let access = oauth["accessToken"] as? String, !access.isEmpty else {
            return nil
        }
        let refresh = oauth["refreshToken"] as? String
        let subscription = oauth["subscriptionType"] as? String
        var expiresAt: Date?
        if let ms = Formatting.parseDouble(oauth["expiresAt"]) {
            // Claude Code stores epoch milliseconds.
            expiresAt = Date(timeIntervalSince1970: ms > 10_000_000_000 ? ms / 1000.0 : ms)
        }
        return ClaudeOAuthTokens(
            accessToken: access,
            refreshToken: (refresh?.isEmpty == false) ? refresh : nil,
            expiresAt: expiresAt,
            subscriptionType: subscription
        )
    }

    private static func readKeychainCredentialsData() -> Data? {
        let accounts = [NSUserName(), ProcessInfo.processInfo.userName, ""]
        for account in accounts {
            var query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: keychainService,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            if !account.isEmpty {
                query[kSecAttrAccount as String] = account
            }
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            if status == errSecSuccess, let data = item as? Data, !data.isEmpty {
                return data
            }
        }
        return nil
    }

    /// Split `authorization_code#state` from the Anthropic callback page.
    public static func parsePastedAuthorizationPayload(_ raw: String, expectedState: String) -> Result<(code: String, state: String?), Error> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(NSError(domain: "ClaudeOAuthService", code: -10, userInfo: [
                NSLocalizedDescriptionKey: "Вставьте код авторизации со страницы Anthropic."
            ]))
        }

        var codePart = trimmed
        var statePart: String?
        if let hash = trimmed.firstIndex(of: "#") {
            codePart = String(trimmed[..<hash])
            statePart = String(trimmed[trimmed.index(after: hash)...])
        } else if let amp = trimmed.range(of: "&state=") {
            // Rare: full query string paste
            let before = String(trimmed[..<amp.lowerBound])
            if before.hasPrefix("code=") {
                codePart = String(before.dropFirst(5))
            } else {
                codePart = before
            }
            statePart = String(trimmed[amp.upperBound...])
        }

        codePart = codePart.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !codePart.isEmpty else {
            return .failure(NSError(domain: "ClaudeOAuthService", code: -11, userInfo: [
                NSLocalizedDescriptionKey: "Не удалось распознать код авторизации."
            ]))
        }

        if let statePart, !statePart.isEmpty, statePart != expectedState {
            return .failure(NSError(domain: "ClaudeOAuthService", code: -3, userInfo: [
                NSLocalizedDescriptionKey: "Несовпадение OAuth state — откройте вход заново."
            ]))
        }
        return .success((code: codePart, state: statePart))
    }

    public static func startBrowserLogin(
        configStore: ConfigStore,
        session: GrokOAuthSession? = nil,
        onOpenURL: @escaping @Sendable (URL) -> Void,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> Result<ClaudeOAuthTokens, Error> {
        onStatus("Подготовка OAuth авторизации Claude...")
        let pkce = PKCE.generate()
        let expectedState = PKCE.generateState()
        guard let authURL = buildAuthorizationURL(state: expectedState, codeChallenge: pkce.challenge) else {
            return .failure(NSError(domain: "ClaudeOAuthService", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Не удалось сформировать OAuth URL"
            ]))
        }

        guard let session else {
            return .failure(NSError(domain: "ClaudeOAuthService", code: -12, userInfo: [
                NSLocalizedDescriptionKey: "Нет активной OAuth-сессии для вставки кода."
            ]))
        }

        onOpenURL(authURL)
        onStatus("Войдите в Claude, затем скопируйте код со страницы и вставьте его сюда.")

        let pasteResult = await session.waitForManualAuthorizationCode {
            // cancel path handled by session
        }

        switch pasteResult {
        case .failure(let error):
            return .failure(error)
        case .success(let pasted):
            switch parsePastedAuthorizationPayload(pasted, expectedState: expectedState) {
            case .failure(let error):
                return .failure(error)
            case .success(let payload):
                onStatus("Обмен кода на токен Claude...")
                let exchange = await exchangeCodeForTokens(code: payload.code, codeVerifier: pkce.verifier, state: expectedState)
                if case .success(let tokens) = exchange {
                    saveTokens(tokens, to: configStore)
                }
                return exchange
            }
        }
    }

    private static func exchangeCodeForTokens(
        code: String,
        codeVerifier: String,
        state: String
    ) async -> Result<ClaudeOAuthTokens, Error> {
        // Anthropic token endpoint expects JSON for this client in practice; form is also accepted by some mirrors.
        let body: [String: String] = [
            "grant_type": "authorization_code",
            "client_id": clientId,
            "code": code,
            "redirect_uri": redirectURI,
            "code_verifier": codeVerifier,
            "state": state
        ]
        return await performTokenRequest(jsonBody: body, fallbackRefreshToken: nil, fallbackEmail: nil, fallbackPlan: nil)
    }

    public static func refreshTokens(_ tokens: ClaudeOAuthTokens, configStore: ConfigStore) async -> ClaudeOAuthTokens? {
        guard let refreshToken = tokens.refreshToken, !refreshToken.isEmpty else { return nil }
        let body: [String: String] = [
            "grant_type": "refresh_token",
            "client_id": clientId,
            "refresh_token": refreshToken
        ]
        let res = await performTokenRequest(
            jsonBody: body,
            fallbackRefreshToken: refreshToken,
            fallbackEmail: tokens.email,
            fallbackPlan: tokens.subscriptionType
        )
        if case .success(let updated) = res {
            saveTokens(updated, to: configStore)
            return updated
        }
        return nil
    }

    private static func performTokenRequest(
        jsonBody: [String: String],
        fallbackRefreshToken: String?,
        fallbackEmail: String?,
        fallbackPlan: String?
    ) async -> Result<ClaudeOAuthTokens, Error> {
        guard let url = URL(string: tokenEndpoint) else {
            return .failure(NSError(domain: "ClaudeOAuthService", code: -5, userInfo: [
                NSLocalizedDescriptionKey: "Неверный token endpoint"
            ]))
        }

        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try? JSONSerialization.data(withJSONObject: jsonBody)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                return .failure(NSError(domain: "ClaudeOAuthService", code: status, userInfo: [
                    NSLocalizedDescriptionKey: "Token endpoint вернул не-JSON (HTTP \(status)): \(String(raw.prefix(200)))"
                ]))
            }
            if status < 200 || status >= 300 {
                let errDesc = (json["error_description"] as? String)
                    ?? (json["error"] as? String)
                    ?? "HTTP \(status)"
                return .failure(NSError(domain: "ClaudeOAuthService", code: status, userInfo: [
                    NSLocalizedDescriptionKey: "Ошибка OAuth токена Claude: \(errDesc)"
                ]))
            }
            guard let accessToken = json["access_token"] as? String, !accessToken.isEmpty else {
                return .failure(NSError(domain: "ClaudeOAuthService", code: status, userInfo: [
                    NSLocalizedDescriptionKey: "Ответ OAuth не содержит access_token"
                ]))
            }
            let refreshToken = (json["refresh_token"] as? String) ?? fallbackRefreshToken
            let expiresIn = Formatting.parseDouble(json["expires_in"])
            let expiresAt = expiresIn.map { Date().addingTimeInterval($0) }
            let email = decodeEmailFromJWT(accessToken) ?? fallbackEmail
            let plan = (json["subscription_type"] as? String)
                ?? (json["subscriptionType"] as? String)
                ?? fallbackPlan

            return .success(ClaudeOAuthTokens(
                accessToken: accessToken,
                refreshToken: refreshToken,
                expiresAt: expiresAt,
                email: email,
                subscriptionType: plan
            ))
        } catch {
            return .failure(error)
        }
    }

    private static func decodeEmailFromJWT(_ jwt: String?) -> String? {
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
        return (dict["email"] as? String) ?? (dict["preferred_username"] as? String)
    }

    public static func fetchUsage(configStore: ConfigStore) async -> UsageFetchResult {
        importClaudeCodeAuthIfNeeded(configStore: configStore)

        guard var tokens = loadTokens(from: configStore) else {
            return .needsAuth(reason: "Войдите в Claude через браузер или Claude Code")
        }

        if let expiresAt = tokens.expiresAt, expiresAt.timeIntervalSinceNow < 60 {
            if let refreshed = await refreshTokens(tokens, configStore: configStore) {
                tokens = refreshed
            }
        }

        let first = await performUsageRequest(tokens: tokens)
        switch first {
        case .success(let snapshot):
            return .success(snapshot)
        case .unauthorized:
            if let refreshed = await refreshTokens(tokens, configStore: configStore) {
                let retry = await performUsageRequest(tokens: refreshed)
                switch retry {
                case .success(let snapshot):
                    return .success(snapshot)
                case .unauthorized:
                    return .needsAuth(reason: "Сессия Claude истекла — войдите заново")
                case .failure(let msg, let raw):
                    return .failure(msg, rawDebug: raw)
                }
            }
            // Try re-importing Claude Code credentials once.
            clearTokens(in: configStore)
            importClaudeCodeAuthIfNeeded(configStore: configStore)
            if let imported = loadTokens(from: configStore), imported.accessToken != tokens.accessToken {
                let retry = await performUsageRequest(tokens: imported)
                if case .success(let snapshot) = retry {
                    return .success(snapshot)
                }
            }
            return .needsAuth(reason: "Сессия Claude истекла — войдите заново")
        case .failure(let msg, let raw):
            return .failure(msg, rawDebug: raw)
        }
    }

    private enum UsageCallResult {
        case success(UsageSnapshot)
        case unauthorized
        case failure(String, rawDebug: String?)
    }

    private static func performUsageRequest(tokens: ClaudeOAuthTokens) async -> UsageCallResult {
        guard let url = URL(string: usageURL) else {
            return .failure("Неверный usage URL", rawDebug: nil)
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("Bearer \(tokens.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(usageBetaHeader, forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let rawText = String(data: data, encoding: .utf8) ?? ""
            if status == 401 || status == 403 {
                return .unauthorized
            }
            guard status >= 200 && status < 300 else {
                return .failure("Claude usage HTTP \(status)", rawDebug: rawText)
            }
            guard let json = try? JSONSerialization.jsonObject(with: data) else {
                return .failure("Ответ Claude usage не является валидным JSON", rawDebug: rawText)
            }
            let planName: String? = tokens.subscriptionType.map { raw in
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return raw }
                return trimmed.prefix(1).uppercased() + trimmed.dropFirst().lowercased()
            }
            if let snapshot = ClaudeUsageParser.parseOAuthUsage(
                json: json,
                rawJSON: rawText,
                accountLabel: tokens.email,
                planName: planName
            ) {
                return .success(snapshot)
            }
            return .failure("Ответ Claude не содержит распознанных лимитов", rawDebug: rawText)
        } catch {
            return .failure("Сетевая ошибка: \(error.localizedDescription)", rawDebug: nil)
        }
    }
}
