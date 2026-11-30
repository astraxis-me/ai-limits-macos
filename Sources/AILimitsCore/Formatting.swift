import Foundation

public enum Formatting {
    public static func countdownString(to date: Date?, now: Date = Date()) -> String {
        guard let date else { return "—" }
        let diff = Int(date.timeIntervalSince(now))
        if diff <= 0 {
            return "обновляется"
        }
        if diff < 60 {
            return "< 1м"
        }
        let days = diff / 86_400
        let hours = (diff % 86_400) / 3_600
        let minutes = (diff % 3_600) / 60

        if days > 0 {
            if hours > 0 {
                return "\(days)д \(hours)ч"
            }
            return "\(days)д"
        }
        if hours > 0 {
            if minutes > 0 {
                return "\(hours)ч \(minutes)м"
            }
            return "\(hours)ч"
        }
        return "\(minutes)м"
    }

    public static func relativeUpdatedString(from date: Date?, now: Date = Date()) -> String {
        guard let date else { return "не обновлялось" }
        let diff = max(0, Int(now.timeIntervalSince(date)))
        if diff < 15 {
            return "только что"
        }
        if diff < 60 {
            return "\(diff) сек назад"
        }
        let minutes = diff / 60
        if minutes < 60 {
            return "\(minutes) мин назад"
        }
        let hours = minutes / 60
        if hours < 24 {
            return "\(hours) ч назад"
        }
        let days = hours / 24
        return "\(days) д назад"
    }

    public static func formatPercent(_ value: Double) -> String {
        let clamped = max(0, min(100, value))
        return "\(Int(clamped.rounded()))%"
    }

    public static func formatCount(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.001 {
            return String(Int(value.rounded()))
        }
        return String(format: "%.1f", value)
    }

    public static func windowDurationShortLabel(seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "5ч" }
        if seconds >= 86_400 * 5 && seconds <= 86_400 * 9 {
            return "Неделя"
        }
        if seconds >= 86_400 {
            let days = Int((Double(seconds) / 86_400.0).rounded())
            return "\(days)д"
        }
        if seconds >= 3_600 {
            let hours = Int((Double(seconds) / 3_600.0).rounded())
            return "\(hours)ч"
        }
        let mins = max(1, seconds / 60)
        return "\(mins)м"
    }

    public static func parseFlexibleDate(_ value: Any?, now: Date = Date()) -> Date? {
        guard let value else { return nil }
        if let date = value as? Date {
            return date
        }
        if let number = parseDouble(value) {
            // Heuristic: > 1e12 is epoch milliseconds, > 1e9 is epoch seconds, otherwise relative seconds
            if number > 1_000_000_000_000 {
                return Date(timeIntervalSince1970: number / 1000.0)
            } else if number > 1_000_000_000 {
                return Date(timeIntervalSince1970: number)
            } else if number > 0 {
                return now.addingTimeInterval(number)
            }
            return nil
        }
        if let str = value as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return nil }
            if let num = Double(trimmed) {
                return parseFlexibleDate(num, now: now)
            }
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = isoFrac.date(from: trimmed) { return d }

            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            if let d = iso.date(from: trimmed) { return d }

            let rfc = DateFormatter()
            rfc.locale = Locale(identifier: "en_US_POSIX")
            rfc.dateFormat = "yyyy-MM-dd HH:mm:ss"
            if let d = rfc.date(from: trimmed) { return d }
        }
        return nil
    }

    public static func parseDouble(_ value: Any?) -> Double? {
        guard let value else { return nil }
        if let d = value as? Double { return d.isFinite ? d : nil }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber {
            // Avoid treating Bool as number
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            let d = n.doubleValue
            return d.isFinite ? d : nil
        }
        if let s = value as? String {
            let cleaned = s
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "%", with: "")
                .replacingOccurrences(of: ",", with: ".")
            return Double(cleaned)
        }
        return nil
    }
}
