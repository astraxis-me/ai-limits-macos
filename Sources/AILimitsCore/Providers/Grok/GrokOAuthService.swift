import Foundation

public struct GrokOAuthTokens: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date?
    public let email: String?
    public let tokenEndpoint: String

    public init(
        accessToken: String,
        refreshToken: String? = nil,
        expiresAt: Date? = nil,
        email: String? = nil,
        tokenEndpoint: String
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.email = email
        self.tokenEndpoint = tokenEndpoint
    }
}

public final class GrokOAuthSession: @unchecked Sendable {
    private let lock = NSLock()
    private var server: LoopbackOAuthServer?
    private var onCancel: (() -> Void)?
    private var cancelled = false
    private var manualCodeContinuation: CheckedContinuation<Result<String, Error>, Never>?
    private var expectsManualCode = false

    public init() {}

    public var isAwaitingManualAuthorizationCode: Bool {
        lock.lock()
        defer { lock.unlock() }
        return expectsManualCode && manualCodeContinuation != nil && !cancelled
    }

    func attach(server: LoopbackOAuthServer, onCancel: @escaping () -> Void) {
        lock.lock()
        let alreadyCancelled = cancelled
        if !alreadyCancelled {
            self.server = server
            self.onCancel = onCancel
        }
        lock.unlock()
        if alreadyCancelled {
            server.stop()
            onCancel()
        }
    }

    /// Claude / Anthropic platform code flow: wait for the user to paste `code#state`.
    func waitForManualAuthorizationCode(onCancel: @escaping () -> Void) async -> Result<String, Error> {
        await withCheckedContinuation { continuation in
            lock.lock()
            if cancelled {
                lock.unlock()
                continuation.resume(returning: .failure(NSError(
                    domain: "GrokOAuthSession",
                    code: -999,
                    userInfo: [NSLocalizedDescriptionKey: "Авторизация отменена."]
                )))
                return
            }
            expectsManualCode = true
            manualCodeContinuation = continuation
            self.onCancel = onCancel
            lock.unlock()
        }
    }

    public func submitAuthorizationCode(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lock.lock()
        let cont = manualCodeContinuation
        manualCodeContinuation = nil
        expectsManualCode = false
        lock.unlock()
        cont?.resume(returning: .success(trimmed))
    }

    public func cancel() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        cancelled = true
        let srv = server
        let cb = onCancel
        let cont = manualCodeContinuation
        server = nil
        onCancel = nil
        manualCodeContinuation = nil
        expectsManualCode = false
        lock.unlock()

        srv?.stop()
        cb?()
        cont?.resume(returning: .failure(NSError(
            domain: "GrokOAuthSession",
            code: -999,
            userInfo: [NSLocalizedDescriptionKey: "Авторизация отменена."]
        )))
    }
}

public enum GrokOAuthService {
    public static let clientId = "b1a00492-073a-47ea-816f-4c329264a828"
    public static let callbackPort: UInt16 = 56121
    public static let redirectURI = "http://127.0.0.1:56121/callback"
    public static let scope = "openid profile email offline_access grok-cli:access api:access"
    public static let defaultAuthorizeEndpoint = "https://auth.x.ai/oauth2/authorize"
    public static let defaultTokenEndpoint = "https://auth.x.ai/oauth2/token"
    public static let discoveryURL = "https://auth.x.ai/.well-known/openid-configuration"
    public static let billingURL = "https://cli-chat-proxy.grok.com/v1/billing?format=credits"
    public static let legacyProviderId = "grok"
    public static let secretKey = "grok-oauth"

    public static func secretKey(for providerId: String) -> String {
        providerId == legacyProviderId ? secretKey : "\(secretKey).\(providerId)"
    }

    // MARK: - Pure Testable Helpers

    public static func generatePKCE() -> (verifier: String, challenge: String) {
        PKCE.generate()
    }

    public static func generateState() -> String {
        PKCE.generateState()
    }

    public static func base64URLEncode(_ data: Data) -> String {
        PKCE.base64URLEncode(data)
    }

    public static func buildAuthorizationURL(
        authorizeEndpoint: String = defaultAuthorizeEndpoint,
        state: String,
        codeChallenge: String
    ) -> URL? {
        guard var comps = URLComponents(string: authorizeEndpoint) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        return comps.url
    }

    public static func decodeEmailFromJWT(_ jwt: String?) -> String? {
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
        if let email = dict["email"] as? String, !email.isEmpty {
            return email
        }
        if let pref = dict["preferred_username"] as? String, !pref.isEmpty {
            return pref
        }
        return nil
    }

    public static func parseCallbackRequestTarget(_ rawHTTPRequest: String) -> (code: String?, state: String?, error: String?)? {
        LoopbackOAuthServer.parseCallbackRequestTarget(rawHTTPRequest, pathPrefix: "/callback")
    }

    // MARK: - Token Persistence

    public static func loadTokens(from configStore: ConfigStore, providerId: String = legacyProviderId) -> GrokOAuthTokens? {
        guard let raw = configStore.secret(for: secretKey(for: providerId)),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(GrokOAuthTokens.self, from: data)
    }

    @discardableResult
    public static func saveTokens(_ tokens: GrokOAuthTokens, to configStore: ConfigStore, providerId: String = legacyProviderId) -> Error? {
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

    // MARK: - OIDC Discovery & Login Flow

    public static func discoverEndpoints() async -> (authorize: String, token: String) {
        guard let url = URL(string: discoveryURL) else {
            return (defaultAuthorizeEndpoint, defaultTokenEndpoint)
        }
        let request = URLRequest(url: url, timeoutInterval: 4)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return (defaultAuthorizeEndpoint, defaultTokenEndpoint)
            }
            let auth = (json["authorization_endpoint"] as? String) ?? defaultAuthorizeEndpoint
            let tok = (json["token_endpoint"] as? String) ?? defaultTokenEndpoint
            return (auth, tok)
        } catch {
            return (defaultAuthorizeEndpoint, defaultTokenEndpoint)
        }
    }

    public static func startBrowserLogin(
        configStore: ConfigStore,
        providerId: String = legacyProviderId,
        session: GrokOAuthSession? = nil,
        onOpenURL: @escaping @Sendable (URL) -> Void,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> Result<GrokOAuthTokens, Error> {
        onStatus("Подготовка OAuth авторизации...")
        let endpoints = await discoverEndpoints()
        let pkce = PKCE.generate()
        let expectedState = PKCE.generateState()

        guard let authURL = buildAuthorizationURL(
            authorizeEndpoint: endpoints.authorize,
            state: expectedState,
            codeChallenge: pkce.challenge
        ) else {
            return .failure(NSError(domain: "GrokOAuthService", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Не удалось сформировать OAuth URL"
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
                finishOnce(.failure(NSError(domain: "GrokOAuthService", code: -999, userInfo: [
                    NSLocalizedDescriptionKey: "Авторизация отменена."
                ])))
            }

            do {
                try server.start { res in
                    finishOnce(res)
                }
            } catch {
                finishOnce(.failure(error))
                return
            }

            let work = DispatchWorkItem {
                finishOnce(.failure(NSError(domain: "GrokOAuthService", code: -1001, userInfo: [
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
            return .failure(err)
        case .success(let payload):
            if let errorMsg = payload.error {
                return .failure(NSError(domain: "GrokOAuthService", code: -2, userInfo: [
                    NSLocalizedDescriptionKey: "xAI вернул ошибку: \(errorMsg)"
                ]))
            }
            guard payload.state == expectedState else {
                return .failure(NSError(domain: "GrokOAuthService", code: -3, userInfo: [
                    NSLocalizedDescriptionKey: "Несовпадение OAuth state — попробуйте войти заново."
                ]))
            }
            guard let code = payload.code, !code.isEmpty else {
                return .failure(NSError(domain: "GrokOAuthService", code: -4, userInfo: [
                    NSLocalizedDescriptionKey: "xAI не передал код авторизации."
                ]))
            }

            onStatus("Обмен кода на токен подписки...")
            let exchangeResult = await exchangeCodeForTokens(
                code: code,
                codeVerifier: pkce.verifier,
                tokenEndpoint: endpoints.token
            )
            if case .success(let tokens) = exchangeResult {
                saveTokens(tokens, to: configStore, providerId: providerId)
            }
            return exchangeResult
        }
    }

    private static func exchangeCodeForTokens(
        code: String,
        codeVerifier: String,
        tokenEndpoint: String
    ) async -> Result<GrokOAuthTokens, Error> {
        let params: [(String, String)] = [
            ("grant_type", "authorization_code"),
            ("client_id", clientId),
            ("code", code),
            ("redirect_uri", redirectURI),
            ("code_verifier", codeVerifier)
        ]
        return await performTokenRequest(params: params, tokenEndpoint: tokenEndpoint, fallbackRefreshToken: nil, fallbackEmail: nil)
    }

    public static func refreshTokens(
        _ tokens: GrokOAuthTokens,
        configStore: ConfigStore,
        providerId: String = legacyProviderId
    ) async -> GrokOAuthTokens? {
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
            tokenEndpoint: tokens.tokenEndpoint,
            fallbackRefreshToken: refreshToken,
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
        tokenEndpoint: String,
        fallbackRefreshToken: String?,
        fallbackEmail: String?
    ) async -> Result<GrokOAuthTokens, Error> {
        guard let url = URL(string: tokenEndpoint) else {
            return .failure(NSError(domain: "GrokOAuthService", code: -5, userInfo: [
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
                return .failure(NSError(domain: "GrokOAuthService", code: status, userInfo: [
                    NSLocalizedDescriptionKey: "Token endpoint вернул не-JSON (HTTP \(status)): \(String(raw.prefix(200)))"
                ]))
            }
            if status < 200 || status >= 300 {
                let errDesc = (json["error_description"] as? String) ?? (json["error"] as? String) ?? "HTTP \(status)"
                return .failure(NSError(domain: "GrokOAuthService", code: status, userInfo: [
                    NSLocalizedDescriptionKey: "Ошибка OAuth токена: \(errDesc)"
                ]))
            }
            guard let accessToken = json["access_token"] as? String, !accessToken.isEmpty else {
                return .failure(NSError(domain: "GrokOAuthService", code: status, userInfo: [
                    NSLocalizedDescriptionKey: "Ответ OAuth не содержит access_token"
                ]))
            }
            let refreshToken = (json["refresh_token"] as? String) ?? fallbackRefreshToken
            let expiresIn = Formatting.parseDouble(json["expires_in"])
            let expiresAt = expiresIn.map { Date().addingTimeInterval($0) }
            let email = decodeEmailFromJWT(json["id_token"] as? String) ?? fallbackEmail

            return .success(GrokOAuthTokens(
                accessToken: accessToken,
                refreshToken: refreshToken,
                expiresAt: expiresAt,
                email: email,
                tokenEndpoint: tokenEndpoint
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

    // MARK: - Billing / Usage API

    public static func fetchBillingUsage(configStore: ConfigStore, providerId: String = legacyProviderId) async -> UsageFetchResult {
        guard var tokens = loadTokens(from: configStore, providerId: providerId) else {
            return .needsAuth(reason: "Войдите в Grok через браузер (OAuth)")
        }

        // Refresh a bit early — billing calls fail hard on near-expiry tokens.
        if tokens.expiresAt == nil || (tokens.expiresAt?.timeIntervalSinceNow ?? 0) < 120 {
            if let refreshed = await refreshTokens(tokens, configStore: configStore, providerId: providerId) {
                tokens = refreshed
            }
        }

        let firstAttempt = await performBillingRequest(tokens: tokens, providerId: providerId)
        switch firstAttempt {
        case .unauthorized:
            if let refreshed = await refreshTokens(tokens, configStore: configStore, providerId: providerId) {
                let retry = await performBillingRequest(tokens: refreshed, providerId: providerId)
                switch retry {
                case .success(let snapshot):
                    return .success(snapshot)
                case .unauthorized:
                    return .needsAuth(reason: "Сессия Grok OAuth истекла — войдите заново")
                case .failure(let msg, let raw):
                    return .failure(msg, rawDebug: raw)
                }
            }
            return .needsAuth(reason: "Сессия Grok OAuth истекла — войдите заново")

        case .success(let snapshot):
            return .success(snapshot)

        case .failure(let msg, let raw):
            // One refresh+retry on transient billing failures.
            if let refreshed = await refreshTokens(tokens, configStore: configStore, providerId: providerId) {
                let retry = await performBillingRequest(tokens: refreshed, providerId: providerId)
                if case .success(let snapshot) = retry {
                    return .success(snapshot)
                }
            }
            return .failure(msg, rawDebug: raw)
        }
    }

    private enum BillingCallResult {
        case success(UsageSnapshot)
        case unauthorized
        case failure(String, rawDebug: String?)
    }

    private static func performBillingRequest(tokens: GrokOAuthTokens, providerId: String) async -> BillingCallResult {
        guard let url = URL(string: billingURL) else {
            return .failure("Неверный billing URL", rawDebug: nil)
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("Bearer \(tokens.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("xai-grok-cli", forHTTPHeaderField: "x-xai-token-auth")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let rawText = String(data: data, encoding: .utf8) ?? ""

            if status == 401 || status == 403 {
                return .unauthorized
            }
            guard status >= 200 && status < 300 else {
                return .failure("Billing HTTP \(status)", rawDebug: rawText)
            }
            guard let json = try? JSONSerialization.jsonObject(with: data) else {
                return .failure("Ответ биллинга не является валидным JSON", rawDebug: rawText)
            }

            let identity = GrokCLIIdentity(email: tokens.email, authMode: "oauth")
            if let snapshot = GrokParsers.parseACPBillingPayload(
                jsonObject: json,
                identity: identity,
                rawJSON: rawText,
                sourceLabel: "Grok OAuth",
                providerId: providerId
            ) {
                return .success(snapshot)
            }

            // Fallback: check web-style rate-limits fields if billing endpoint returned them
            if let webFallback = GrokParsers.parseGrokWebResponses(
                rateLimitPayloads: [("Billing", json)],
                billingJSON: json,
                subscriptionJSON: json,
                rawCombinedJSON: rawText,
                providerId: providerId
            ) {
                return .success(UsageSnapshot(
                    providerId: providerId,
                    accountLabel: tokens.email ?? webFallback.accountLabel,
                    planName: webFallback.planName,
                    fiveHour: webFallback.fiveHour,
                    weekly: webFallback.weekly,
                    extraWindows: webFallback.extraWindows,
                    fetchedAt: webFallback.fetchedAt,
                    sourceLabel: "Grok OAuth",
                    rawDebugJSON: rawText
                ))
            }

            return .failure("Ответ Grok не содержит распознанных лимитов", rawDebug: rawText)
        } catch {
            return .failure("Сетевая ошибка: \(error.localizedDescription)", rawDebug: nil)
        }
    }
}
