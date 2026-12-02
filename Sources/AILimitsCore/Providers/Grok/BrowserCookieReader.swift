import Foundation
import AppKit
import SQLite3
import CommonCrypto
import CryptoKit
import Security

public enum BrowserKind: String, CaseIterable, Codable, Sendable {
    case auto
    case safari
    case chrome
    case arc
    case brave
    case edge
    case vivaldi
    case dia
    case comet
    case chromium
    case firefox
    case zen

    public var displayName: String {
        switch self {
        case .auto: return "Браузер по умолчанию"
        case .safari: return "Safari"
        case .chrome: return "Google Chrome"
        case .arc: return "Arc"
        case .brave: return "Brave"
        case .edge: return "Microsoft Edge"
        case .vivaldi: return "Vivaldi"
        case .dia: return "Dia"
        case .comet: return "Comet"
        case .chromium: return "Chromium"
        case .firefox: return "Firefox"
        case .zen: return "Zen"
        }
    }

    var chromiumAppSupportRelativePath: String? {
        switch self {
        case .chrome: return "Google/Chrome"
        case .arc: return "Arc/User Data"
        case .brave: return "BraveSoftware/Brave-Browser"
        case .edge: return "Microsoft Edge"
        case .vivaldi: return "Vivaldi"
        case .dia: return "Dia/User Data"
        case .comet: return "Comet"
        case .chromium: return "Chromium"
        default: return nil
        }
    }

    var keychainServiceNames: [String] {
        switch self {
        case .chrome: return ["Chrome Safe Storage"]
        case .arc: return ["Arc Safe Storage"]
        case .brave: return ["Brave Safe Storage"]
        case .edge: return ["Microsoft Edge Safe Storage"]
        case .vivaldi: return ["Vivaldi Safe Storage"]
        case .dia: return ["Dia Safe Storage"]
        case .comet: return ["Comet Safe Storage", "Perplexity Comet Safe Storage"]
        case .chromium: return ["Chromium Safe Storage"]
        default: return []
        }
    }
}

public enum BrowserCookieImportResult: Sendable {
    case success(cookies: [HTTPCookie], cookieHeader: String, browserName: String)
    case notFound(message: String)
    case needsFullDiskAccess(browserName: String)
    case keychainDenied(browserName: String)
}

public enum CookieHeaderParser {
    public static func extractCookieHeader(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Handle Copy as cURL
        if trimmed.lowercased().hasPrefix("curl ") || trimmed.contains(" -H ") || trimmed.contains(" -b ") || trimmed.contains("--cookie") {
            let patterns = [
                #"(?i)-H\s+['"]cookie:\s*([^'"]+)['"]"#,
                #"(?i)--header\s+['"]cookie:\s*([^'"]+)['"]"#,
                #"(?i)(?:-b|--cookie)\s+['"]([^'"]+)['"]"#
            ]
            for pattern in patterns {
                if let regex = try? NSRegularExpression(pattern: pattern),
                   let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
                   match.numberOfRanges > 1,
                   let range = Range(match.range(at: 1), in: trimmed) {
                    let extracted = String(trimmed[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !extracted.isEmpty { return extracted }
                }
            }
        }

        // Handle "Cookie: sso=..." prefix
        if trimmed.lowercased().hasPrefix("cookie:") {
            let value = trimmed.dropFirst("cookie:".count).trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }

        // Must look like cookie pairs (contains '=')
        guard trimmed.contains("=") else { return nil }
        return trimmed
    }
}

public enum BrowserCookieReader {
    private static let relevantAuthCookieNames: Set<String> = ["sso", "sso-rw", "x-userid", "auth_token", "ct0"]

    public static func defaultBrowserKind() -> BrowserKind {
        guard let url = URL(string: "https://grok.com"),
              let appURL = NSWorkspace.shared.urlForApplication(toOpen: url),
              let bundle = Bundle(url: appURL),
              let bundleId = bundle.bundleIdentifier?.lowercased() else {
            return .safari
        }

        switch bundleId {
        case let id where id.contains("com.apple.safari"): return .safari
        case let id where id.contains("com.google.chrome"): return .chrome
        case let id where id.contains("company.thebrowser.browser"): return .arc
        case let id where id.contains("company.thebrowser.dia"): return .dia
        case let id where id.contains("com.brave.browser"): return .brave
        case let id where id.contains("com.microsoft.edgemac"): return .edge
        case let id where id.contains("com.vivaldi.vivaldi"): return .vivaldi
        case let id where id.contains("ai.perplexity.comet"): return .comet
        case let id where id.contains("org.mozilla.firefox"): return .firefox
        case let id where id.contains("app.zen-browser.zen"): return .zen
        case let id where id.contains("org.chromium.chromium"): return .chromium
        default: return .safari
        }
    }

    public static func defaultBrowserDisplayName() -> String {
        guard let url = URL(string: "https://grok.com"),
              let appURL = NSWorkspace.shared.urlForApplication(toOpen: url) else {
            return defaultBrowserKind().displayName
        }
        let bundle = Bundle(url: appURL)
        if let displayName = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !displayName.isEmpty {
            return displayName
        }
        if let name = bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String, !name.isEmpty {
            return name
        }
        return appURL.deletingPathExtension().lastPathComponent
    }

    public static func importGrokCookies(preferred: BrowserKind = .auto) -> BrowserCookieImportResult {
        var order: [BrowserKind]
        if preferred == .auto {
            let def = defaultBrowserKind()
            let fallback: [BrowserKind] = [.chrome, .arc, .brave, .edge, .firefox, .zen, .safari, .dia, .comet, .vivaldi, .chromium]
            order = [def] + fallback.filter { $0 != def }
        } else {
            order = [preferred]
        }

        var lastNeedsFDA: BrowserCookieImportResult?
        var lastKeychainDenied: BrowserCookieImportResult?

        for browser in order {
            let result = importFromSingleBrowser(browser)
            switch result {
            case .success:
                return result
            case .needsFullDiskAccess:
                if preferred != .auto { return result }
                if lastNeedsFDA == nil { lastNeedsFDA = result }
            case .keychainDenied:
                if preferred != .auto { return result }
                if lastKeychainDenied == nil { lastKeychainDenied = result }
            case .notFound:
                if preferred != .auto { return result }
            }
        }

        if let lastKeychainDenied { return lastKeychainDenied }
        if let lastNeedsFDA { return lastNeedsFDA }
        return .notFound(message: "Куки grok.com не найдены. Убедитесь, что вы вошли на grok.com в браузере.")
    }

    /// Reads claude.ai session cookies ONLY from Keychain-free browsers (Safari, Firefox, Zen).
    /// Never queries macOS Keychain or Chromium Safe Storage.
    public static func importClaudeKeychainFreeCookies() -> BrowserCookieImportResult {
        var lastNeedsFDA: BrowserCookieImportResult?

        let safariResult = importSafariClaudeCookies()
        switch safariResult {
        case .success:
            return safariResult
        case .needsFullDiskAccess:
            lastNeedsFDA = safariResult
        case .notFound, .keychainDenied:
            break
        }

        for (folder, name) in [("Firefox", "Firefox"), ("zen", "Zen")] {
            let res = importMozillaClaudeCookies(folderName: folder, browserName: name)
            if case .success = res {
                return res
            }
        }

        if let lastNeedsFDA {
            return lastNeedsFDA
        }
        return .notFound(message: "Сессия claude.ai не найдена в Safari, Firefox или Zen.")
    }

    private static func importSafariClaudeCookies() -> BrowserCookieImportResult {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = [
            home.appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies"),
            home.appendingPathComponent("Library/Cookies/Cookies.binarycookies")
        ]

        var sawPermissionDenied = false
        for url in paths {
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                let data = try Data(contentsOf: url)
                let cookies = parseBinaryCookiesData(data, domainFilter: "claude.ai")
                if let header = buildClaudeCookieHeader(from: cookies) {
                    return .success(cookies: cookies, cookieHeader: header, browserName: "Safari")
                }
            } catch let error as NSError {
                if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
                    sawPermissionDenied = true
                } else if error.domain == NSPOSIXErrorDomain && (error.code == Int(EPERM) || error.code == Int(EACCES)) {
                    sawPermissionDenied = true
                }
            }
        }

        if sawPermissionDenied {
            return .needsFullDiskAccess(browserName: "Safari")
        }
        return .notFound(message: "Сессия claude.ai не найдена в Safari.")
    }

    private static func importMozillaClaudeCookies(folderName: String, browserName: String) -> BrowserCookieImportResult {
        let profilesDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(folderName)/Profiles")
        guard let entries = try? FileManager.default.contentsOfDirectory(at: profilesDir, includingPropertiesForKeys: nil) else {
            return .notFound(message: "Профиль \(browserName) не найден.")
        }

        for profileURL in entries {
            let dbURL = profileURL.appendingPathComponent("cookies.sqlite")
            guard FileManager.default.fileExists(atPath: dbURL.path) else { continue }
            if let cookies = readMozillaDB(at: dbURL, whereClause: "host LIKE '%claude.ai%'"),
               let header = buildClaudeCookieHeader(from: cookies) {
                return .success(cookies: cookies, cookieHeader: header, browserName: browserName)
            }
        }

        return .notFound(message: "Сессия claude.ai не найдена в \(browserName).")
    }

    private static func buildClaudeCookieHeader(from cookies: [HTTPCookie]) -> String? {
        guard cookies.contains(where: { $0.name == "sessionKey" && !$0.value.isEmpty }) else {
            return nil
        }
        var dedup: [String: String] = [:]
        for c in cookies where !c.name.isEmpty && !c.value.isEmpty {
            dedup[c.name] = c.value
        }
        let header = dedup.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        return header.isEmpty ? nil : header
    }

    private static func importFromSingleBrowser(_ browser: BrowserKind) -> BrowserCookieImportResult {
        switch browser {
        case .auto:
            return importGrokCookies(preferred: .auto)
        case .safari:
            return importSafariCookies()
        case .firefox:
            return importMozillaCookies(folderName: "Firefox", browserName: "Firefox")
        case .zen:
            return importMozillaCookies(folderName: "zen", browserName: "Zen")
        default:
            return importChromiumCookies(browser: browser)
        }
    }

    // MARK: - Safari

    private static func importSafariCookies() -> BrowserCookieImportResult {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = [
            home.appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies"),
            home.appendingPathComponent("Library/Cookies/Cookies.binarycookies")
        ]

        var sawPermissionDenied = false
        for url in paths {
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                let data = try Data(contentsOf: url)
                let cookies = parseBinaryCookiesData(data, domainFilter: "grok.com")
                if let header = buildFilteredCookieHeader(from: cookies) {
                    return .success(cookies: cookies, cookieHeader: header, browserName: "Safari")
                }
            } catch let error as NSError {
                if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
                    sawPermissionDenied = true
                } else if error.domain == NSPOSIXErrorDomain && (error.code == Int(EPERM) || error.code == Int(EACCES)) {
                    sawPermissionDenied = true
                }
            }
        }

        if sawPermissionDenied {
            return .needsFullDiskAccess(browserName: "Safari")
        }
        return .notFound(message: "Сессия grok.com не найдена в Safari.")
    }

    public static func parseBinaryCookiesData(_ data: Data, domainFilter: String) -> [HTTPCookie] {
        guard data.count >= 8 else { return [] }
        guard String(data: data.subdata(in: 0..<4), encoding: .ascii) == "cook" else { return [] }

        let numPages = Int(readUInt32BE(data, offset: 4))
        guard numPages > 0, data.count >= 8 + numPages * 4 else { return [] }

        var pageSizes: [Int] = []
        for i in 0..<numPages {
            pageSizes.append(Int(readUInt32BE(data, offset: 8 + i * 4)))
        }

        var cursor = 8 + numPages * 4
        var result: [HTTPCookie] = []
        let filterLower = domainFilter.lowercased()

        for pageSize in pageSizes {
            guard pageSize > 8, cursor + pageSize <= data.count else { break }
            let pageStart = cursor
            cursor += pageSize

            let numCookies = Int(readUInt32LE(data, offset: pageStart + 4))
            guard numCookies > 0, pageStart + 8 + numCookies * 4 <= data.count else { continue }

            for idx in 0..<numCookies {
                let relOffset = Int(readUInt32LE(data, offset: pageStart + 8 + idx * 4))
                let cookieStart = pageStart + relOffset
                guard cookieStart + 56 <= pageStart + pageSize else { continue }

                let flags = readUInt32LE(data, offset: cookieStart + 8)
                let urlOffset = Int(readUInt32LE(data, offset: cookieStart + 16))
                let nameOffset = Int(readUInt32LE(data, offset: cookieStart + 20))
                let pathOffset = Int(readUInt32LE(data, offset: cookieStart + 24))
                let valueOffset = Int(readUInt32LE(data, offset: cookieStart + 28))
                let expirationMac = readDoubleLE(data, offset: cookieStart + 40)

                guard let domain = readCString(data, start: cookieStart + urlOffset, limit: pageStart + pageSize),
                      let name = readCString(data, start: cookieStart + nameOffset, limit: pageStart + pageSize),
                      let path = readCString(data, start: cookieStart + pathOffset, limit: pageStart + pageSize),
                      let value = readCString(data, start: cookieStart + valueOffset, limit: pageStart + pageSize) else {
                    continue
                }

                let lowerDomain = domain.lowercased()
                guard lowerDomain.contains(filterLower) || lowerDomain.contains("x.ai") else { continue }

                var props: [HTTPCookiePropertyKey: Any] = [
                    .domain: domain,
                    .name: name,
                    .value: value,
                    .path: path.isEmpty ? "/" : path
                ]
                if expirationMac > 0 {
                    props[.expires] = Date(timeIntervalSince1970: expirationMac + 978_307_200)
                }
                if (flags & 0x1) != 0 {
                    props[.secure] = "TRUE"
                }
                if (flags & 0x4) != 0 {
                    props[.init("HttpOnly")] = "TRUE"
                }
                if let cookie = HTTPCookie(properties: props) {
                    result.append(cookie)
                }
            }
        }
        return result
    }

    // MARK: - Firefox / Zen

    private static func importMozillaCookies(folderName: String, browserName: String) -> BrowserCookieImportResult {
        let profilesDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(folderName)/Profiles")
        guard let entries = try? FileManager.default.contentsOfDirectory(at: profilesDir, includingPropertiesForKeys: nil) else {
            return .notFound(message: "Профиль \(browserName) не найден.")
        }

        for profileURL in entries {
            let dbURL = profileURL.appendingPathComponent("cookies.sqlite")
            guard FileManager.default.fileExists(atPath: dbURL.path) else { continue }
            if let cookies = readMozillaDB(at: dbURL),
               let header = buildFilteredCookieHeader(from: cookies) {
                return .success(cookies: cookies, cookieHeader: header, browserName: browserName)
            }
        }

        return .notFound(message: "Сессия grok.com не найдена в \(browserName).")
    }

    private static func readMozillaDB(
        at dbURL: URL,
        whereClause: String = "host LIKE '%grok.com%' OR host LIKE '%x.ai%'"
    ) -> [HTTPCookie]? {
        guard let tempDir = copySQLiteToTemp(dbURL: dbURL) else { return nil }
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempDB = tempDir.appendingPathComponent(dbURL.lastPathComponent)
        var db: OpaquePointer?
        guard sqlite3_open_v2(tempDB.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            return nil
        }
        defer { sqlite3_close(db) }

        let sql = "SELECT host, name, value, path, expiry, isSecure, isHttpOnly FROM moz_cookies WHERE \(whereClause)"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }

        var cookies: [HTTPCookie] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let host = columnString(stmt, 0) ?? ""
            let name = columnString(stmt, 1) ?? ""
            let value = columnString(stmt, 2) ?? ""
            let path = columnString(stmt, 3) ?? "/"
            let expiry = sqlite3_column_int64(stmt, 4)
            let isSecure = sqlite3_column_int(stmt, 5) != 0
            let isHttpOnly = sqlite3_column_int(stmt, 6) != 0

            guard !name.isEmpty, !value.isEmpty else { continue }
            var props: [HTTPCookiePropertyKey: Any] = [
                .domain: host,
                .name: name,
                .value: value,
                .path: path
            ]
            if expiry > 0 {
                props[.expires] = Date(timeIntervalSince1970: TimeInterval(expiry))
            }
            if isSecure { props[.secure] = "TRUE" }
            if isHttpOnly { props[.init("HttpOnly")] = "TRUE" }
            if let cookie = HTTPCookie(properties: props) {
                cookies.append(cookie)
            }
        }
        return cookies
    }

    // MARK: - Chromium Family

    private static func importChromiumCookies(browser: BrowserKind) -> BrowserCookieImportResult {
        guard let rel = browser.chromiumAppSupportRelativePath else {
            return .notFound(message: "Неизвестный браузер")
        }
        let baseDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(rel)")
        guard FileManager.default.fileExists(atPath: baseDir.path) else {
            return .notFound(message: "\(browser.displayName) не установлен.")
        }

        let profileNames = ["Default"] + (1...10).map { "Profile \($0)" }
        var dbURLs: [URL] = []
        for profile in profileNames {
            let profDir = baseDir.appendingPathComponent(profile)
            let networkCookies = profDir.appendingPathComponent("Network/Cookies")
            let legacyCookies = profDir.appendingPathComponent("Cookies")
            if FileManager.default.fileExists(atPath: networkCookies.path) {
                dbURLs.append(networkCookies)
            } else if FileManager.default.fileExists(atPath: legacyCookies.path) {
                dbURLs.append(legacyCookies)
            }
        }

        guard !dbURLs.isEmpty else {
            return .notFound(message: "База cookies \(browser.displayName) не найдена.")
        }

        var aesKey: Data?
        var keychainDenied = false

        for dbURL in dbURLs {
            guard let tempDir = copySQLiteToTemp(dbURL: dbURL) else { continue }
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let tempDB = tempDir.appendingPathComponent(dbURL.lastPathComponent)
            var db: OpaquePointer?
            guard sqlite3_open_v2(tempDB.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
                continue
            }
            defer { sqlite3_close(db) }

            let metaVersion = readChromiumMetaVersion(db: db)

            let sql = "SELECT host_key, name, value, encrypted_value, path, expires_utc, is_secure, is_httponly FROM cookies WHERE host_key LIKE '%grok.com%' OR host_key LIKE '%x.ai%'"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                continue
            }
            defer { sqlite3_finalize(stmt) }

            var cookies: [HTTPCookie] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let hostKey = columnString(stmt, 0) ?? ""
                let name = columnString(stmt, 1) ?? ""
                let plainValue = columnString(stmt, 2) ?? ""
                let encData = columnBlob(stmt, 3)
                let path = columnString(stmt, 4) ?? "/"
                let expiresUTC = sqlite3_column_int64(stmt, 5)
                let isSecure = sqlite3_column_int(stmt, 6) != 0
                let isHttpOnly = sqlite3_column_int(stmt, 7) != 0

                var finalValue = plainValue
                if finalValue.isEmpty, let encData, !encData.isEmpty {
                    if aesKey == nil && !keychainDenied {
                        switch fetchChromiumKey(for: browser) {
                        case .key(let k):
                            aesKey = k
                        case .denied:
                            keychainDenied = true
                        case .notFound:
                            break
                        }
                    }
                    if let aesKey,
                       let decrypted = decryptChromiumCookieValue(
                        encrypted: encData,
                        key: aesKey,
                        hostKey: hostKey,
                        metaVersion: metaVersion
                       ) {
                        finalValue = decrypted
                    }
                }

                guard !name.isEmpty, !finalValue.isEmpty else { continue }
                var props: [HTTPCookiePropertyKey: Any] = [
                    .domain: hostKey,
                    .name: name,
                    .value: finalValue,
                    .path: path
                ]
                if expiresUTC > 0 {
                    // Chromium WebKit epoch starts 1601-01-01; offset to Unix epoch is 11644473600 seconds
                    let unixSeconds = (Double(expiresUTC) / 1_000_000.0) - 11_644_473_600.0
                    if unixSeconds > 0 {
                        props[.expires] = Date(timeIntervalSince1970: unixSeconds)
                    }
                }
                if isSecure { props[.secure] = "TRUE" }
                if isHttpOnly { props[.init("HttpOnly")] = "TRUE" }
                if let cookie = HTTPCookie(properties: props) {
                    cookies.append(cookie)
                }
            }

            if let header = buildFilteredCookieHeader(from: cookies) {
                return .success(cookies: cookies, cookieHeader: header, browserName: browser.displayName)
            }
        }

        if keychainDenied {
            return .keychainDenied(browserName: browser.displayName)
        }
        return .notFound(message: "Сессия grok.com не найдена в \(browser.displayName).")
    }

    private enum KeychainFetchResult {
        case key(Data)
        case denied
        case notFound
    }

    private static func fetchChromiumKey(for browser: BrowserKind) -> KeychainFetchResult {
        for service in browser.keychainServiceNames {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            if status == errSecSuccess,
               let data = item as? Data,
               let password = String(data: data, encoding: .utf8),
               let derived = deriveChromiumKey(password: password) {
                return .key(derived)
            } else if status == errSecAuthFailed || status == errSecUserCanceled {
                return .denied
            }
        }
        return .notFound
    }

    public static func deriveChromiumKey(password: String) -> Data? {
        guard let passData = password.data(using: .utf8),
              let saltData = "saltysalt".data(using: .utf8) else {
            return nil
        }
        var derived = Data(count: 16)
        let status = derived.withUnsafeMutableBytes { derivedBytes in
            passData.withUnsafeBytes { passBytes in
                saltData.withUnsafeBytes { saltBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passBytes.bindMemory(to: Int8.self).baseAddress,
                        passData.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        saltData.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
                        1003,
                        derivedBytes.bindMemory(to: UInt8.self).baseAddress,
                        16
                    )
                }
            }
        }
        return status == kCCSuccess ? derived : nil
    }

    public static func decryptChromiumCookieValue(
        encrypted: Data,
        key: Data,
        hostKey: String,
        metaVersion: Int
    ) -> String? {
        guard encrypted.count > 3 else { return nil }
        let prefix = String(data: encrypted.prefix(3), encoding: .ascii)
        guard prefix == "v10" || prefix == "v11" else { return nil }

        let ciphertext = encrypted.dropFirst(3)
        let iv = Data(repeating: 0x20, count: kCCBlockSizeAES128) // 16 ASCII spaces
        var outBuffer = Data(count: ciphertext.count + kCCBlockSizeAES128)
        var outLength: size_t = 0

        let status = outBuffer.withUnsafeMutableBytes { outBytes in
            ciphertext.withUnsafeBytes { cipherBytes in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBytes.baseAddress,
                            key.count,
                            ivBytes.baseAddress,
                            cipherBytes.baseAddress,
                            ciphertext.count,
                            outBytes.baseAddress,
                            outBytes.count,
                            &outLength
                        )
                    }
                }
            }
        }

        guard status == kCCSuccess else { return nil }
        var plaintext = outBuffer.prefix(outLength)

        if metaVersion >= 24 && plaintext.count >= 32 {
            // Strip 32-byte host SHA-256 hash prefix (Chromium DB meta version >= 24)
            let expectedHash = Data(SHA256.hash(data: Data(hostKey.utf8)))
            if plaintext.prefix(32) == expectedHash || plaintext.count >= 32 {
                plaintext = plaintext.dropFirst(32)
            }
        }

        return String(data: plaintext, encoding: .utf8)
    }

    // MARK: - Helpers

    private static func buildFilteredCookieHeader(from cookies: [HTTPCookie]) -> String? {
        guard !cookies.isEmpty else { return nil }
        let grokCookies = cookies.filter { $0.domain.lowercased().contains("grok.com") }
        let hasAuth = cookies.contains { relevantAuthCookieNames.contains($0.name.lowercased()) }
        guard hasAuth || grokCookies.count >= 2 else {
            return nil
        }

        // Deduplicate by name, preferring grok.com cookies
        var byName: [String: HTTPCookie] = [:]
        for cookie in cookies {
            if let existing = byName[cookie.name] {
                if !existing.domain.lowercased().contains("grok.com") && cookie.domain.lowercased().contains("grok.com") {
                    byName[cookie.name] = cookie
                }
            } else {
                byName[cookie.name] = cookie
            }
        }

        let pairs = byName.values
            .sorted { $0.name < $1.name }
            .map { "\($0.name)=\($0.value)" }
        return pairs.isEmpty ? nil : pairs.joined(separator: "; ")
    }

    private static func readChromiumMetaVersion(db: OpaquePointer) -> Int {
        let sql = "SELECT value FROM meta WHERE key = 'version'"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        if sqlite3_step(stmt) == SQLITE_ROW, let str = columnString(stmt, 0), let v = Int(str) {
            return v
        }
        return 0
    }

    private static func copySQLiteToTemp(dbURL: URL) -> URL? {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ai-limits-cookies-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let destDB = tempDir.appendingPathComponent(dbURL.lastPathComponent)
            try FileManager.default.copyItem(at: dbURL, to: destDB)
            for suffix in ["-wal", "-shm"] {
                let sidecar = URL(fileURLWithPath: dbURL.path + suffix)
                if FileManager.default.fileExists(atPath: sidecar.path) {
                    try? FileManager.default.copyItem(at: sidecar, to: URL(fileURLWithPath: destDB.path + suffix))
                }
            }
            return tempDir
        } catch {
            try? FileManager.default.removeItem(at: tempDir)
            return nil
        }
    }

    private static func columnString(_ stmt: OpaquePointer, _ idx: Int32) -> String? {
        guard let cStr = sqlite3_column_text(stmt, idx) else { return nil }
        return String(cString: cStr)
    }

    private static func columnBlob(_ stmt: OpaquePointer, _ idx: Int32) -> Data? {
        let count = Int(sqlite3_column_bytes(stmt, idx))
        guard count > 0, let ptr = sqlite3_column_blob(stmt, idx) else { return nil }
        return Data(bytes: ptr, count: count)
    }

    private static func readUInt32BE(_ data: Data, offset: Int) -> UInt32 {
        var val: UInt32 = 0
        _ = withUnsafeMutableBytes(of: &val) { data.copyBytes(to: $0, from: offset..<(offset + 4)) }
        return UInt32(bigEndian: val)
    }

    private static func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        var val: UInt32 = 0
        _ = withUnsafeMutableBytes(of: &val) { data.copyBytes(to: $0, from: offset..<(offset + 4)) }
        return UInt32(littleEndian: val)
    }

    private static func readDoubleLE(_ data: Data, offset: Int) -> Double {
        var raw: UInt64 = 0
        _ = withUnsafeMutableBytes(of: &raw) { data.copyBytes(to: $0, from: offset..<(offset + 8)) }
        return Double(bitPattern: UInt64(littleEndian: raw))
    }

    private static func readCString(_ data: Data, start: Int, limit: Int) -> String? {
        guard start >= 0, start < limit, limit <= data.count else { return nil }
        var end = start
        while end < limit && data[end] != 0 {
            end += 1
        }
        return String(data: data.subdata(in: start..<end), encoding: .utf8)
    }
}
