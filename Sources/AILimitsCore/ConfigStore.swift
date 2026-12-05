import Foundation

public final class ConfigStore: @unchecked Sendable {
    public let baseDirectoryURL: URL
    private let configURL: URL
    private let cacheURL: URL
    private let secretsURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let lock = NSLock()

    public init(directoryURL: URL? = nil) {
        let base: URL
        if let directoryURL {
            base = directoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            base = appSupport.appendingPathComponent("AILimits", isDirectory: true)
        }
        self.baseDirectoryURL = base
        self.configURL = base.appendingPathComponent("config.json")
        self.cacheURL = base.appendingPathComponent("cache.json")
        self.secretsURL = base.appendingPathComponent("secrets.json")

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)
    }

    public func loadSettings() -> AppSettings {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: configURL),
              var decoded = try? decoder.decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        // Seed newly added built-in provider kinds once without resurrecting user-deleted accounts.
        let alreadySeeded = Set(decoded.seededBuiltInKinds ?? [])
        let existingKinds = Set(decoded.providers.map(\.kind))
        var mutated = false
        for builtin in ProviderConfig.defaultProviders()
        where !alreadySeeded.contains(builtin.kind) && !existingKinds.contains(builtin.kind) {
            decoded.providers.append(builtin)
            mutated = true
        }
        let allBuiltInKinds = ProviderConfig.defaultProviders().map(\.kind)
        if decoded.seededBuiltInKinds == nil || !Set(allBuiltInKinds).isSubset(of: alreadySeeded) {
            var merged = decoded.seededBuiltInKinds ?? []
            for kind in allBuiltInKinds where !merged.contains(kind) {
                merged.append(kind)
            }
            decoded.seededBuiltInKinds = merged
            mutated = true
        }
        // Keep Antigravity display name in sync (quotas are from Antigravity, not AI Studio).
        if let idx = decoded.providers.firstIndex(where: { $0.id == "gemini-antigravity" }),
           decoded.providers[idx].name == "Gemini / Antigravity" || decoded.providers[idx].name == "Gemini" {
            decoded.providers[idx].name = "Antigravity"
            mutated = true
        }
        // One-shot: turn on Claude after it graduated from the «Скоро» placeholder.
        let claudePromoKey = "ailimits.claude.enabledFromPlaceholder"
        if !UserDefaults.standard.bool(forKey: claudePromoKey),
           let idx = decoded.providers.firstIndex(where: { $0.id == "claude" }),
           !decoded.providers[idx].isEnabled {
            decoded.providers[idx].isEnabled = true
            UserDefaults.standard.set(true, forKey: claudePromoKey)
            mutated = true
        }
        if mutated {
            do {
                try ensureDirectory()
                let data = try encoder.encode(decoded)
                try data.write(to: configURL, options: [.atomic])
            } catch {
                // Best-effort; in-memory list still includes the update.
            }
        }
        return decoded
    }

    public func saveSettings(_ settings: AppSettings) {
        lock.lock()
        defer { lock.unlock() }
        do {
            try ensureDirectory()
            let data = try encoder.encode(settings)
            try data.write(to: configURL, options: [.atomic])
        } catch {
            // Best-effort persistence
        }
    }

    public func loadCache() -> [String: UsageSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? decoder.decode([String: UsageSnapshot].self, from: data) else {
            return [:]
        }
        return decoded
    }

    public func saveCache(_ snapshots: [String: UsageSnapshot]) {
        lock.lock()
        defer { lock.unlock() }
        do {
            try ensureDirectory()
            let data = try encoder.encode(snapshots)
            try data.write(to: cacheURL, options: [.atomic])
        } catch {
            // Best-effort cache persistence
        }
    }

    public func loadAllSecrets() -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return loadSecretsLocked()
    }

    public func secret(for providerId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        let value = loadSecretsLocked()[providerId]
        if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return value
        }
        return nil
    }

    @discardableResult
    public func setSecret(_ secret: String?, for providerId: String) -> Error? {
        lock.lock()
        defer { lock.unlock() }
        var all = loadSecretsLocked()
        if let secret, !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            all[providerId] = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            all.removeValue(forKey: providerId)
        }
        return saveSecretsLocked(all)
    }

    /// Removes all stored secrets (manual cookie/key + OAuth token entries) for a provider account.
    @discardableResult
    public func clearAllSecrets(for providerId: String, kind: ProviderKind? = nil) -> Error? {
        var lastError: Error?
        if let err = setSecret(nil, for: providerId) {
            lastError = err
        }
        switch kind {
        case .grok:
            if let err = GrokOAuthService.clearTokens(in: self, providerId: providerId) {
                lastError = err
            }
        case .chatgpt:
            if let err = ChatGPTOAuthService.clearTokens(in: self, providerId: providerId) {
                lastError = err
            }
        case .geminiAntigravity:
            if let err = AntigravityOAuthService.clearTokens(in: self, providerId: providerId) {
                lastError = err
            }
        case .claude:
            if let err = ClaudeOAuthService.clearTokens(in: self, providerId: providerId) {
                lastError = err
            }
        case .zcode, .customHTTP, .customScript:
            break
        case nil:
            for err in [
                GrokOAuthService.clearTokens(in: self, providerId: providerId),
                ChatGPTOAuthService.clearTokens(in: self, providerId: providerId),
                AntigravityOAuthService.clearTokens(in: self, providerId: providerId),
                ClaudeOAuthService.clearTokens(in: self, providerId: providerId)
            ].compactMap({ $0 }) {
                lastError = err
            }
        }
        return lastError
    }

    private func loadSecretsLocked() -> [String: String] {
        guard let data = try? Data(contentsOf: secretsURL),
              let decoded = try? decoder.decode([String: String].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveSecretsLocked(_ secrets: [String: String]) -> Error? {
        do {
            try ensureDirectory()
            let data = try encoder.encode(secrets)
            try data.write(to: secretsURL, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: secretsURL.path)
            return nil
        } catch {
            return error
        }
    }
}
