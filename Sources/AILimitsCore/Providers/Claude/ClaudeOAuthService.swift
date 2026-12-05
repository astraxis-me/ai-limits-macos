import Foundation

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
    public static let callbackPath = "/callback"
    public static let candidateCallbackPorts: [UInt16] = [54545, 54546, 54547, 54548]
    public static let redirectURI = "http://localhost:54545/callback"
    public static let usageURL = "https://api.anthropic.com/api/oauth/usage"
    public static let usageBetaHeader = "oauth-2025-04-20"
    public static let scope = "user:profile user:inference user:sessions:claude_code user:mcp_servers user:file_upload"
    public static let legacyProviderId = "claude"
    public static let secretKey = "claude-oauth"

    public static func secretKey(for providerId: String) -> String {
        providerId == legacyProviderId ? secretKey : "\(secretKey).\(providerId)"
    }

    public static func buildAuthorizationURL(
        state: String,
        codeChallenge: String,
        redirectURI: String = ClaudeOAuthService.redirectURI
    ) -> URL? {
        guard var comps = URLComponents(string: authorizeEndpoint) else { return nil }
        let params: [(String, String)] = [
            ("code", "true"),
            ("client_id", clientId),
            ("response_type", "code"),
            ("redirect_uri", redirectURI),
            ("scope", scope),
            ("code_challenge", codeChallenge),
            ("code_challenge_method", "S256"),
            ("state", state)
        ]
        comps.percentEncodedQuery = params
            .map { "\(percentEncode($0.0))=\(percentEncode($0.1))" }
            .joined(separator: "&")
        return comps.url
    }

    private static func percentEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    public static func loadTokens(from configStore: ConfigStore, providerId: String = legacyProviderId) -> ClaudeOAuthTokens? {
        guard let raw = configStore.secret(for: secretKey(for: providerId)),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(ClaudeOAuthTokens.self, from: data)
    }

    @discardableResult
    public static func saveTokens(_ tokens: ClaudeOAuthTokens, to configStore: ConfigStore, providerId: String = legacyProviderId) -> Error? {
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

    /// Explicit import from `~/.claude/.credentials.json` (never prompts macOS Keychain).
    @discardableResult
    public static func importFromClaudeCode(configStore: ConfigStore, providerId: String = legacyProviderId) -> Bool {
        guard let imported = readClaudeCodeCredentials() else { return false }
        return saveTokens(imported, to: configStore, providerId: providerId) == nil
    }

    public static func hasClaudeCodeCredentialsOnDisk() -> Bool {
        readClaudeCodeCredentials() != nil
    }

    public static func readClaudeCodeCredentials() -> ClaudeOAuthTokens? {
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
        providerId: String = legacyProviderId,
        session: GrokOAuthSession? = nil,
        onOpenURL: @escaping @Sendable (URL) -> Void,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> Result<ClaudeOAuthTokens, Error> {
        onStatus("Подготовка OAuth авторизации Claude...")
        let pkce = PKCE.generate()
        let expectedState = PKCE.generateState()

        var startedServer: LoopbackOAuthServer?
        var boundPort: UInt16 = 54545
        var lastStartError: Error?
        var pendingCallback: Result<(code: String?, state: String?, error: String?), Error>?

        let lock = NSLock()
        var continuationBox: CheckedContinuation<Result<(code: String?, state: String?, error: String?), Error>, Never>?
        var resumed = false
        var timeoutWork: DispatchWorkItem?

        @Sendable func finishOnce(_ res: Result<(code: String?, state: String?, error: String?), Error>, server: LoopbackOAuthServer?) {
            lock.lock()
            if resumed {
                lock.unlock()
                return
            }
            resumed = true
            timeoutWork?.cancel()
            timeoutWork = nil
            let cont = continuationBox
            continuationBox = nil
            if cont == nil {
                pendingCallback = res
            }
            lock.unlock()
            server?.stop()
            cont?.resume(returning: res)
        }

        for port in candidateCallbackPorts {
            let candidate = LoopbackOAuthServer(port: port)
            do {
                try candidate.start(pathPrefix: callbackPath) { result in
                    finishOnce(result, server: candidate)
                }
                startedServer = candidate
                boundPort = port
                break
            } catch {
                lastStartError = error
            }
        }

        guard let server = startedServer else {
            return .failure(lastStartError ?? NSError(domain: "ClaudeOAuthService", code: -12, userInfo: [
                NSLocalizedDescriptionKey: "Не удалось запустить локальный callback-сервер для Claude OAuth"
            ]))
        }

        let dynamicRedirectURI = "http://localhost:\(boundPort)\(callbackPath)"
        guard let authURL = buildAuthorizationURL(
            state: expectedState,
            codeChallenge: pkce.challenge,
            redirectURI: dynamicRedirectURI
        ) else {
            server.stop()
            return .failure(NSError(domain: "ClaudeOAuthService", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Не удалось сформировать OAuth URL"
            ]))
        }

        onStatus("Открываем браузер по умолчанию для входа в Claude...")
        onOpenURL(authURL)
        onStatus("Ожидаем подтверждения входа в Claude...")

        let callbackResult: Result<(code: String?, state: String?, error: String?), Error> = await withCheckedContinuation { continuation in
            lock.lock()
            if let already = pendingCallback {
                pendingCallback = nil
                lock.unlock()
                continuation.resume(returning: already)
                return
            }
            continuationBox = continuation
            let timeout = DispatchWorkItem {
                finishOnce(.failure(NSError(domain: "ClaudeOAuthService", code: -2, userInfo: [
                    NSLocalizedDescriptionKey: "Время ожидания входа в Claude истекло (180 сек)"
                ])), server: server)
            }
            timeoutWork = timeout
            DispatchQueue.global().asyncAfter(deadline: .now() + 180, execute: timeout)
            lock.unlock()

            session?.attach(server: server) {
                finishOnce(.failure(NSError(domain: "ClaudeOAuthService", code: -999, userInfo: [
                    NSLocalizedDescriptionKey: "Авторизация отменена пользователем."
                ])), server: server)
            }
        }

        switch callbackResult {
        case .failure(let error):
            return .failure(error)
        case .success(let payload):
            if let oauthError = payload.error, !oauthError.isEmpty {
                return .failure(NSError(domain: "ClaudeOAuthService", code: -4, userInfo: [
                    NSLocalizedDescriptionKey: "Ошибка OAuth Claude: \(oauthError)"
                ]))
            }
            guard payload.state == expectedState else {
                return .failure(NSError(domain: "ClaudeOAuthService", code: -3, userInfo: [
                    NSLocalizedDescriptionKey: "Несовпадение OAuth state — попробуйте снова."
                ]))
            }
            guard let code = payload.code, !code.isEmpty else {
                return .failure(NSError(domain: "ClaudeOAuthService", code: -4, userInfo: [
                    NSLocalizedDescriptionKey: "Claude не вернул код авторизации."
                ]))
            }

            onStatus("Обмен кода на токен Claude...")
            let exchange = await exchangeCodeForTokens(
                code: code,
                codeVerifier: pkce.verifier,
                state: expectedState,
                redirectURI: dynamicRedirectURI
            )
            if case .success(let tokens) = exchange {
                saveTokens(tokens, to: configStore, providerId: providerId)
            }
            return exchange
        }
    }

    private static func exchangeCodeForTokens(
        code: String,
        codeVerifier: String,
        state: String,
        redirectURI: String
    ) async -> Result<ClaudeOAuthTokens, Error> {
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

    public static func refreshTokens(
        _ tokens: ClaudeOAuthTokens,
        configStore: ConfigStore,
        providerId: String = legacyProviderId
    ) async -> ClaudeOAuthTokens? {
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
            guard loadTokens(from: configStore, providerId: providerId)?.refreshToken == tokens.refreshToken else {
                return nil
            }
            saveTokens(updated, to: configStore, providerId: providerId)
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

    public static func fetchUsage(configStore: ConfigStore, providerId: String = legacyProviderId) async -> UsageFetchResult {
        if var tokens = loadTokens(from: configStore, providerId: providerId) {
            if let expiresAt = tokens.expiresAt, expiresAt.timeIntervalSinceNow < 60 {
                if let refreshed = await refreshTokens(tokens, configStore: configStore, providerId: providerId) {
                    tokens = refreshed
                }
            }

            let first = await performUsageRequest(tokens: tokens, providerId: providerId)
            switch first {
            case .success(let snapshot):
                return .success(snapshot)
            case .unauthorized:
                if let refreshed = await refreshTokens(tokens, configStore: configStore, providerId: providerId) {
                    let retry = await performUsageRequest(tokens: refreshed, providerId: providerId)
                    switch retry {
                    case .success(let snapshot):
                        return .success(snapshot)
                    case .unauthorized:
                        return .needsAuth(reason: "Сессия Claude истекла — войдите заново")
                    case .failure(let msg, let raw):
                        return .failure(msg, rawDebug: raw)
                    }
                }
                return .needsAuth(reason: "Сессия Claude истекла — войдите заново")
            case .failure(let msg, let raw):
                return .failure(msg, rawDebug: raw)
            }
        }

        if let rawCookie = configStore.secret(for: providerId)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawCookie.isEmpty {
            return await fetchWebSessionUsage(cookieHeader: rawCookie, providerId: providerId)
        }

        return .needsAuth(reason: "Добавьте Cookie / sessionKey из claude.ai в настройках")
    }

    public static func normalizedWebCookieHeader(from rawInput: String) -> String? {
        if let parsed = CookieHeaderParser.extractCookieHeader(from: rawInput) {
            return parsed
        }
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("="), !trimmed.contains(" ") {
            return "sessionKey=\(trimmed)"
        }
        return nil
    }

    public static func parseOrganizationSelection(from data: Data) -> (uuid: String, name: String?)? {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !list.isEmpty else {
            return nil
        }
        let preferred = list.first { org in
            let caps = (org["capabilities"] as? [String]) ?? []
            return caps.contains("chat") || caps.contains("claude_pro") || caps.contains("claude_max")
        } ?? list[0]
        guard let uuid = preferred["uuid"] as? String, !uuid.isEmpty else {
            return nil
        }
        return (uuid: uuid, name: preferred["name"] as? String)
    }

    private static func fetchWebSessionUsage(cookieHeader: String, providerId: String) async -> UsageFetchResult {
        guard let orgsURL = URL(string: "https://claude.ai/api/organizations") else {
            return .failure("Неверный URL claude.ai")
        }
        var orgReq = URLRequest(url: orgsURL, timeoutInterval: 15)
        orgReq.httpMethod = "GET"
        applyBrowserHeaders(to: &orgReq, cookieHeader: cookieHeader)

        do {
            let (orgData, orgResp) = try await URLSession.shared.data(for: orgReq)
            let orgStatus = (orgResp as? HTTPURLResponse)?.statusCode ?? 0
            let orgRaw = String(data: orgData, encoding: .utf8) ?? ""
            if orgStatus == 401 || orgStatus == 403 {
                if orgRaw.contains("Just a moment") || orgRaw.contains("<!DOCTYPE html") {
                    return .failure("Cloudflare отклонил запрос — вставьте полный Copy as cURL из DevTools (с cf_clearance).", rawDebug: orgRaw)
                }
                return .needsAuth(reason: "Сессия claude.ai истекла — обновите Cookie / sessionKey")
            }
            guard orgStatus >= 200 && orgStatus < 300 else {
                return .failure("claude.ai HTTP \(orgStatus)", rawDebug: orgRaw)
            }
            guard let org = parseOrganizationSelection(from: orgData) else {
                return .failure("Не удалось определить организацию claude.ai", rawDebug: orgRaw)
            }

            guard let usageURL = URL(string: "https://claude.ai/api/organizations/\(org.uuid)/usage") else {
                return .failure("Неверный usage URL claude.ai")
            }
            var usageReq = URLRequest(url: usageURL, timeoutInterval: 15)
            usageReq.httpMethod = "GET"
            applyBrowserHeaders(to: &usageReq, cookieHeader: cookieHeader)

            let (usageData, usageResp) = try await URLSession.shared.data(for: usageReq)
            let usageStatus = (usageResp as? HTTPURLResponse)?.statusCode ?? 0
            let usageRaw = String(data: usageData, encoding: .utf8) ?? ""
            if usageStatus == 401 || usageStatus == 403 {
                return .needsAuth(reason: "Сессия claude.ai истекла — обновите Cookie / sessionKey")
            }
            guard usageStatus >= 200 && usageStatus < 300 else {
                return .failure("claude.ai usage HTTP \(usageStatus)", rawDebug: usageRaw)
            }
            guard let json = try? JSONSerialization.jsonObject(with: usageData) else {
                return .failure("Ответ claude.ai не является валидным JSON", rawDebug: usageRaw)
            }
            if let snapshot = ClaudeUsageParser.parseOAuthUsage(
                json: json,
                rawJSON: usageRaw,
                accountLabel: org.name,
                planName: nil,
                sourceLabel: "claude.ai (Cookie)",
                providerId: providerId
            ) {
                return .success(snapshot)
            }
            return .failure("Ответ claude.ai не содержит лимитов 5ч / неделя", rawDebug: usageRaw)
        } catch {
            return .failure("Сетевая ошибка: \(error.localizedDescription)")
        }
    }

    private static func applyBrowserHeaders(to request: inout URLRequest, cookieHeader: String) {
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://claude.ai", forHTTPHeaderField: "Origin")
        request.setValue("https://claude.ai/settings/usage", forHTTPHeaderField: "Referer")
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
            forHTTPHeaderField: "User-Agent"
        )
    }

    private enum UsageCallResult {
        case success(UsageSnapshot)
        case unauthorized
        case failure(String, rawDebug: String?)
    }

    private static func performUsageRequest(tokens: ClaudeOAuthTokens, providerId: String) async -> UsageCallResult {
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
                planName: planName,
                providerId: providerId
            ) {
                return .success(snapshot)
            }
            return .failure("Ответ Claude не содержит распознанных лимитов", rawDebug: rawText)
        } catch {
            return .failure("Сетевая ошибка: \(error.localizedDescription)", rawDebug: nil)
        }
    }
}
