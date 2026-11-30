import Foundation
import CryptoKit
import Darwin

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

    public init() {}

    fileprivate func attach(server: LoopbackOAuthServer, onCancel: @escaping () -> Void) {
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

    public func cancel() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        cancelled = true
        let srv = server
        let cb = onCancel
        server = nil
        onCancel = nil
        lock.unlock()

        srv?.stop()
        cb?()
    }
}

private final class LoopbackOAuthServer: @unchecked Sendable {
    private let port: UInt16
    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var stopped = false

    init(port: UInt16) {
        self.port = port
    }

    func start(onCallback: @escaping @Sendable (Result<(code: String?, state: String?, error: String?), Error>) -> Void) throws {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: "LoopbackOAuthServer", code: Int(errno), userInfo: [
                NSLocalizedDescriptionKey: "Не удалось создать локальный сокет для OAuth callback"
            ])
        }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
        addr.sin_addr = in_addr(s_addr: UInt32(INADDR_LOOPBACK).bigEndian)

        let bindResult = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: "LoopbackOAuthServer", code: Int(err), userInfo: [
                NSLocalizedDescriptionKey: "Порт \(port) занят другим процессом (код \(err))"
            ])
        }

        guard Darwin.listen(fd, 8) == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: "LoopbackOAuthServer", code: Int(err), userInfo: [
                NSLocalizedDescriptionKey: "Ошибка listen на порту \(port) (код \(err))"
            ])
        }

        lock.lock()
        self.listenFD = fd
        lock.unlock()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.acceptLoop(onCallback: onCallback)
        }
    }

    private func acceptLoop(onCallback: @escaping @Sendable (Result<(code: String?, state: String?, error: String?), Error>) -> Void) {
        while true {
            lock.lock()
            let fd = listenFD
            let isStopped = stopped
            lock.unlock()
            if isStopped || fd < 0 { break }

            var clientAddr = sockaddr_in()
            var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr -> Int32 in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.accept(fd, sockPtr, &addrLen)
                }
            }
            if clientFD < 0 {
                break
            }

            var buffer = [UInt8](repeating: 0, count: 16_384)
            let bytesRead = Darwin.recv(clientFD, &buffer, buffer.count, 0)
            if bytesRead > 0,
               let rawRequest = String(bytes: buffer.prefix(bytesRead), encoding: .utf8),
               let parsed = GrokOAuthService.parseCallbackRequestTarget(rawRequest) {
                let isSuccess = parsed.error == nil && parsed.code != nil
                let html = isSuccess
                    ? Self.responseHTML(title: "Готово!", body: "Авторизация выполнена. Эту вкладку можно закрыть и вернуться в AI Limits.")
                    : Self.responseHTML(title: "Ошибка входа", body: "Авторизация не завершена (\(parsed.error ?? "отменено")). Вернитесь в AI Limits.")
                Self.sendHTTP(clientFD: clientFD, status: "200 OK", html: html)
                Darwin.close(clientFD)
                stop()
                onCallback(.success(parsed))
                return
            } else {
                Self.sendHTTP(clientFD: clientFD, status: "404 Not Found", html: "<html><body>Not Found</body></html>")
                Darwin.close(clientFD)
            }
        }
    }

    func stop() {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        stopped = true
        let fd = listenFD
        listenFD = -1
        lock.unlock()
        if fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
    }

    private static func sendHTTP(clientFD: Int32, status: String, html: String) {
        let bodyData = Data(html.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(bodyData)
        payload.withUnsafeBytes { ptr in
            if let base = ptr.baseAddress {
                _ = Darwin.send(clientFD, base, payload.count, 0)
            }
        }
    }

    private static func responseHTML(title: String, body: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="ru">
        <head>
        <meta charset="utf-8">
        <title>\(title)</title>
        <style>
          body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; background: #0f172a; color: #f8fafc; display: flex; align-items: center; justify-content: center; height: 100vh; margin: 0; }
          .card { background: rgba(30, 41, 59, 0.9); border: 1px solid rgba(148, 163, 184, 0.25); border-radius: 16px; padding: 28px 32px; max-width: 420px; text-align: center; }
          h1 { margin: 0 0 10px; font-size: 20px; color: #38bdf8; }
          p { margin: 0; font-size: 14px; line-height: 1.5; color: #cbd5e1; }
        </style>
        </head>
        <body>
          <div class="card">
            <h1>\(title)</h1>
            <p>\(body)</p>
          </div>
        </body>
        </html>
        """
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
    public static let secretKey = "grok-oauth"

    // MARK: - Pure Testable Helpers

    public static func generatePKCE() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64URLEncode(Data(bytes))
        let digest = SHA256.hash(data: Data(verifier.utf8))
        let challenge = base64URLEncode(Data(digest))
        return (verifier, challenge)
    }

    public static func generateState() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URLEncode(Data(bytes))
    }

    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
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
        guard let firstLine = rawHTTPRequest.split(whereSeparator: \.isNewline).first else {
            return nil
        }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let target = String(parts[1])
        guard target.hasPrefix("/callback") else {
            return nil
        }
        guard let comps = URLComponents(string: "http://127.0.0.1\(target)") else {
            return nil
        }
        let items = comps.queryItems ?? []
        let code = items.first(where: { $0.name == "code" })?.value
        let state = items.first(where: { $0.name == "state" })?.value
        let error = items.first(where: { $0.name == "error_description" })?.value
            ?? items.first(where: { $0.name == "error" })?.value
        return (code, state, error)
    }

    // MARK: - Token Persistence

    public static func loadTokens(from configStore: ConfigStore) -> GrokOAuthTokens? {
        guard let raw = configStore.secret(for: secretKey),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(GrokOAuthTokens.self, from: data)
    }

    public static func saveTokens(_ tokens: GrokOAuthTokens, to configStore: ConfigStore) {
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
        session: GrokOAuthSession? = nil,
        onOpenURL: @escaping @Sendable (URL) -> Void,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> Result<GrokOAuthTokens, Error> {
        onStatus("Подготовка OAuth авторизации...")
        let endpoints = await discoverEndpoints()
        let pkce = generatePKCE()
        let expectedState = generateState()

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
                saveTokens(tokens, to: configStore)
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

    public static func refreshTokens(_ tokens: GrokOAuthTokens, configStore: ConfigStore) async -> GrokOAuthTokens? {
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
            saveTokens(updated, to: configStore)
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

    public static func fetchBillingUsage(configStore: ConfigStore) async -> UsageFetchResult {
        guard var tokens = loadTokens(from: configStore) else {
            return .needsAuth(reason: "Войдите в Grok через браузер (OAuth)")
        }

        if let expiresAt = tokens.expiresAt, expiresAt.timeIntervalSinceNow < 60 {
            if let refreshed = await refreshTokens(tokens, configStore: configStore) {
                tokens = refreshed
            }
        }

        let firstAttempt = await performBillingRequest(tokens: tokens)
        switch firstAttempt {
        case .unauthorized:
            if let refreshed = await refreshTokens(tokens, configStore: configStore) {
                let retry = await performBillingRequest(tokens: refreshed)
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
            return .failure(msg, rawDebug: raw)
        }
    }

    private enum BillingCallResult {
        case success(UsageSnapshot)
        case unauthorized
        case failure(String, rawDebug: String?)
    }

    private static func performBillingRequest(tokens: GrokOAuthTokens) async -> BillingCallResult {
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
                sourceLabel: "Grok OAuth"
            ) {
                return .success(snapshot)
            }

            // Fallback: check web-style rate-limits fields if billing endpoint returned them
            if let webFallback = GrokParsers.parseGrokWebResponses(
                rateLimitPayloads: [("Billing", json)],
                billingJSON: json,
                subscriptionJSON: json,
                rawCombinedJSON: rawText
            ) {
                return .success(UsageSnapshot(
                    providerId: "grok",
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
