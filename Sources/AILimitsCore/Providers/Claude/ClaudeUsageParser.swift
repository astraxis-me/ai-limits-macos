import Foundation

public enum ClaudeUsageParser {
    public static func parseOAuthUsage(
        json: Any,
        rawJSON: String,
        accountLabel: String?,
        planName: String?,
        sourceLabel: String = "Claude OAuth"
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
            providerId: "claude",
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
        guard let utilization = Formatting.parseDouble(dict["utilization"]) else { return nil }
        let usedPercent = max(0, min(100, utilization))
        let resetsAt = Formatting.parseFlexibleDate(dict["resets_at"] ?? dict["resetsAt"])
        return LimitWindow(
            id: id,
            title: title,
            kind: kind,
            usedPercent: usedPercent,
            resetsAt: resetsAt,
            windowSeconds: windowSeconds
        )
    }
}
