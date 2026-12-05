import Foundation

public enum AntigravityQuotaParser {
    public static func parse(
        json: Any,
        rawJSON: String,
        email: String?,
        planName: String? = nil,
        providerId: String = AntigravityOAuthService.legacyProviderId
    ) -> UsageSnapshot? {
        let groups = extractGroups(from: json)
        guard !groups.isEmpty else { return nil }

        var fiveHour: LimitWindow?
        var weekly: LimitWindow?
        var extraWindows: [LimitWindow] = []

        for group in groups {
            let groupName = (group["displayName"] as? String) ?? (group["name"] as? String) ?? ""
            // Gemini/Antigravity widget shows Gemini quotas only — skip Claude/Anthropic buckets.
            if shouldSkipGroup(groupName) {
                continue
            }
            let buckets = (group["buckets"] as? [[String: Any]]) ?? []
            let isGeminiGroup = groupName.localizedCaseInsensitiveContains("gemini")

            for bucket in buckets {
                let bucketId = ((bucket["bucketId"] as? String) ?? (bucket["id"] as? String) ?? "")
                let bucketName = (bucket["displayName"] as? String) ?? (bucket["name"] as? String) ?? ""
                if shouldSkipGroup("\(bucketId) \(bucketName)") {
                    continue
                }
                guard let window = parseBucket(bucket, groupName: groupName, preferGeminiPrimary: isGeminiGroup) else {
                    continue
                }
                if isGeminiGroup {
                    switch window.kind {
                    case .fiveHour where fiveHour == nil:
                        fiveHour = window
                    case .weekly where weekly == nil:
                        weekly = window
                    default:
                        extraWindows.append(window)
                    }
                } else {
                    // Non-Gemini non-Claude groups (e.g. other models) stay as extras.
                    extraWindows.append(window)
                }
            }
        }

        guard fiveHour != nil || weekly != nil || !extraWindows.isEmpty else { return nil }

        return UsageSnapshot(
            providerId: providerId,
            accountLabel: email,
            planName: planName,
            fiveHour: fiveHour,
            weekly: weekly,
            extraWindows: extraWindows,
            sourceLabel: "Antigravity OAuth",
            rawDebugJSON: rawJSON
        )
    }

    private static func shouldSkipGroup(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("claude") || lower.contains("anthropic")
    }

    private static func extractGroups(from json: Any) -> [[String: Any]] {
        if let root = json as? [String: Any] {
            if let response = root["response"] as? [String: Any],
               let groups = response["groups"] as? [[String: Any]], !groups.isEmpty {
                return groups
            }
            if let groups = root["groups"] as? [[String: Any]], !groups.isEmpty {
                return groups
            }
            if let buckets = root["quotaBuckets"] as? [[String: Any]], !buckets.isEmpty {
                return [syntheticGeminiGroup(fromLegacyBuckets: buckets)]
            }
        }
        return []
    }

  private static func syntheticGeminiGroup(fromLegacyBuckets buckets: [[String: Any]]) -> [String: Any] {
        ["displayName": "Gemini Models", "buckets": buckets]
    }

    private static func parseBucket(
        _ bucket: [String: Any],
        groupName: String,
        preferGeminiPrimary: Bool
    ) -> LimitWindow? {
        let bucketId = ((bucket["bucketId"] as? String) ?? (bucket["id"] as? String) ?? "").lowercased()
        let displayName = (bucket["displayName"] as? String) ?? (bucket["name"] as? String) ?? bucketId
        let windowField = (bucket["window"] as? String)?.lowercased() ?? ""
        let modelQuotaType = (bucket["modelQuotaType"] as? String)?.uppercased() ?? ""

        let remainingFraction = parseRemainingFraction(bucket)
        guard let remaining = remainingFraction else { return nil }
        let usedPercent = max(0, min(100, (1 - remaining) * 100))

        let kind: LimitWindowKind
        let windowSeconds: Int?
        if windowField == "5h" || bucketId.contains("5h") || modelQuotaType == "FIVE_HOUR" {
            kind = .fiveHour
            windowSeconds = 18_000
        } else if windowField == "weekly" || bucketId.contains("weekly") || modelQuotaType == "WEEKLY" {
            kind = .weekly
            windowSeconds = 604_800
        } else {
            kind = .custom(displayName)
            windowSeconds = nil
        }

        let title: String
        switch kind {
        case .fiveHour: title = "5ч"
        case .weekly: title = "Неделя"
        default:
            title = preferGeminiPrimary ? displayName : "\(groupName): \(displayName)"
        }

        let resetsAt = Formatting.parseFlexibleDate(bucket["resetTime"] ?? bucket["reset_time"])

        return LimitWindow(
            id: "antigravity-\(bucketId.isEmpty ? UUID().uuidString : bucketId)",
            title: title,
            kind: kind,
            usedPercent: usedPercent,
            resetsAt: resetsAt,
            windowSeconds: windowSeconds
        )
    }

    private static func parseRemainingFraction(_ bucket: [String: Any]) -> Double? {
        if let direct = Formatting.parseDouble(bucket["remainingFraction"]) {
            return direct
        }
        if let nested = bucket["remaining"] as? [String: Any],
           let frac = Formatting.parseDouble(nested["remainingFraction"]) {
            return frac
        }
        return nil
    }
}