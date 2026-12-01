import Foundation

/// Fetches GLM Coding Plan / ZCode usage limits from Z.ai or BigModel monitor endpoint.
public final class ZCodeProvider: UsageProvider, @unchecked Sendable {
    public let config: ProviderConfig
    private let configStore: ConfigStore

    public init(config: ProviderConfig, configStore: ConfigStore) {
        self.config = config
        self.configStore = configStore
    }

    public func fetchUsage() async -> UsageFetchResult {
        guard let rawSecret = configStore.secret(for: config.id)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !rawSecret.isEmpty else {
            return .needsAuth(reason: "Добавьте API-ключ Z.ai / ZCode в настройках")
        }

        let token = Self.normalizedBearerToken(from: rawSecret)
        let region = config.zcodeRegion ?? .global
        var request = URLRequest(url: region.quotaEndpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = 12
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure("Некорректный ответ сервера Z.ai")
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return .needsAuth(reason: "Неверный или просроченный API-ключ Z.ai")
            }
            guard (200...299).contains(http.statusCode) else {
                return .failure("HTTP \(http.statusCode) от \(region.title)")
            }
            return Self.parseQuotaResponse(data, providerId: config.id, region: region)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    public static func normalizedBearerToken(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("bearer ") {
            return String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    public static func parseQuotaResponse(
        _ data: Data,
        providerId: String,
        region: ZCodeRegion
    ) -> UsageFetchResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure("Не удалось разобрать JSON ответа Z.ai")
        }

        let code = (root["code"] as? Int) ?? 200
        let success = (root["success"] as? Bool) ?? (code == 200)
        if code == 401 || code == 403 {
            return .needsAuth(reason: "Неверный или просроченный API-ключ Z.ai")
        }
        if !success {
            let msg = (root["msg"] as? String) ?? (root["message"] as? String) ?? "Ошибка API Z.ai (\(code))"
            return .failure(msg)
        }

        guard let payload = root["data"] as? [String: Any] else {
            return .failure("В ответе Z.ai отсутствует поле data")
        }

        let planName = (payload["level"] as? String)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0.prefix(1).uppercased() + $0.dropFirst() }

        let limits = payload["limits"] as? [[String: Any]] ?? []
        var fiveHour: LimitWindow?
        var weekly: LimitWindow?
        var extras: [LimitWindow] = []

        for (index, item) in limits.enumerated() {
            let type = (item["type"] as? String ?? "").uppercased()
            let unit = item["unit"] as? Int ?? 0
            let number = item["number"] as? Int ?? 0
            let usage = Self.doubleValue(item["usage"])
            let currentValue = Self.doubleValue(item["currentValue"])
            let rawPct = Self.doubleValue(item["percentage"])
            let usedPercent: Double = {
                if let rawPct { return rawPct }
                if let currentValue, let usage, usage > 0 {
                    return (currentValue / usage) * 100.0
                }
                return 0
            }()
            let resetsAt: Date? = Self.doubleValue(item["nextResetTime"]).map { ms in
                Date(timeIntervalSince1970: ms > 1_000_000_000_000 ? ms / 1000.0 : ms)
            }

            let isTokenOrCreditPool = (type == "TOKENS_LIMIT" || type == "CREDIT_LIMIT")
            if isTokenOrCreditPool && (unit == 3 || (unit == 0 && number == 5)) && fiveHour == nil {
                fiveHour = LimitWindow(
                    id: "\(providerId)-5h",
                    title: number > 0 ? "\(number)ч окно" : "5ч окно",
                    kind: .fiveHour,
                    usedPercent: usedPercent,
                    resetsAt: resetsAt,
                    windowSeconds: (number > 0 ? number : 5) * 3600
                )
            } else if isTokenOrCreditPool && weekly == nil {
                weekly = LimitWindow(
                    id: "\(providerId)-weekly",
                    title: "Неделя",
                    kind: .weekly,
                    usedPercent: usedPercent,
                    resetsAt: resetsAt,
                    windowSeconds: 7 * 86400
                )
            } else {
                let extraTitle = type == "TIME_LIMIT" ? "MCP / Поиск" : "Лимит \(index + 1)"
                extras.append(
                    LimitWindow(
                        id: "\(providerId)-extra-\(index)",
                        title: extraTitle,
                        kind: .custom(type),
                        usedPercent: usedPercent,
                        usedValue: type == "TIME_LIMIT" ? currentValue : nil,
                        limitValue: type == "TIME_LIMIT" ? usage : nil,
                        resetsAt: resetsAt
                    )
                )
            }
        }

        if fiveHour == nil && weekly == nil && extras.isEmpty {
            return .failure("Z.ai вернул пустой список лимитов")
        }

        return .success(
            UsageSnapshot(
                providerId: providerId,
                planName: planName,
                fiveHour: fiveHour,
                weekly: weekly,
                extraWindows: extras,
                fetchedAt: Date(),
                sourceLabel: region.title
            )
        )
    }

    private static func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s) }
        return nil
    }
}
