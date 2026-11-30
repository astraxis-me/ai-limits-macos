import Foundation

enum AppVersion {
    /// Marketing version from Info.plist (`CFBundleShortVersionString`), e.g. `1.0.0`.
    static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// GitHub repo that publishes release zips for auto-update.
    static var githubOwner: String {
        Bundle.main.object(forInfoDictionaryKey: "AILimitsUpdateGitHubOwner") as? String ?? "astraxis-me"
    }

    static var githubRepo: String {
        Bundle.main.object(forInfoDictionaryKey: "AILimitsUpdateGitHubRepo") as? String ?? "ai-limits-macos"
    }

    static var releasesAPIURL: URL {
        URL(string: "https://api.github.com/repos/\(githubOwner)/\(githubRepo)/releases/latest")!
    }

    static var releasesPageURL: URL {
        URL(string: "https://github.com/\(githubOwner)/\(githubRepo)/releases")!
    }

    /// Compare dotted versions: `1.2.0` > `1.1.9`.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = normalize(candidate)
        let b = normalize(current)
        let n = max(a.count, b.count)
        for i in 0..<n {
            let lhs = i < a.count ? a[i] : 0
            let rhs = i < b.count ? b[i] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }

    private static func normalize(_ raw: String) -> [Int] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let withoutV = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        return withoutV.split(separator: ".").map { Int($0) ?? 0 }
    }
}
