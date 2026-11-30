import Foundation

public enum UsageFetchResult: Sendable {
    case success(UsageSnapshot)
    case needsAuth(reason: String)
    case failure(String, rawDebug: String? = nil)
    case planned(note: String)
}

public protocol UsageProvider: Sendable {
    var config: ProviderConfig { get }
    func fetchUsage() async -> UsageFetchResult
}
