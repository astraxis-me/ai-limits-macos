import Foundation

public struct GrokCLIIdentity: Equatable, Sendable {
    public let email: String?
    public let teamId: String?
    public let authMode: String?
    public let accessToken: String?

    public init(email: String? = nil, teamId: String? = nil, authMode: String? = nil, accessToken: String? = nil) {
        self.email = email
        self.teamId = teamId
        self.authMode = authMode
        self.accessToken = accessToken
    }
}

public enum GrokParsers {
    public static func parseGrokAuthFile(data: Data) -> GrokCLIIdentity? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let email = firstString(in: root, keys: ["email", "user_email", "userEmail"])
            ?? JSONPathExtractor.extractString(from: root, path: "user.email")
        let teamId = firstString(in: root, keys: ["team_id", "teamId", "org_id"])
        let authMode = firstString(in: root, keys: ["auth_mode", "authMode", "mode"])
        let accessToken = firstString(in: root, keys: ["access_token", "accessToken", "token", "oauth_token"])

        if email == nil && teamId == nil && authMode == nil && accessToken == nil {
            return nil
        }
        return GrokCLIIdentity(email: email, teamId: teamId, authMode: authMode, accessToken: accessToken)
    }

    public static func parseACPBillingPayload(
        jsonObject: Any,
        identity: GrokCLIIdentity? = nil,
        rawJSON: String,
        sourceLabel: String = "Grok CLI",
        now: Date = Date(),
        providerId: String = GrokOAuthService.legacyProviderId
    ) -> UsageSnapshot? {
        guard let rootDict = jsonObject as? [String: Any] else { return nil }
        // OAuth billing (`cli-chat-proxy…/v1/billing`) wraps payload in `config`;
        // ACP CLI wraps it in `result`.
        let root = (rootDict["result"] as? [String: Any])
            ?? (rootDict["config"] as? [String: Any])
            ?? rootDict

        let planName = firstString(in: root, keys: [
            "subscription_tier", "subscriptionTier", "tier", "plan", "plan_name", "planName"
        ]) ?? JSONPathExtractor.extractString(from: root, path: "subscription.tier")
            // xAI flag for The X Subscription shared weekly pool (Grok + Cursor).
            ?? (root["isUnifiedBillingUser"] as? Bool == true ? "X Subscription" : nil)

        var fiveHour: LimitWindow?
        var weekly: LimitWindow?
        var extra: [LimitWindow] = []

        var candidates: [(name: String?, dict: [String: Any])] = []

        // Unified OAuth credits window: creditUsagePercent + currentPeriod
        if let creditPct = firstDouble(in: root, keys: ["creditUsagePercent", "credit_usage_percent"]),
           weekly == nil {
            let period = (root["currentPeriod"] as? [String: Any]) ?? [:]
            let periodType = firstString(in: period, keys: ["type", "period_type", "periodType"]) ?? "WEEKLY"
            let endDate = firstDate(
                in: period,
                keys: ["end", "endsAt", "ends_at", "resetsAt", "reset_at"],
                now: now
            ) ?? firstDate(in: root, keys: ["billingPeriodEnd", "billing_period_end"], now: now)
            let kind = classifyWindowKind(label: periodType, windowSeconds: nil)
            let window = LimitWindow(
                id: "oauth-credit-usage",
                title: kind == .fiveHour ? "5ч" : "Неделя",
                kind: kind == .fiveHour ? .fiveHour : .weekly,
                usedPercent: creditPct,
                resetsAt: endDate,
                windowSeconds: kind == .fiveHour ? 18_000 : 604_800
            )
            if kind == .fiveHour {
                fiveHour = window
            } else {
                weekly = window
            }
        }

        for key in ["periods", "usage_periods", "usagePeriods", "windows", "rate_limits", "rateLimits"] {
            if let arr = root[key] as? [[String: Any]] {
                for item in arr {
                    candidates.append((firstString(in: item, keys: ["name", "label", "kind", "period_type", "periodType", "type", "id"]), item))
                }
            } else if let dict = root[key] as? [String: Any] {
                for (subKey, subVal) in dict.sorted(by: { $0.key < $1.key }) {
                    if let item = subVal as? [String: Any] {
                        candidates.append((subKey, item))
                    }
                }
            }
        }

        // Skip productUsage / product_usage — those are shares of the same weekly credit pool
        // (GrokBot, Cursor, GrokAppBuilder), not independent limits.
        for containerKey in ["config_usage", "configUsage", "quota", "quotas"] {
            if let sub = root[containerKey] as? [String: Any] {
                collectNestedWindowDicts(from: sub, prefix: nil, into: &candidates)
            } else if let arr = root[containerKey] as? [[String: Any]] {
                for item in arr {
                    candidates.append((firstString(in: item, keys: ["name", "label", "kind", "type", "product"]), item))
                }
            }
        }

        for (index, candidate) in candidates.enumerated() {
            guard let window = parseGenericWindow(
                dict: candidate.dict,
                fallbackName: candidate.name ?? "window-\(index)",
                now: now
            ) else { continue }

            switch window.kind {
            case .fiveHour:
                // Only keep explicitly labeled 5h periods (rare on consumer Unified billing).
                if fiveHour == nil {
                    fiveHour = window
                } else {
                    extra.append(window)
                }
            case .weekly:
                if weekly == nil {
                    weekly = window
                } else {
                    extra.append(window)
                }
            case .session, .custom:
                // Short rolling/API rate windows are not consumer "5ч" limits — keep as named rows.
                extra.append(window)
            }
        }

        // Legacy fallback: monthlyLimit + usage.totalUsed
        if fiveHour == nil && weekly == nil && extra.isEmpty {
            if let monthlyLimit = firstDouble(in: root, keys: ["monthlyLimit", "monthly_limit"]),
               monthlyLimit > 0,
               let totalUsed = JSONPathExtractor.extractDouble(from: root, path: "usage.totalUsed")
                ?? firstDouble(in: root, keys: ["totalUsed", "total_used", "used"]) {
                let usedPct = (totalUsed / monthlyLimit) * 100.0
                let resetAt = firstDate(in: root, keys: ["resetAt", "reset_at", "resetsAt", "periodEnd", "period_end"], now: now)
                extra.append(
                    LimitWindow(
                        id: "monthly-legacy",
                        title: "Месяц",
                        kind: .custom("Месяц"),
                        usedPercent: usedPct,
                        usedValue: totalUsed,
                        limitValue: monthlyLimit,
                        unit: "кредитов",
                        resetsAt: resetAt
                    )
                )
            }
        }

        // Prepaid balance
        if let balanceWindow = parsePrepaidBalance(from: root) {
            extra.append(balanceWindow)
        }

        guard fiveHour != nil || weekly != nil || !extra.isEmpty else {
            return nil
        }

        return UsageSnapshot(
            providerId: providerId,
            accountLabel: identity?.email ?? identity?.teamId,
            planName: formatPlanName(planName),
            fiveHour: fiveHour,
            weekly: weekly,
            extraWindows: extra,
            fetchedAt: now,
            sourceLabel: sourceLabel,
            rawDebugJSON: rawJSON
        )
    }

    public static func parseGrokWebResponses(
        rateLimitPayloads: [(label: String, json: Any)],
        billingJSON: Any? = nil,
        subscriptionJSON: Any? = nil,
        rawCombinedJSON: String,
        now: Date = Date(),
        providerId: String = GrokOAuthService.legacyProviderId
    ) -> UsageSnapshot? {
        var fiveHour: LimitWindow?
        var weekly: LimitWindow?
        var extra: [LimitWindow] = []

        var planName: String?
        var accountLabel: String?

        for subObj in [subscriptionJSON, billingJSON].compactMap({ $0 }) {
            if let dict = subObj as? [String: Any] {
                planName = planName ?? findPlanName(in: dict)
                accountLabel = accountLabel ?? firstString(in: dict, keys: ["email", "username", "handle", "userId"])
                if let subSnapshot = parseACPBillingPayload(
                    jsonObject: dict,
                    identity: nil,
                    rawJSON: rawCombinedJSON,
                    now: now,
                    providerId: providerId
                ) {
                    if fiveHour == nil { fiveHour = subSnapshot.fiveHour }
                    if weekly == nil { weekly = subSnapshot.weekly }
                    extra.append(contentsOf: subSnapshot.extraWindows)
                    planName = planName ?? subSnapshot.planName
                }
            } else if let arr = subObj as? [[String: Any]] {
                for dict in arr {
                    planName = planName ?? findPlanName(in: dict)
                    if let subSnapshot = parseACPBillingPayload(
                        jsonObject: dict,
                        identity: nil,
                        rawJSON: rawCombinedJSON,
                        now: now,
                        providerId: providerId
                    ) {
                        if fiveHour == nil { fiveHour = subSnapshot.fiveHour }
                        if weekly == nil { weekly = subSnapshot.weekly }
                        extra.append(contentsOf: subSnapshot.extraWindows)
                    }
                }
            }
        }

        for (label, payload) in rateLimitPayloads {
            guard let dict = payload as? [String: Any] else { continue }
            planName = planName ?? findPlanName(in: dict)

            // Some payloads return nested effort blocks or rateLimits list
            var items: [(String, [String: Any])] = []
            if let low = dict["lowEffortRateLimits"] as? [String: Any] {
                items.append(("Базовый (\(label))", low))
            }
            if let high = dict["highEffortRateLimits"] as? [String: Any] {
                items.append(("Thinking (\(label))", high))
            }
            if let list = dict["rateLimits"] as? [[String: Any]] {
                for (idx, item) in list.enumerated() {
                    let itemLabel = firstString(in: item, keys: ["requestKind", "modelName", "name"]) ?? "\(label)-\(idx)"
                    items.append((itemLabel, item))
                }
            }
            if items.isEmpty {
                items.append((label, dict))
            }

            for (itemLabel, itemDict) in items {
                guard let window = parseWebRateLimitWindow(dict: itemDict, label: itemLabel, now: now) else {
                    continue
                }
                if case .weekly = window.kind {
                    if weekly == nil {
                        weekly = window
                    } else if !extra.contains(where: { $0.id == window.id }) {
                        extra.append(window)
                    }
                } else if window.windowSeconds ?? 0 >= 3 * 86_400 {
                    if weekly == nil {
                        weekly = LimitWindow(
                            id: window.id,
                            title: "Неделя",
                            kind: .weekly,
                            usedPercent: window.usedPercent,
                            usedValue: window.usedValue,
                            limitValue: window.limitValue,
                            unit: window.unit,
                            resetsAt: window.resetsAt,
                            windowSeconds: window.windowSeconds
                        )
                    }
                } else if case .fiveHour = window.kind, fiveHour == nil {
                    // Explicit five-hour period only — do not invent "5ч" from generic rate windows.
                    fiveHour = window
                } else if !extra.contains(where: { $0.id == window.id || $0.title == window.title }) {
                    extra.append(window)
                }
            }
        }

        guard fiveHour != nil || weekly != nil || !extra.isEmpty else {
            return nil
        }

        return UsageSnapshot(
            providerId: providerId,
            accountLabel: accountLabel,
            planName: formatPlanName(planName),
            fiveHour: fiveHour,
            weekly: weekly,
            extraWindows: extra,
            fetchedAt: now,
            sourceLabel: "grok.com",
            rawDebugJSON: rawCombinedJSON
        )
    }

    private static func parseWebRateLimitWindow(dict: [String: Any], label: String, now: Date) -> LimitWindow? {
        let windowSeconds = firstInt(in: dict, keys: ["windowSizeSeconds", "window_size_seconds", "windowSeconds", "durationSeconds"])
        let waitSeconds = firstDouble(in: dict, keys: ["waitTimeSeconds", "wait_time_seconds", "retryAfterSeconds"])
        let explicitReset = firstDate(in: dict, keys: ["resetAt", "reset_at", "resetsAt", "windowResetAt", "nextResetAt"], now: now)
        let resetsAt = explicitReset ?? (waitSeconds.flatMap { $0 > 0 ? now.addingTimeInterval($0) : nil })

        // Queries-based quota
        if let remainingQ = firstDouble(in: dict, keys: ["remainingQueries", "remaining_queries"]) {
            let totalQ = firstDouble(in: dict, keys: ["totalQueries", "total_queries", "maxQueries", "limitQueries", "limit"])
            let usedPercent: Double
            let usedValue: Double?
            if let totalQ, totalQ > 0 {
                usedValue = max(0, totalQ - remainingQ)
                usedPercent = ((totalQ - remainingQ) / totalQ) * 100.0
            } else if let pct = firstDouble(in: dict, keys: ["usedPercent", "used_percent", "usedPercentage"]) {
                usedPercent = pct
                usedValue = nil
            } else {
                // If totalQueries isn't returned, still show remaining queries if wait time > 0 (exhausted)
                usedPercent = remainingQ <= 0 ? 100 : 0
                usedValue = nil
            }
            let kind = classifyWindowKind(label: label, windowSeconds: windowSeconds)
            let shortTitle = shortTitleForWebWindow(label: label, kind: kind, windowSeconds: windowSeconds)
            return LimitWindow(
                id: "web-\(label.lowercased().replacingOccurrences(of: " ", with: "-"))",
                title: shortTitle,
                kind: kind,
                usedPercent: usedPercent,
                usedValue: usedValue,
                limitValue: totalQ,
                unit: "запр.",
                resetsAt: resetsAt,
                windowSeconds: windowSeconds
            )
        }

        // Token-based quota
        if let remainingT = firstDouble(in: dict, keys: ["remainingTokens", "remaining_tokens"]) {
            let totalT = firstDouble(in: dict, keys: ["totalTokens", "total_tokens", "maxTokens", "limitTokens"])
            if let totalT, totalT > 0 {
                let usedT = max(0, totalT - remainingT)
                let usedPercent = (usedT / totalT) * 100.0
                let kind = classifyWindowKind(label: label, windowSeconds: windowSeconds)
                let shortTitle = shortTitleForWebWindow(label: label, kind: kind, windowSeconds: windowSeconds)
                return LimitWindow(
                    id: "web-tokens-\(label.lowercased().replacingOccurrences(of: " ", with: "-"))",
                    title: shortTitle,
                    kind: kind,
                    usedPercent: usedPercent,
                    usedValue: usedT,
                    limitValue: totalT,
                    unit: "ток.",
                    resetsAt: resetsAt,
                    windowSeconds: windowSeconds
                )
            }
        }

        // Percentage fallback
        if let window = parseGenericWindow(dict: dict, fallbackName: label, now: now) {
            return window
        }

        return nil
    }

    private static func parseGenericWindow(dict: [String: Any], fallbackName: String, now: Date) -> LimitWindow? {
        let windowSeconds = firstInt(in: dict, keys: [
            "window_seconds", "windowSeconds", "windowSizeSeconds", "duration_seconds", "durationSeconds"
        ])

        var usedPercent: Double?
        var usedVal = firstDouble(in: dict, keys: ["used", "used_value", "usedValue", "consumed", "totalUsed", "total_used", "spent"])
        let limitVal = firstDouble(in: dict, keys: ["limit", "max", "quota", "total", "cap", "total_limit", "totalLimit"])
        let remainingVal = firstDouble(in: dict, keys: ["remaining", "remaining_value", "remainingValue", "left"])

        if let explicitUsedPct = firstDouble(in: dict, keys: [
            "used_percent", "usedPercent", "used_percentage", "usedPercentage",
            "usagePercent", "usage_percent", "creditUsagePercent", "credit_usage_percent",
            "utilization", "percent_used"
        ]) {
            // Normalize 0...1 fraction if small and <= 1? Be careful: 1% is 1.0, so only treat keys named utilization < 1 if <= 1 and fractional
            if explicitUsedPct > 0 && explicitUsedPct < 1.0 && dict["utilization"] != nil {
                usedPercent = explicitUsedPct * 100.0
            } else {
                usedPercent = explicitUsedPct
            }
        } else if let remainingPct = firstDouble(in: dict, keys: [
            "remaining_percent", "remainingPercent", "remaining_percentage", "remainingPercentage"
        ]) {
            usedPercent = 100.0 - remainingPct
        } else if let usedVal, let limitVal, limitVal > 0 {
            usedPercent = (usedVal / limitVal) * 100.0
        } else if let remainingVal, let limitVal, limitVal > 0 {
            usedVal = max(0, limitVal - remainingVal)
            usedPercent = ((limitVal - remainingVal) / limitVal) * 100.0
        }

        guard let finalUsedPct = usedPercent else { return nil }

        let resetAt = firstDate(in: dict, keys: [
            "resets_at", "resetsAt", "reset_at", "resetAt", "period_end", "periodEnd", "end_time", "endTime", "next_reset", "waitTimeSeconds"
        ], now: now)

        let rawLabel = firstString(in: dict, keys: [
            "title", "label", "name", "product", "period_type", "periodType", "kind", "type"
        ]) ?? fallbackName
        let kind = classifyWindowKind(label: rawLabel, windowSeconds: windowSeconds)
        let title: String
        switch kind {
        case .fiveHour:
            title = "5ч"
        case .weekly:
            title = "Неделя"
        case .session(let secs):
            title = Formatting.windowDurationShortLabel(seconds: secs)
        case .custom:
            title = prettifyLabel(rawLabel)
        }

        let unit = firstString(in: dict, keys: ["unit", "currency"])

        return LimitWindow(
            id: "acp-\(rawLabel.lowercased().replacingOccurrences(of: " ", with: "-"))",
            title: title,
            kind: kind,
            usedPercent: finalUsedPct,
            usedValue: usedVal,
            limitValue: limitVal,
            unit: unit,
            resetsAt: resetAt,
            windowSeconds: windowSeconds
        )
    }

    private static func parsePrepaidBalance(from root: [String: Any]) -> LimitWindow? {
        if let balanceDict = (root["prepaid_balance"] as? [String: Any]) ?? (root["prepaidBalance"] as? [String: Any]) {
            let remaining = firstDouble(in: balanceDict, keys: ["remaining", "balance", "amount", "available", "val", "value"])
            let total = firstDouble(in: balanceDict, keys: ["total", "initial", "limit"])
            let unit = firstString(in: balanceDict, keys: ["currency", "unit"]) ?? "$"
            // Skip empty prepaid objects like {"val":0} with no total — not a useful limit row.
            if let remaining, total != nil || remaining > 0 {
                let usedPct: Double
                if let total, total > 0 {
                    usedPct = ((total - remaining) / total) * 100.0
                } else {
                    usedPct = remaining > 0 ? 0 : 100
                }
                return LimitWindow(
                    id: "prepaid-balance",
                    title: "Баланс",
                    kind: .custom("Баланс"),
                    usedPercent: usedPct,
                    usedValue: total.map { max(0, $0 - remaining) },
                    limitValue: total ?? remaining,
                    unit: unit
                )
            }
        } else if let balanceVal = firstDouble(in: root, keys: ["prepaid_balance", "prepaidBalance"]) {
            return LimitWindow(
                id: "prepaid-balance",
                title: "Баланс",
                kind: .custom("Баланс"),
                usedPercent: balanceVal > 0 ? 0 : 100,
                usedValue: nil,
                limitValue: balanceVal,
                unit: "$"
            )
        }
        return nil
    }

    private static func collectNestedWindowDicts(
        from dict: [String: Any],
        prefix: String?,
        into out: inout [(name: String?, dict: [String: Any])]
    ) {
        let hasMetrics = firstDouble(in: dict, keys: [
            "used_percent", "usedPercent", "remaining_percent", "remainingPercent", "used", "remaining", "limit"
        ]) != nil

        if hasMetrics {
            out.append((prefix, dict))
            return
        }

        for (key, value) in dict.sorted(by: { $0.key < $1.key }) {
            let nextPrefix = prefix.map { "\($0) \(key)" } ?? key
            if let sub = value as? [String: Any] {
                collectNestedWindowDicts(from: sub, prefix: nextPrefix, into: &out)
            } else if let arr = value as? [[String: Any]] {
                for item in arr {
                    let itemName = firstString(in: item, keys: ["name", "label", "kind", "type", "period_type"]) ?? nextPrefix
                    out.append((itemName, item))
                }
            }
        }
    }

    private static func classifyWindowKind(label: String, windowSeconds: Int?) -> LimitWindowKind {
        let lower = label.lowercased()
        if lower.contains("week") || lower.contains("7d") || lower.contains("нед") || lower.contains("usage_period_type_weekly") {
            return .weekly
        }
        // Require an explicit five-hour label — Grok consumer UI has no standalone "5ч" quota.
        // API rate windows of ~18000s are shown as named session rows instead.
        if lower.contains("five_hour") || lower.contains("five-hour") || lower.contains("usage_period_type_five")
            || lower == "5h" || lower.contains("5_hour") || lower.contains("5 час") {
            return .fiveHour
        }
        if let windowSeconds {
            if windowSeconds >= 3 * 86_400 && windowSeconds <= 10 * 86_400 {
                return .weekly
            }
            if windowSeconds > 0 {
                return .session(seconds: windowSeconds)
            }
        }
        if lower.contains("default") || lower.contains("session") || lower.contains("rolling") || lower.contains("primary") {
            return .session(seconds: windowSeconds ?? 0)
        }
        return .custom(label)
    }

    private static func shortTitleForWebWindow(label: String, kind: LimitWindowKind, windowSeconds: Int?) -> String {
        switch kind {
        case .fiveHour:
            return "5ч"
        case .weekly:
            return "Неделя"
        case .session(let secs):
            let duration = secs > 0 ? Formatting.windowDurationShortLabel(seconds: secs) : nil
            let lower = label.lowercased()
            let base: String
            if lower.contains("reason") || lower.contains("think") {
                base = "Thinking"
            } else if lower.contains("default") || lower.contains("базов") {
                base = "Базовый"
            } else if lower.contains("grok-4") {
                base = "Grok 4"
            } else {
                base = prettifyLabel(label)
            }
            if let duration, !base.contains(duration) {
                return "\(base) · \(duration)"
            }
            return base
        case .custom:
            return prettifyLabel(label)
        }
    }

    private static func prettifyLabel(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return "Лимит" }
        return cleaned.prefix(1).uppercased() + cleaned.dropFirst()
    }

    private static func findPlanName(in dict: [String: Any]) -> String? {
        if let direct = firstString(in: dict, keys: [
            "subscription_tier", "subscriptionTier", "tier", "plan", "plan_name", "planName"
        ]) {
            return direct
        }
        for (_, val) in dict {
            if let sub = val as? [String: Any],
               let found = firstString(in: sub, keys: ["subscription_tier", "subscriptionTier", "tier", "plan_name", "planName"]) {
                return found
            }
        }
        return nil
    }

    private static func formatPlanName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if lower.contains("supergrok_heavy") || lower.contains("heavy") { return "SuperGrok Heavy" }
        if lower.contains("supergrok") || lower == "super" { return "SuperGrok" }
        if lower.contains("premium_plus") { return "X Premium+" }
        if lower == "unified" || lower.contains("x subscription") || lower.contains("the x") {
            return "X Subscription"
        }
        if lower.contains("premium") { return "Premium" }
        if lower == "free" { return "Free" }
        return trimmed
    }

    private static func firstString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let val = dict[key] as? String {
                let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func firstDouble(in dict: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            if let d = Formatting.parseDouble(dict[key]) {
                return d
            }
        }
        return nil
    }

    private static func firstInt(in dict: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let d = Formatting.parseDouble(dict[key]) {
                return Int(d.rounded())
            }
        }
        return nil
    }

    private static func firstDate(in dict: [String: Any], keys: [String], now: Date) -> Date? {
        for key in keys {
            if let d = Formatting.parseFlexibleDate(dict[key], now: now) {
                return d
            }
        }
        return nil
    }
}
