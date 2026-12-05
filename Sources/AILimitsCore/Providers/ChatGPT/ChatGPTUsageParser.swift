import Foundation

public enum ChatGPTUsageParser {
    public static func parseWhamUsage(
        json: Any,
        rawJSON: String,
        accountFallback: String?,
        providerId: String = ChatGPTOAuthService.legacyProviderId
    ) -> UsageSnapshot? {
        guard let root = json as? [String: Any] else { return nil }

        let email = root["email"] as? String
        let accountLabel = email ?? accountFallback
        let planName = (root["plan_type"] as? String).map(capitalizePlanType)

        var fiveHour: LimitWindow?
        var weekly: LimitWindow?
        var extraWindows: [LimitWindow] = []

        if let rateLimit = root["rate_limit"] as? [String: Any] {
            for (slot, value) in rateLimit.sorted(by: { $0.key < $1.key }) {
                guard let dict = value as? [String: Any],
                      let window = parseRateLimitWindow(dict, slotKey: slot) else {
                    continue
                }
                switch window.kind {
                case .fiveHour where fiveHour == nil:
                    fiveHour = window
                case .weekly where weekly == nil:
                    weekly = window
                default:
                    extraWindows.append(window)
                }
            }
        }

        if let credits = root["credits"] as? [String: Any],
           (credits["has_credits"] as? Bool) == true,
           (credits["unlimited"] as? Bool) != true,
           let balance = Formatting.parseDouble(credits["balance"]) {
            extraWindows.append(
                LimitWindow(
                    id: "wham-credits",
                    title: "Кредиты",
                    kind: .custom("Кредиты"),
                    usedPercent: balance > 0 ? 0 : 100,
                    usedValue: nil,
                    limitValue: balance,
                    unit: "$"
                )
            )
        }

        guard fiveHour != nil || weekly != nil || !extraWindows.isEmpty else { return nil }

        return UsageSnapshot(
            providerId: providerId,
            accountLabel: accountLabel,
            planName: planName,
            fiveHour: fiveHour,
            weekly: weekly,
            extraWindows: extraWindows,
            sourceLabel: "ChatGPT OAuth",
            rawDebugJSON: rawJSON
        )
    }

    private static func capitalizePlanType(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return raw }
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst().lowercased()
    }

    private static func parseRateLimitWindow(_ dict: [String: Any], slotKey: String) -> LimitWindow? {
        let secondsRaw = dict["limit_window_seconds"]
        guard let windowSeconds = parseWindowSeconds(secondsRaw) else { return nil }

        guard let usedPercent = Formatting.parseDouble(dict["used_percent"]) else { return nil }

        let kind = classifyByWindowSeconds(windowSeconds)
        let title: String
        switch kind {
        case .fiveHour:
            title = "5ч"
        case .weekly:
            title = "Неделя"
        default:
            title = slotKey
        }

        let resetsAt = Formatting.parseFlexibleDate(dict["reset_at"])

        return LimitWindow(
            id: "wham-\(slotKey)",
            title: title,
            kind: kind,
            usedPercent: usedPercent,
            resetsAt: resetsAt,
            windowSeconds: windowSeconds
        )
    }

    private static func parseWindowSeconds(_ value: Any?) -> Int? {
        guard let d = Formatting.parseDouble(value) else { return nil }
        return Int(d.rounded())
    }

    private static func classifyByWindowSeconds(_ seconds: Int) -> LimitWindowKind {
        if seconds >= 3 * 86_400 && seconds <= 10 * 86_400 {
            return .weekly
        }
        if abs(seconds - 18_000) <= 600 {
            return .fiveHour
        }
        return .session(seconds: seconds)
    }
}