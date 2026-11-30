import Foundation

public enum JSONPathExtractor {
    public static func extract(from root: Any?, path: String?) -> Any? {
        guard let root, let path else { return nil }
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let normalized = trimmed
            .replacingOccurrences(of: "[", with: ".")
            .replacingOccurrences(of: "]", with: "")
        let components = normalized
            .split(separator: ".")
            .map(String.init)
            .filter { !$0.isEmpty }

        var current: Any = root
        for segment in components {
            if let dict = current as? [String: Any] {
                if let next = dict[segment] {
                    current = next
                    continue
                }
                // Case-insensitive fallback
                if let match = dict.first(where: { $0.key.caseInsensitiveCompare(segment) == .orderedSame }) {
                    current = match.value
                    continue
                }
                return nil
            } else if let array = current as? [Any], let index = Int(segment), index >= 0, index < array.count {
                current = array[index]
            } else {
                return nil
            }
        }
        if current is NSNull {
            return nil
        }
        return current
    }

    public static func extractDouble(from root: Any?, path: String?) -> Double? {
        Formatting.parseDouble(extract(from: root, path: path))
    }

    public static func extractString(from root: Any?, path: String?) -> String? {
        let value = extract(from: root, path: path)
        if let str = value as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let num = Formatting.parseDouble(value) {
            return Formatting.formatCount(num)
        }
        return nil
    }

    public static func extractDate(from root: Any?, path: String?, now: Date = Date()) -> Date? {
        Formatting.parseFlexibleDate(extract(from: root, path: path), now: now)
    }
}
