import Foundation

public struct AntigravityOAuthTokens: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date?
    public let email: String?
    public let projectId: String?

    public init(
        accessToken: String,
        refreshToken: String? = nil,
        expiresAt: Date? = nil,
        email: String? = nil,
        projectId: String? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.email = email
        self.projectId = projectId
    }
}

public enum AntigravityOAuthService {
    // Antigravity personal consumer client (Antigravity Hub / signInUrls.js; public installed-app secret per RFC 8252).
    public static let clientId = "1071006060591-tmhssin2h21lcre235vtolojh4g403ep.apps.googleusercontent.com"
    public static let clientSecret = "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"
    /// Registered loopback redirect for the consumer OAuth client (opencode-antigravity-auth).
    public static let callbackPort: UInt16 = 51121
    public static let callbackPath = "/oauth-callback"
    public static let redirectURI = "http://localhost:51121/oauth-callback"
    public static let authorizeEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    public static let tokenEndpoint = "https://oauth2.googleapis.com/token"
    public static let quotaSummaryEndpoint =
        "https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary"
    public static let loadCodeAssistEndpoint =
        "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist"
    public static let legacyProviderId = "gemini-antigravity"
    public static let secretKey = "antigravity-oauth"

    public static func secretKey(for providerId: String) -> String {
        providerId == legacyProviderId ? secretKey : "\(secretKey).\(providerId)"
    }

    public static let scopes = [
        "openid",
        "https://www.googleapis.com/auth/cloud-platform",
        "https://www.googleapis.com/auth/userinfo.email",
        "https://www.googleapis.com/auth/userinfo.profile",
        "https://www.googleapis.com/auth/cclog",
        "https://www.googleapis.com/auth/experimentsandconfigs",
        "https://www.googleapis.com/auth/aicode",
    ].joined(separator: " ")

    public static var userAgent: String {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "amd64"
        #endif
        return "antigravity/hub/2.36.0 (aidev_client; os_type=darwin; arch=\(arch))"
    }

    public static func buildAuthorizationURL(state: String, codeChallenge: String) -> URL? {
        guard var comps = URLComponents(string: authorizeEndpoint) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: scopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "select_account consent"),
        ]
        return comps.url
    }

    public static func parseCallbackRequestTarget(_ rawHTTPRequest: String) -> (code: String?, state: String?, error: String?)? {
        LoopbackOAuthServer.parseCallbackRequestTarget(rawHTTPRequest, pathPrefix: callbackPath)
    }

    public static func loadTokens(from configStore: ConfigStore, providerId: String = legacyProviderId) -> AntigravityOAuthTokens? {
        guard let raw = configStore.secret(for: secretKey(for: providerId)),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(AntigravityOAuthTokens.self, from: data)
    }

    @discardableResult
    public static func saveTokens(_ tokens: AntigravityOAuthTokens, to configStore: ConfigStore, providerId: String = legacyProviderId) -> Error? {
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

    public static func decodeEmailFromJWT(_ jwt: String?) -> String? {
        guard let jwt else { return nil }
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payloadB64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = payloadB64.count % 4
        if rem > 0 { payloadB64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: payloadB64),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let email = dict["email"] as? String, !email.isEmpty else {
            return nil
        }
        return email
    }

    public static func startBrowserLogin(
        configStore: ConfigStore,
        providerId: String = legacyProviderId,
        session: GrokOAuthSession? = nil,
        onOpenURL: @escaping @Sendable (URL) -> Void,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> Result<AntigravityOAuthTokens, Error> {
        onStatus("Подготовка Google OAuth...")
        let pkce = PKCE.generate()
        let expectedState = PKCE.generateState()
        guard let authURL = buildAuthorizationURL(state: expectedState, codeChallenge: pkce.challenge) else {
            return .failure(NSError(domain: "AntigravityOAuthService", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Не удалось сформировать OAuth URL",
            ]))
        }

        let server = LoopbackOAuthServer(port: callbackPort)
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
                finishOnce(.failure(NSError(domain: "AntigravityOAuthService", code: -999, userInfo: [
                    NSLocalizedDescriptionKey: "Авторизация отменена.",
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
                finishOnce(.failure(NSError(domain: "AntigravityOAuthService", code: -1001, userInfo: [
                    NSLocalizedDescriptionKey: "Время ожидания входа в браузере истекло (180с).",
                ])))
            }
            lock.lock()
            timeoutWork = work
            lock.unlock()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 180, execute: work)

            onOpenURL(authURL)
            onStatus("Подтвердите вход в Google в открывшемся браузере...")
        }

        switch callbackResult {
        case .failure(let err):
            return .failure(err)
        case .success(let payload):
            if let errorMsg = payload.error {
                return .failure(NSError(domain: "AntigravityOAuthService", code: -2, userInfo: [
                    NSLocalizedDescriptionKey: "Google вернул ошибку: \(errorMsg)",
                ]))
            }
            guard payload.state == expectedState else {
                return .failure(NSError(domain: "AntigravityOAuthService", code: -3, userInfo: [
                    NSLocalizedDescriptionKey: "Несовпадение OAuth state — попробуйте войти заново.",
                ]))
            }
            guard let code = payload.code, !code.isEmpty else {
                return .failure(NSError(domain: "AntigravityOAuthService", code: -4, userInfo: [
                    NSLocalizedDescriptionKey: "Google не передал код авторизации.",
                ]))
            }

            onStatus("Обмен кода на токен...")
            let exchangeResult = await exchangeCodeForTokens(code: code, codeVerifier: pkce.verifier)
            if case .success(let tokens) = exchangeResult {
                saveTokens(tokens, to: configStore, providerId: providerId)
            }
            return exchangeResult
        }
    }

    private static func exchangeCodeForTokens(code: String, codeVerifier: String) async -> Result<AntigravityOAuthTokens, Error> {
        let params: [(String, String)] = [
            ("grant_type", "authorization_code"),
            ("client_id", clientId),
            ("client_secret", clientSecret),
            ("code", code),
            ("redirect_uri", redirectURI),
            ("code_verifier", codeVerifier),
        ]
        return await performTokenRequest(params: params, fallbackRefreshToken: nil, fallbackEmail: nil, fallbackProjectId: nil)
    }

    public static func refreshTokens(
        _ tokens: AntigravityOAuthTokens,
        configStore: ConfigStore,
        providerId: String = legacyProviderId
    ) async -> AntigravityOAuthTokens? {
        guard let refreshToken = tokens.refreshToken, !refreshToken.isEmpty else { return nil }
        let params: [(String, String)] = [
            ("grant_type", "refresh_token"),
            ("client_id", clientId),
            ("client_secret", clientSecret),
            ("refresh_token", refreshToken),
        ]
        let res = await performTokenRequest(
            params: params,
            fallbackRefreshToken: refreshToken,
            fallbackEmail: tokens.email,
            fallbackProjectId: tokens.projectId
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
        fallbackEmail: String?,
        fallbackProjectId: String?
    ) async -> Result<AntigravityOAuthTokens, Error> {
        guard let url = URL(string: tokenEndpoint) else {
            return .failure(NSError(domain: "AntigravityOAuthService", code: -5, userInfo: [
                NSLocalizedDescriptionKey: "Неверный token endpoint",
            ]))
        }

        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formURLEncoded(params).data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200 ... 299).contains(status),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let accessToken = json["access_token"] as? String else {
                let body = String(data: data, encoding: .utf8) ?? ""
                return .failure(NSError(domain: "AntigravityOAuthService", code: status, userInfo: [
                    NSLocalizedDescriptionKey: "Не удалось получить токен (\(status)): \(body.prefix(200))",
                ]))
            }

            let refresh = (json["refresh_token"] as? String) ?? fallbackRefreshToken
            var expiresAt: Date?
            if let expiresIn = Formatting.parseDouble(json["expires_in"]) {
                expiresAt = Date().addingTimeInterval(expiresIn)
            }
            let idToken = json["id_token"] as? String
            let email = decodeEmailFromJWT(idToken) ?? fallbackEmail

            let tokens = AntigravityOAuthTokens(
                accessToken: accessToken,
                refreshToken: refresh,
                expiresAt: expiresAt,
                email: email,
                projectId: fallbackProjectId
            )
            return .success(tokens)
        } catch {
            return .failure(error)
        }
    }

    public static func fetchUsage(configStore: ConfigStore, providerId: String = legacyProviderId) async -> UsageFetchResult {
        guard var tokens = loadTokens(from: configStore, providerId: providerId) else {
            return .needsAuth(reason: "Войдите в Google / Antigravity через браузер")
        }

        if let exp = tokens.expiresAt, exp.timeIntervalSinceNow < 60 {
            if let refreshed = await refreshTokens(tokens, configStore: configStore, providerId: providerId) {
                tokens = refreshed
            } else {
                return .needsAuth(reason: "Сессия Antigravity истекла — войдите снова")
            }
        }

        let accessToken = tokens.accessToken
        let resolved = await resolveProjectId(accessToken: accessToken, stored: tokens.projectId)
        let projectId = resolved.projectId ?? tokens.projectId
        if let resolvedProject = resolved.projectId, tokens.projectId != resolvedProject {
            tokens = AntigravityOAuthTokens(
                accessToken: tokens.accessToken,
                refreshToken: tokens.refreshToken,
                expiresAt: tokens.expiresAt,
                email: tokens.email,
                projectId: resolvedProject
            )
            if loadTokens(from: configStore, providerId: providerId)?.accessToken == tokens.accessToken {
                saveTokens(tokens, to: configStore, providerId: providerId)
            }
        }

        var quotaResult = await fetchQuotaSummary(accessToken: accessToken, projectId: projectId)
        if case .needsAuth = quotaResult,
           let refreshed = await refreshTokens(tokens, configStore: configStore, providerId: providerId) {
            tokens = refreshed
            let retryResolved = await resolveProjectId(accessToken: refreshed.accessToken, stored: refreshed.projectId)
            let retryProject = retryResolved.projectId ?? refreshed.projectId
            quotaResult = await fetchQuotaSummary(accessToken: refreshed.accessToken, projectId: retryProject)
        }

        switch quotaResult {
        case .success(let rawJSON, let json, let plan):
            // Only show a plan badge when the API actually returns a subscription/tier.
            let effectivePlan = plan ?? resolved.plan
            if let snap = AntigravityQuotaParser.parse(
                json: json,
                rawJSON: rawJSON,
                email: tokens.email,
                planName: effectivePlan,
                providerId: providerId
            ) {
                return .success(snap)
            }
            return .failure("Не удалось разобрать квоты Antigravity", rawDebug: rawJSON)
        case .needsAuth(let reason):
            return .needsAuth(reason: reason)
        case .failure(let message, let raw):
            return .failure(message, rawDebug: raw)
        }
    }

    private enum QuotaHTTPOutcome {
        case success(rawJSON: String, json: Any, plan: String?)
        case needsAuth(String)
        case failure(String, String?)
    }

    private static func fetchQuotaSummary(accessToken: String, projectId: String?) async -> QuotaHTTPOutcome {
        var body: [String: Any] = [:]
        if let projectId, !projectId.isEmpty {
            body["project"] = projectId
        }
        return await postJSON(
            endpoint: quotaSummaryEndpoint,
            accessToken: accessToken,
            body: body,
            label: "quota summary"
        )
    }

    private static func resolveProjectId(accessToken: String, stored: String?) async -> (projectId: String?, plan: String?) {
        if let stored, !stored.isEmpty { return (stored, nil) }
        let metadata: [String: String] = [
            "ideType": "ANTIGRAVITY",
            "platform": "PLATFORM_UNSPECIFIED",
            "pluginType": "GEMINI",
        ]
        let outcome = await postJSON(
            endpoint: loadCodeAssistEndpoint,
            accessToken: accessToken,
            body: ["metadata": metadata],
            label: "loadCodeAssist"
        )
        guard case .success(_, let json, let plan) = outcome,
              let root = json as? [String: Any] else {
            return (nil, nil)
        }
        let cloudaicompanion = root["cloudaicompanionProject"] as? String
        let project = (root["project"] as? String) ?? cloudaicompanion
        return (project?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty, plan)
    }

    private static func postJSON(
        endpoint: String,
        accessToken: String,
        body: [String: Any],
        label: String
    ) async -> QuotaHTTPOutcome {
        guard let url = URL(string: endpoint) else {
            return .failure("Неверный URL \(label)", nil)
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let raw = String(data: data, encoding: .utf8) ?? "{}"
            if status == 401 || status == 403 {
                return .needsAuth("Нет доступа к квотам Antigravity — войдите снова")
            }
            guard (200 ... 299).contains(status) else {
                return .failure("Ошибка Antigravity \(label) (\(status))", raw)
            }
            let json = try JSONSerialization.jsonObject(with: data)
            let plan = extractPlan(from: json)
            return .success(rawJSON: raw, json: json, plan: plan)
        } catch {
            return .failure("Сеть: \(error.localizedDescription)", nil)
        }
    }

    private static func extractPlan(from json: Any) -> String? {
        guard let root = json as? [String: Any] else { return nil }
        let candidates = [
            root["currentTier"] as? String,
            root["paidTier"] as? String,
            (root["cloudAiCompanionTier"] as? [String: Any])?["tier"] as? String,
        ]
        guard let raw = candidates.compactMap({ $0?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }).first else {
            return nil
        }
        // Ignore product/source labels that aren't a real subscription tier.
        let lower = raw.lowercased()
        if lower == "antigravity" || lower == "gemini" || lower.contains("antigravity") && !lower.contains(" ") {
            return nil
        }
        return raw
    }

    public static func formURLEncoded(_ pairs: [(String, String)]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return pairs.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}