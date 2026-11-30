import Foundation
import WebKit

@MainActor
public final class GrokWebFetcher: NSObject, WKNavigationDelegate {
    public static let shared = GrokWebFetcher()

    private static let safariUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private lazy var webView: WKWebView = {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 320), configuration: config)
        view.customUserAgent = Self.safariUserAgent
        view.navigationDelegate = self
        return view
    }()

    private var navigationContinuation: CheckedContinuation<Void, Error>?
    private var navigationTimeoutTask: Task<Void, Never>?

    public func hasGrokSessionCookies() async -> Bool {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let grokCookies = cookies.filter { $0.domain.lowercased().contains("grok.com") }
        if grokCookies.isEmpty { return false }
        let authNames = Set(["sso", "sso-rw", "x-userid", "auth_token", "ct0"])
        if grokCookies.contains(where: { authNames.contains($0.name.lowercased()) }) {
            return true
        }
        // Fallback: any non-empty grok.com cookie set beyond trivial tracking
        return grokCookies.count >= 2
    }

    public func importCookies(_ cookies: [HTTPCookie]) async {
        let store = WKWebsiteDataStore.default().httpCookieStore
        for cookie in cookies {
            await store.setCookie(cookie)
        }
        // Force fresh navigation on next fetch so new cookies are applied cleanly
        if let blank = URL(string: "about:blank") {
            webView.load(URLRequest(url: blank))
        }
    }

    public func clearGrokSessionCookies() async {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let cookies = await store.allCookies()
        for cookie in cookies where cookie.domain.lowercased().contains("grok.com") || cookie.domain.lowercased().contains("x.ai") {
            await store.deleteCookie(cookie)
        }
    }

    public func fetchUsageFromWebSession() async -> UsageFetchResult {
        guard await hasGrokSessionCookies() else {
            return .needsAuth(reason: "Нет активной сессии grok.com — нажмите «Войти в grok.com»")
        }

        do {
            try await ensureOnGrokOrigin()
            let resultDict = try await executeSameOriginFetchJS()
            return parseCombinedJSResult(resultDict)
        } catch let error as NSError {
            return .failure("Ошибка веб-сессии grok.com: \(error.localizedDescription)")
        }
    }

    public func fetchWithManualCookie(cookieHeader: String) async -> UsageFetchResult {
        let trimmed = cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .needsAuth(reason: "Cookie для grok.com не задан")
        }

        let rateEndpoints: [(String, [String: Any])] = [
            ("DEFAULT grok-3", ["requestKind": "DEFAULT", "modelName": "grok-3"]),
            ("DEFAULT grok-4", ["requestKind": "DEFAULT", "modelName": "grok-4"]),
            ("REASONING grok-3", ["requestKind": "REASONING", "modelName": "grok-3"])
        ]

        var ratePayloads: [(String, Any)] = []
        var rawDebugDict: [String: Any] = [:]
        var gotAuthError = false

        for (label, body) in rateEndpoints {
            if let (status, json) = await performCookieRequest(
                urlString: "https://grok.com/rest/rate-limits",
                method: "POST",
                body: body,
                cookieHeader: trimmed
            ) {
                rawDebugDict[label] = ["status": status, "data": json ?? NSNull()]
                if status == 401 || status == 403 {
                    gotAuthError = true
                } else if status >= 200 && status < 300, let json {
                    ratePayloads.append((label, json))
                }
            }
        }

        var subscriptionJSON: Any?
        for subURL in ["https://grok.com/rest/subscriptions", "https://grok.com/rest/billing/usage", "https://grok.com/rest/user-settings"] {
            if let (status, json) = await performCookieRequest(
                urlString: subURL,
                method: "GET",
                body: nil,
                cookieHeader: trimmed
            ) {
                rawDebugDict[subURL] = ["status": status, "data": json ?? NSNull()]
                if status >= 200 && status < 300, let json {
                    if subscriptionJSON == nil {
                        subscriptionJSON = json
                    }
                }
            }
        }

        let rawJSON = prettyJSONString(rawDebugDict) ?? "{}"
        if gotAuthError && ratePayloads.isEmpty {
            return .needsAuth(reason: "Cookie устарел или недействителен (HTTP 401/403)")
        }

        if let snapshot = GrokParsers.parseGrokWebResponses(
            rateLimitPayloads: ratePayloads,
            billingJSON: nil,
            subscriptionJSON: subscriptionJSON,
            rawCombinedJSON: rawJSON
        ) {
            return .success(snapshot)
        }

        if ratePayloads.isEmpty {
            return .failure("Не удалось получить лимиты grok.com по Cookie", rawDebug: rawJSON)
        }
        return .failure("Ответ grok.com не содержит распознанных лимитов", rawDebug: rawJSON)
    }

    private func performCookieRequest(
        urlString: String,
        method: String,
        body: [String: Any]?,
        cookieHeader: String
    ) async -> (Int, Any?)? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = method
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://grok.com", forHTTPHeaderField: "Origin")
        request.setValue("https://grok.com/", forHTTPHeaderField: "Referer")
        request.setValue(Self.safariUserAgent, forHTTPHeaderField: "User-Agent")

        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = try? JSONSerialization.jsonObject(with: data)
            return (status, json)
        } catch {
            return nil
        }
    }

    private func ensureOnGrokOrigin() async throws {
        if let currentHost = webView.url?.host?.lowercased(), currentHost.contains("grok.com") {
            return
        }
        guard let url = URL(string: "https://grok.com/") else { return }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.navigationContinuation = continuation
            self.navigationTimeoutTask?.cancel()
            self.navigationTimeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, let cont = self.navigationContinuation else { return }
                self.navigationContinuation = nil
                cont.resume(throwing: NSError(domain: "GrokWebFetcher", code: -1001, userInfo: [
                    NSLocalizedDescriptionKey: "Таймаут загрузки grok.com"
                ]))
            }
            self.webView.load(URLRequest(url: url))
        }
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        navigationTimeoutTask?.cancel()
        navigationTimeoutTask = nil
        if let cont = navigationContinuation {
            navigationContinuation = nil
            cont.resume()
        }
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationTimeoutTask?.cancel()
        navigationTimeoutTask = nil
        if let cont = navigationContinuation {
            navigationContinuation = nil
            cont.resume(throwing: error)
        }
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationTimeoutTask?.cancel()
        navigationTimeoutTask = nil
        if let cont = navigationContinuation {
            navigationContinuation = nil
            cont.resume(throwing: error)
        }
    }

    private func executeSameOriginFetchJS() async throws -> [String: Any] {
        let js = """
        const safeFetch = async (url, options) => {
            try {
                const res = await fetch(url, { credentials: "include", ...options });
                const text = await res.text();
                let json = null;
                try { json = JSON.parse(text); } catch (e) {}
                return { status: res.status, ok: res.ok, json: json, text: json ? null : text.slice(0, 300) };
            } catch (e) {
                return { status: 0, ok: false, error: String(e) };
            }
        };

        const rateDefault3 = await safeFetch("/rest/rate-limits", {
            method: "POST",
            headers: { "Content-Type": "application/json", "Accept": "application/json" },
            body: JSON.stringify({ requestKind: "DEFAULT", modelName: "grok-3" })
        });
        const rateDefault4 = await safeFetch("/rest/rate-limits", {
            method: "POST",
            headers: { "Content-Type": "application/json", "Accept": "application/json" },
            body: JSON.stringify({ requestKind: "DEFAULT", modelName: "grok-4" })
        });
        const rateReasoning = await safeFetch("/rest/rate-limits", {
            method: "POST",
            headers: { "Content-Type": "application/json", "Accept": "application/json" },
            body: JSON.stringify({ requestKind: "REASONING", modelName: "grok-3" })
        });
        const subscriptions = await safeFetch("/rest/subscriptions", {
            method: "GET",
            headers: { "Accept": "application/json" }
        });
        const userSettings = await safeFetch("/rest/user-settings", {
            method: "GET",
            headers: { "Accept": "application/json" }
        });

        return {
            rateDefault3,
            rateDefault4,
            rateReasoning,
            subscriptions,
            userSettings,
            href: window.location.href
        };
        """

        let raw = try await webView.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page)
        return (raw as? [String: Any]) ?? [:]
    }

    private func parseCombinedJSResult(_ result: [String: Any]) -> UsageFetchResult {
        let rawJSON = prettyJSONString(result) ?? "{}"

        if let href = result["href"] as? String,
           href.lowercased().contains("accounts.x.ai") || href.lowercased().contains("login") {
            return .needsAuth(reason: "Требуется повторный вход на grok.com")
        }

        let rateKeys: [(key: String, label: String)] = [
            ("rateDefault3", "DEFAULT grok-3"),
            ("rateDefault4", "DEFAULT grok-4"),
            ("rateReasoning", "REASONING grok-3")
        ]

        var ratePayloads: [(String, Any)] = []
        var authFailures = 0

        for entry in rateKeys {
            if let block = result[entry.key] as? [String: Any] {
                let status = (block["status"] as? Int) ?? 0
                if status == 401 || status == 403 {
                    authFailures += 1
                } else if status >= 200 && status < 300, let json = block["json"], !(json is NSNull) {
                    ratePayloads.append((entry.label, json))
                }
            }
        }

        if authFailures == rateKeys.count {
            return .needsAuth(reason: "Сессия grok.com истекла — войдите заново")
        }

        let subBlock = result["subscriptions"] as? [String: Any]
        let subJSON = (subBlock?["ok"] as? Bool == true) ? subBlock?["json"] : nil
        let userBlock = result["userSettings"] as? [String: Any]
        let userJSON = (userBlock?["ok"] as? Bool == true) ? userBlock?["json"] : nil

        if let snapshot = GrokParsers.parseGrokWebResponses(
            rateLimitPayloads: ratePayloads,
            billingJSON: userJSON,
            subscriptionJSON: subJSON,
            rawCombinedJSON: rawJSON
        ) {
            return .success(snapshot)
        }

        if ratePayloads.isEmpty {
            return .needsAuth(reason: "Не удалось прочитать лимиты grok.com — проверьте вход в аккаунт")
        }

        return .failure("Формат ответа grok.com не распознан", rawDebug: rawJSON)
    }

    private func prettyJSONString(_ obj: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
