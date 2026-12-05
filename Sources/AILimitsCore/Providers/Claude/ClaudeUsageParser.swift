import Foundation

public enum ClaudeUsageParser {
    public static func parseOAuthUsage(
        json: Any,
        rawJSON: String,
        accountLabel: String?,
        planName: String?,
        sourceLabel: String = "Claude OAuth",
        providerId: String = ClaudeOAuthService.legacyProviderId
    ) -> UsageSnapshot? {
        guard let root = json as? [String: Any] else { return nil }

        let fiveHour = parseBucket(root["five_hour"], id: "claude-5h", title: "5ч", kind: .fiveHour, windowSeconds: 18_000)
        let weekly = parseBucket(root["seven_day"], id: "claude-7d", title: "Неделя", kind: .weekly, windowSeconds: 7 * 86_400)

        var extras: [LimitWindow] = []
        if let sonnet = parseBucket(
            root["seven_day_sonnet"],
            id: "claude-7d-sonnet",
            title: "Неделя · Sonnet",
            kind: .custom("sonnet-week"),
            windowSeconds: 7 * 86_400
        ) {
            extras.append(sonnet)
        }
        if let opus = parseBucket(
            root["seven_day_opus"],
            id: "claude-7d-opus",
            title: "Неделя · Opus",
            kind: .custom("opus-week"),
            windowSeconds: 7 * 86_400
        ) {
            extras.append(opus)
        }
        if let extra = parseBucket(
            root["extra_usage"],
            id: "claude-extra",
            title: "Extra usage",
            kind: .custom("extra"),
            windowSeconds: nil
        ) {
            extras.append(extra)
        }

        guard fiveHour != nil || weekly != nil || !extras.isEmpty else { return nil }

        return UsageSnapshot(
            providerId: providerId,
            accountLabel: accountLabel,
            planName: planName,
            fiveHour: fiveHour,
            weekly: weekly,
            extraWindows: extras,
            sourceLabel: sourceLabel,
            rawDebugJSON: rawJSON
        )
    }

    private static func parseBucket(
        _ value: Any?,
        id: String,
        title: String,
        kind: LimitWindowKind,
        windowSeconds: Int?
    ) -> LimitWindow? {
        guard let dict = value as? [String: Any] else { return nil }
        if (dict["is_enabled"] as? Bool) == false { return nil }
        let usedCredits = Formatting.parseDouble(dict["used_credits"])
        let monthlyLimit = Formatting.parseDouble(dict["monthly_limit"])
        let usedPercent: Double
        if let utilization = Formatting.parseDouble(dict["utilization"]) {
            usedPercent = max(0, min(100, utilization))
        } else if let usedCredits, let monthlyLimit, monthlyLimit > 0 {
            usedPercent = max(0, min(100, (usedCredits / monthlyLimit) * 100.0))
        } else {
            return nil
        }
        let resetsAt = Formatting.parseFlexibleDate(dict["resets_at"] ?? dict["resetsAt"])
        return LimitWindow(
            id: id,
            title: title,
            kind: kind,
            usedPercent: usedPercent,
            usedValue: usedCredits,
            limitValue: monthlyLimit,
            resetsAt: resetsAt,
            windowSeconds: windowSeconds
        )
    }
}
