import Foundation
import CommonCrypto
import CryptoKit
import Testing
@testable import AILimitsCore

@Suite("AI Limits Core Tests")
struct AILimitsTests {
    @Test("Parse ACP billing unified payload with 5h, weekly, and prepaid balance")
    func testACPBillingUnifiedPayload() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let json: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 2,
            "result": [
                "subscription_tier": "supergrok",
                "periods": [
                    [
                        "period_type": "five_hour",
                        "window_seconds": 18000,
                        "used": 25,
                        "limit": 100,
                        "unit": "credits",
                        "resets_at": "2023-11-14T23:13:20Z"
                    ],
                    [
                        "period_type": "weekly",
                        "window_seconds": 604800,
                        "used_percent": 40.0,
                        "resets_at": "2023-11-20T00:00:00Z"
                    ]
                ],
                "prepaid_balance": [
                    "remaining": 12.5,
                    "total": 20.0,
                    "currency": "$"
                ]
            ]
        ]
        let identity = GrokCLIIdentity(email: "user@example.com", teamId: "team-1", authMode: "oauth")
        let snapshot = try #require(
            GrokParsers.parseACPBillingPayload(
                jsonObject: json,
                identity: identity,
                rawJSON: "{}",
                now: now
            )
        )

        #expect(snapshot.planName == "SuperGrok")
        #expect(snapshot.accountLabel == "user@example.com")
        #expect(abs((snapshot.fiveHour?.usedPercent ?? -1) - 25.0) < 0.01)
        #expect(abs((snapshot.fiveHour?.remainingPercent ?? -1) - 75.0) < 0.01)
        #expect(abs((snapshot.weekly?.usedPercent ?? -1) - 40.0) < 0.01)
        #expect(abs((snapshot.weekly?.remainingPercent ?? -1) - 60.0) < 0.01)
        #expect(snapshot.extraWindows.first?.title == "Баланс")
    }

    @Test("Parse OAuth billing config.creditUsagePercent + productUsage")
    func testOAuthBillingConfigCreditUsage() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let json: [String: Any] = [
            "config": [
                "currentPeriod": [
                    "type": "USAGE_PERIOD_TYPE_WEEKLY",
                    "start": "2026-11-24T07:49:12.926+00:00",
                    "end": "2026-12-01T07:49:12.926+00:00"
                ],
                "creditUsagePercent": 71.0,
                "productUsage": [
                    ["product": "GrokBot", "usagePercent": 59.0],
                    ["product": "Cursor", "usagePercent": 11.0]
                ],
                "isUnifiedBillingUser": true,
                "prepaidBalance": ["val": 0],
                "billingPeriodEnd": "2026-12-01T07:49:12.926+00:00"
            ]
        ]
        let snapshot = try #require(
            GrokParsers.parseACPBillingPayload(
                jsonObject: json,
                identity: GrokCLIIdentity(email: "user@x.ai", authMode: "oauth"),
                rawJSON: "{}",
                sourceLabel: "Grok OAuth",
                now: now
            )
        )
        #expect(snapshot.accountLabel == "user@x.ai")
        #expect(abs((snapshot.weekly?.usedPercent ?? -1) - 71.0) < 0.01)
        #expect(snapshot.weekly?.resetsAt != nil)
        // Product shares are not separate limit rows.
        #expect(!snapshot.extraWindows.contains(where: { $0.title.contains("GrokBot") || $0.id.contains("grokbot") }))
    }

    @Test("Parse ACP billing legacy monthlyLimit and empty payload")
    func testACPBillingLegacyMonthlyAndEmpty() throws {
        let legacy: [String: Any] = [
            "monthlyLimit": 500,
            "usage": ["totalUsed": 125]
        ]
        let snapshot = try #require(
            GrokParsers.parseACPBillingPayload(jsonObject: legacy, identity: nil, rawJSON: "{}")
        )
        #expect(abs((snapshot.extraWindows.first?.usedPercent ?? -1) - 25.0) < 0.01)

        let empty: [String: Any] = ["subscription_tier": "free"]
        #expect(GrokParsers.parseACPBillingPayload(jsonObject: empty, identity: nil, rawJSON: "{}") == nil)
    }

    @Test("Parse grok.com web rate-limits queries, tokens, and weekly subscription")
    func testGrokWebResponsesQueriesAndTokens() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let rateQueries: [String: Any] = [
            "remainingQueries": 80,
            "totalQueries": 100,
            "windowSizeSeconds": 18000,
            "waitTimeSeconds": 3600
        ]
        let rateTokens: [String: Any] = [
            "remainingTokens": 2500,
            "totalTokens": 10000,
            "windowSizeSeconds": 7200
        ]
        let subPayload: [String: Any] = [
            "subscription_tier": "supergrok_heavy",
            "periods": [
                [
                    "period_type": "weekly",
                    "window_seconds": 604800,
                    "used_percent": 32.5,
                    "resets_at": "2023-11-21T00:00:00Z"
                ]
            ]
        ]

        let snapshot = try #require(
            GrokParsers.parseGrokWebResponses(
                rateLimitPayloads: [
                    ("DEFAULT grok-3", rateQueries),
                    ("REASONING grok-3", rateTokens)
                ],
                billingJSON: nil,
                subscriptionJSON: subPayload,
                rawCombinedJSON: "{}",
                now: now
            )
        )

        #expect(snapshot.planName == "SuperGrok Heavy")
        // Rate-limit windows are extras with duration labels — not a fake consumer "5ч" slot.
        #expect(snapshot.fiveHour == nil)
        #expect(abs((snapshot.weekly?.usedPercent ?? -1) - 32.5) < 0.01)
        #expect(snapshot.extraWindows.count == 2)
        #expect(snapshot.extraWindows.contains(where: { abs($0.usedPercent - 20.0) < 0.01 }))
        #expect(snapshot.extraWindows.contains(where: { abs($0.usedPercent - 75.0) < 0.01 }))
    }

    @Test("OAuth Unified billing never invents a 5h window from productUsage")
    func testOAuthBillingNoFakeFiveHour() throws {
        let json: [String: Any] = [
            "config": [
                "currentPeriod": ["type": "USAGE_PERIOD_TYPE_WEEKLY"],
                "creditUsagePercent": 28.0,
                "productUsage": [
                    ["product": "GrokBot", "usagePercent": 41.0],
                    ["product": "Cursor", "usagePercent": 8.0],
                ],
                "isUnifiedBillingUser": true,
            ]
        ]
        let snapshot = try #require(
            GrokParsers.parseACPBillingPayload(jsonObject: json, identity: nil, rawJSON: "{}")
        )
        #expect(snapshot.fiveHour == nil)
        #expect(abs((snapshot.weekly?.usedPercent ?? -1) - 28.0) < 0.01)
        #expect(snapshot.extraWindows.isEmpty)
    }

    @Test("JSONPathExtractor reads nested dicts and array indices")
    func testJSONPathExtractor() throws {
        let payload: [String: Any] = [
            "data": [
                "windows": [
                    ["usedPercent": "42.5", "label": "5h"],
                    ["usedPercent": 15, "label": "weekly"]
                ],
                "plan": "Pro"
            ]
        ]

        #expect(abs((JSONPathExtractor.extractDouble(from: payload, path: "data.windows.0.usedPercent") ?? -1) - 42.5) < 0.001)
        #expect(abs((JSONPathExtractor.extractDouble(from: payload, path: "data.windows[1].usedPercent") ?? -1) - 15.0) < 0.001)
        #expect(JSONPathExtractor.extractString(from: payload, path: "data.plan") == "Pro")
        #expect(JSONPathExtractor.extractString(from: payload, path: "data.missing.key") == nil)
    }

    @Test("CustomScriptProvider executes command and parses JSON output")
    func testCustomScriptProvider() async throws {
        let cmd = #"echo '{"plan":"Max","account":"me@test.io","fiveHour":{"usedPercent":30,"used":15,"limit":50,"unit":"req"},"weekly":{"remainingPercent":85}}'"#
        let config = ProviderConfig(
            id: "test-script",
            name: "Script",
            kind: .customScript,
            isEnabled: true,
            accentHex: "#10B981",
            symbolName: "terminal",
            customScript: CustomScriptConfig(command: cmd, timeoutSeconds: 5)
        )
        let provider = CustomScriptProvider(config: config)
        let result = await provider.fetchUsage()

        guard case .success(let snapshot) = result else {
            Issue.record("Expected success from CustomScriptProvider, got \(result)")
            return
        }
        #expect(snapshot.planName == "Max")
        #expect(snapshot.accountLabel == "me@test.io")
        #expect(abs((snapshot.fiveHour?.usedPercent ?? -1) - 30.0) < 0.01)
        #expect(abs((snapshot.weekly?.usedPercent ?? -1) - 15.0) < 0.01)
        #expect(abs((snapshot.weekly?.remainingPercent ?? -1) - 85.0) < 0.01)
    }

    @Test("ConfigStore saves settings and enforces 0600 permissions on secrets.json")
    func testConfigStoreRoundTripAndSecretPermissions() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AILimitsTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ConfigStore(directoryURL: tempDir)
        var settings = AppSettings()
        settings.refreshIntervalSeconds = 120
        settings.widgetLevel = .floatingAboveWindows
        settings.compactWidget = true
        store.saveSettings(settings)

        let loaded = store.loadSettings()
        #expect(loaded.refreshIntervalSeconds == 120)
        #expect(loaded.widgetLevel == .floatingAboveWindows)
        #expect(loaded.compactWidget == true)

        store.setSecret("sso=secret123", for: "grok")
        #expect(store.secret(for: "grok") == "sso=secret123")

        let secretsPath = tempDir.appendingPathComponent("secrets.json").path
        let attrs = try FileManager.default.attributesOfItem(atPath: secretsPath)
        let posix = (attrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(posix == 0o600)
    }

    @Test("Formatting produces Russian countdown strings")
    func testFormattingCountdowns() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(Formatting.countdownString(to: now.addingTimeInterval(2 * 3600 + 14 * 60), now: now) == "2ч 14м")
        #expect(Formatting.countdownString(to: now.addingTimeInterval(4 * 86_400 + 6 * 3600), now: now) == "4д 6ч")
        #expect(Formatting.countdownString(to: now.addingTimeInterval(35), now: now) == "< 1м")
        #expect(Formatting.countdownString(to: now.addingTimeInterval(-10), now: now) == "обновляется")
    }

    @Test("CookieHeaderParser extracts cookies from raw header and Copy as cURL")
    func testCookieHeaderParser() throws {
        #expect(CookieHeaderParser.extractCookieHeader(from: "sso=abc123; sso-rw=xyz") == "sso=abc123; sso-rw=xyz")
        #expect(CookieHeaderParser.extractCookieHeader(from: "Cookie: sso=abc; x-userid=42") == "sso=abc; x-userid=42")

        let curlH = """
        curl 'https://grok.com/rest/rate-limits' \
          -H 'accept: application/json' \
          -H 'cookie: sso=tok1; sso-rw=tok2'
        """
        #expect(CookieHeaderParser.extractCookieHeader(from: curlH) == "sso=tok1; sso-rw=tok2")

        let curlB = #"curl "https://grok.com/rest/rate-limits" -b 'sso=b_tok; ct0=999'"#
        #expect(CookieHeaderParser.extractCookieHeader(from: curlB) == "sso=b_tok; ct0=999")
    }

    @Test("BrowserCookieReader decrypts Chromium v10 cookies for metaVersion 20 and 24")
    func testChromiumCookieDecryption() throws {
        let key = try #require(BrowserCookieReader.deriveChromiumKey(password: "test-safe-storage-pass"))
        let host = ".grok.com"
        let cookieValue = "sso-secret-value-123"
        let iv = Data(repeating: 0x20, count: kCCBlockSizeAES128)

        func encryptAES(_ plaintext: Data) throws -> Data {
            var out = Data(count: plaintext.count + kCCBlockSizeAES128)
            var outLen: size_t = 0
            let status = out.withUnsafeMutableBytes { outBytes in
                plaintext.withUnsafeBytes { inBytes in
                    key.withUnsafeBytes { keyBytes in
                        iv.withUnsafeBytes { ivBytes in
                            CCCrypt(
                                CCOperation(kCCEncrypt),
                                CCAlgorithm(kCCAlgorithmAES),
                                CCOptions(kCCOptionPKCS7Padding),
                                keyBytes.baseAddress,
                                key.count,
                                ivBytes.baseAddress,
                                inBytes.baseAddress,
                                plaintext.count,
                                outBytes.baseAddress,
                                outBytes.count,
                                &outLen
                            )
                        }
                    }
                }
            }
            #expect(status == kCCSuccess)
            return Data("v10".utf8) + out.prefix(outLen)
        }

        // metaVersion = 20 (no 32-byte host prefix)
        let enc20 = try encryptAES(Data(cookieValue.utf8))
        let dec20 = BrowserCookieReader.decryptChromiumCookieValue(
            encrypted: enc20,
            key: key,
            hostKey: host,
            metaVersion: 20
        )
        #expect(dec20 == cookieValue)

        // metaVersion = 24 (32-byte SHA-256 host hash prefix)
        let hostHash = Data(SHA256.hash(data: Data(host.utf8)))
        let enc24 = try encryptAES(hostHash + Data(cookieValue.utf8))
        let dec24 = BrowserCookieReader.decryptChromiumCookieValue(
            encrypted: enc24,
            key: key,
            hostKey: host,
            metaVersion: 24
        )
        #expect(dec24 == cookieValue)
    }

    @Test("BrowserCookieReader parses Safari binarycookies payload")
    func testParseBinaryCookiesData() throws {
        func appendU32BE(_ d: inout Data, _ v: UInt32) {
            var be = v.bigEndian
            withUnsafeBytes(of: &be) { d.append(contentsOf: $0) }
        }
        func appendU32LE(_ d: inout Data, _ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
        }
        func appendDoubleLE(_ d: inout Data, _ v: Double) {
            var le = v.bitPattern.littleEndian
            withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
        }

        // Build 1 cookie record
        let domainBytes = Data(".grok.com\0".utf8)
        let nameBytes = Data("sso\0".utf8)
        let pathBytes = Data("/\0".utf8)
        let valueBytes = Data("safari_token_xyz\0".utf8)

        let urlOffset: UInt32 = 56
        let nameOffset = urlOffset + UInt32(domainBytes.count)
        let pathOffset = nameOffset + UInt32(nameBytes.count)
        let valueOffset = pathOffset + UInt32(pathBytes.count)
        let recordSize = valueOffset + UInt32(valueBytes.count)

        var record = Data()
        appendU32LE(&record, recordSize)
        appendU32LE(&record, 0)
        appendU32LE(&record, 0x5) // secure + httponly
        appendU32LE(&record, 0)
        appendU32LE(&record, urlOffset)
        appendU32LE(&record, nameOffset)
        appendU32LE(&record, pathOffset)
        appendU32LE(&record, valueOffset)
        appendDoubleLE(&record, 0) // 8-byte endHeader
        appendDoubleLE(&record, 800_000_000) // expiration Mac epoch
        appendDoubleLE(&record, 700_000_000) // creation Mac epoch
        record.append(domainBytes)
        record.append(nameBytes)
        record.append(pathBytes)
        record.append(valueBytes)

        // Build 1 page
        var page = Data([0x00, 0x00, 0x01, 0x00])
        appendU32LE(&page, 1) // numCookies
        appendU32LE(&page, 16) // cookieOffset = 4 (hdr) + 4 (count) + 4 (offset) + 4 (pad)
        appendU32LE(&page, 0)
        page.append(record)

        // Build file
        var file = Data("cook".utf8)
        appendU32BE(&file, 1) // numPages
        appendU32BE(&file, UInt32(page.count))
        file.append(page)

        let parsed = BrowserCookieReader.parseBinaryCookiesData(file, domainFilter: "grok.com")
        #expect(parsed.count == 1)
        #expect(parsed.first?.name == "sso")
        #expect(parsed.first?.value == "safari_token_xyz")
        #expect(parsed.first?.domain == ".grok.com")
    }

    @Test("GrokOAuthService builds PKCE challenge and authorization URL")
    func testGrokOAuthPKCEAndURL() throws {
        let pkce = GrokOAuthService.generatePKCE()
        #expect(!pkce.verifier.isEmpty)
        #expect(!pkce.challenge.isEmpty)
        #expect(pkce.verifier != pkce.challenge)
        #expect(!pkce.challenge.contains("="))
        #expect(!pkce.challenge.contains("+"))
        #expect(!pkce.challenge.contains("/"))

        let url = try #require(GrokOAuthService.buildAuthorizationURL(
            state: "state-123",
            codeChallenge: pkce.challenge
        ))
        let comps = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(query["client_id"] == GrokOAuthService.clientId)
        #expect(query["redirect_uri"] == GrokOAuthService.redirectURI)
        #expect(query["code_challenge_method"] == "S256")
        #expect(query["code_challenge"] == pkce.challenge)
        #expect(query["state"] == "state-123")
        #expect(query["scope"] == GrokOAuthService.scope)
    }

    @Test("Loopback callback parser accepts custom path prefix")
    func testLoopbackCallbackPathPrefix() {
        let raw = "GET /auth/callback?code=abc&state=xyz HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        let parsed = LoopbackOAuthServer.parseCallbackRequestTarget(raw, pathPrefix: "/auth/callback")
        #expect(parsed?.code == "abc")
        #expect(parsed?.state == "xyz")
    }

    @Test("GrokOAuthService parses loopback HTTP callback and ignores favicon")
    func testParseOAuthCallbackRequest() throws {
        let validReq = "GET /callback?code=auth_code_99&state=st_abc HTTP/1.1\r\nHost: 127.0.0.1:56121\r\n\r\n"
        let parsed = try #require(GrokOAuthService.parseCallbackRequestTarget(validReq))
        #expect(parsed.code == "auth_code_99")
        #expect(parsed.state == "st_abc")
        #expect(parsed.error == nil)

        let errReq = "GET /callback?error=access_denied&state=st_abc HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        let errParsed = try #require(GrokOAuthService.parseCallbackRequestTarget(errReq))
        #expect(errParsed.error == "access_denied")

        let faviconReq = "GET /favicon.ico HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        #expect(GrokOAuthService.parseCallbackRequestTarget(faviconReq) == nil)
    }

    @Test("GrokOAuthService decodes email from JWT id_token")
    func testDecodeEmailFromJWT() throws {
        let payloadJSON = #"{"sub":"123","email":"user@grok.test"}"#
        let payloadB64 = GrokOAuthService.base64URLEncode(Data(payloadJSON.utf8))
        let fakeJWT = "eyJhbGciOiJSUzI1NiJ9.\(payloadB64).sig"
        #expect(GrokOAuthService.decodeEmailFromJWT(fakeJWT) == "user@grok.test")
        #expect(GrokOAuthService.decodeEmailFromJWT("invalid") == nil)
    }

    @Test("Antigravity quota summary maps Gemini group to 5h and weekly")
    func testAntigravityGeminiGroupParsing() throws {
        let json: [String: Any] = [
            "response": [
                "groups": [
                    [
                        "displayName": "Gemini Models",
                        "buckets": [
                            [
                                "bucketId": "gemini-5h",
                                "displayName": "Five Hour Limit",
                                "window": "5h",
                                "remainingFraction": 0.22,
                                "resetTime": "2026-12-01T12:00:00Z",
                            ],
                            [
                                "bucketId": "gemini-weekly",
                                "displayName": "Weekly Limit",
                                "window": "weekly",
                                "remainingFraction": 0.61,
                                "resetTime": "2026-12-07T00:00:00Z",
                            ],
                        ],
                    ],
                ],
            ],
        ]
        let snap = try #require(
            AntigravityQuotaParser.parse(json: json, rawJSON: "{}", email: "u@g.com")
        )
        #expect(snap.providerId == "gemini-antigravity")
        #expect(abs((snap.fiveHour?.remainingPercent ?? -1) - 22) < 0.1 || abs((snap.fiveHour?.usedPercent ?? -1) - 78) < 0.1)
        #expect(abs((snap.weekly?.remainingPercent ?? -1) - 61) < 0.1)
    }

    @Test("Antigravity parser skips Claude / Anthropic groups")
    func testAntigravitySkipsClaudeGroups() throws {
        let json: [String: Any] = [
            "response": [
                "groups": [
                    [
                        "displayName": "Claude Models",
                        "buckets": [
                            [
                                "bucketId": "claude-5h",
                                "displayName": "Claude 5h",
                                "window": "5h",
                                "remainingFraction": 0.5,
                            ],
                        ],
                    ],
                    [
                        "displayName": "Gemini Models",
                        "buckets": [
                            [
                                "bucketId": "gemini-5h",
                                "displayName": "Five Hour Limit",
                                "window": "5h",
                                "remainingFraction": 0.8,
                            ],
                        ],
                    ],
                ],
            ],
        ]
        let snap = try #require(
            AntigravityQuotaParser.parse(json: json, rawJSON: "{}", email: "u@g.com")
        )
        #expect(snap.extraWindows.isEmpty)
        #expect(abs((snap.fiveHour?.remainingPercent ?? -1) - 80) < 0.1)
        #expect(!(snap.fiveHour?.title.lowercased().contains("claude") ?? false))
    }

    @Test("ChatGPT wham/usage maps windows by limit_window_seconds")
    func testChatGPTWhamWindowClassification() throws {
        let json: [String: Any] = [
            "plan_type": "plus",
            "email": "a@b.c",
            "rate_limit": [
                "primary_window": [
                    "used_percent": 10,
                    "limit_window_seconds": 604800,
                    "reset_at": 1_800_000_000
                ],
                "secondary_window": [
                    "used_percent": 40,
                    "limit_window_seconds": 18000,
                    "reset_at": 1_700_100_000
                ]
            ]
        ]
        let snap = try #require(ChatGPTUsageParser.parseWhamUsage(json: json, rawJSON: "{}", accountFallback: nil))
        #expect(snap.fiveHour?.usedPercent == 40)
        #expect(snap.weekly?.usedPercent == 10)
        #expect(snap.planName == "Plus")
    }

    @Test("Claude oauth/usage maps five_hour and seven_day utilization on 0-100 scale")
    func testClaudeOAuthUsageParser() throws {
        let json: [String: Any] = [
            "five_hour": [
                "utilization": 0.5,
                "resets_at": "2026-03-10T04:59:59.000000+00:00"
            ],
            "seven_day": [
                "utilization": 61,
                "resets_at": "2026-12-07T08:00:00Z"
            ],
            "seven_day_sonnet": [
                "utilization": 1.0,
                "resets_at": "2026-12-07T08:00:00Z"
            ],
            "extra_usage": [
                "is_enabled": false,
                "utilization": 10.0
            ]
        ]
        let snap = try #require(
            ClaudeUsageParser.parseOAuthUsage(
                json: json,
                rawJSON: "{}",
                accountLabel: "u@c.ai",
                planName: "Pro"
            )
        )
        #expect(abs((snap.fiveHour?.usedPercent ?? -1) - 0.5) < 0.01)
        #expect(snap.fiveHour?.resetsAt != nil)
        #expect(abs((snap.weekly?.usedPercent ?? -1) - 61) < 0.01)
        let sonnet = try #require(snap.extraWindows.first(where: { $0.id == "claude-7d-sonnet" }))
        #expect(abs(sonnet.usedPercent - 1.0) < 0.01)
        #expect(!snap.extraWindows.contains(where: { $0.id == "claude-extra" }))
        #expect(snap.planName == "Pro")
    }

    @Test("Claude pasted authorization code strips #state")
    func testClaudePasteCodeParsing() throws {
        let ok = ClaudeOAuthService.parsePastedAuthorizationPayload(
            "abc123XYZ#expected-state",
            expectedState: "expected-state"
        )
        guard case .success(let payload) = ok else {
            Issue.record("expected success")
            return
        }
        #expect(payload.code == "abc123XYZ")

        let badState = ClaudeOAuthService.parsePastedAuthorizationPayload(
            "abc#other",
            expectedState: "expected-state"
        )
        guard case .failure = badState else {
            Issue.record("expected state mismatch failure")
            return
        }
    }

    @Test("Claude Code credentials JSON import shape")
    func testClaudeCodeCredentialsJSON() throws {
        let json = """
        {"claudeAiOauth":{"accessToken":"sk-ant-oat01-test","refreshToken":"sk-ant-ort01-test","expiresAt":1893456000000,"subscriptionType":"pro"}}
        """.data(using: .utf8)!
        let tokens = try #require(ClaudeOAuthService.parseClaudeCodeCredentialsJSON(json))
        #expect(tokens.accessToken == "sk-ant-oat01-test")
        #expect(tokens.refreshToken == "sk-ant-ort01-test")
        #expect(tokens.subscriptionType == "pro")
        #expect(tokens.expiresAt != nil)
    }

    @Test("Antigravity formURLEncoded escapes reserved RFC 3986 characters")
    func testAntigravityFormURLEncodedEscapesReservedChars() {
        let encoded = AntigravityOAuthService.formURLEncoded([
            ("code", "4/0A+b=c&d"),
            ("grant_type", "authorization_code")
        ])
        #expect(encoded == "code=4%2F0A%2Bb%3Dc%26d&grant_type=authorization_code")
    }

    @Test("CustomScriptProvider drains large stderr (>300 KB) without deadlocking")
    func testCustomScriptLargeStderrDoesNotDeadlock() async {
        let cmd = #"head -c 350000 /dev/zero | tr '\0' 'x' >&2; echo '{"fiveHour":{"usedPercent":42},"weekly":{"usedPercent":12}}'"#
        let config = ProviderConfig(
            id: "test-large-stderr",
            name: "Script",
            kind: .customScript,
            isEnabled: true,
            accentHex: "#10B981",
            symbolName: "terminal",
            customScript: CustomScriptConfig(command: cmd, timeoutSeconds: 3)
        )
        let result = await CustomScriptProvider(config: config).fetchUsage()
        guard case .success(let snapshot) = result else {
            Issue.record("Expected success when draining large stderr, got \(result)")
            return
        }
        #expect(abs((snapshot.fiveHour?.usedPercent ?? -1) - 42.0) < 0.01)
        #expect(abs((snapshot.weekly?.usedPercent ?? -1) - 12.0) < 0.01)
    }

    @Test("CustomScriptProvider enforces timeout on hanging process")
    func testCustomScriptRealTimeout() async {
        let config = ProviderConfig(
            id: "test-timeout",
            name: "Script",
            kind: .customScript,
            isEnabled: true,
            accentHex: "#10B981",
            symbolName: "terminal",
            customScript: CustomScriptConfig(command: "sleep 5", timeoutSeconds: 1)
        )
        let result = await CustomScriptProvider(config: config).fetchUsage()
        guard case .failure(let message, _) = result else {
            Issue.record("Expected failure timeout from CustomScriptProvider, got \(result)")
            return
        }
        #expect(message.contains("Таймаут"))
    }

    @Test("ChatGPT and Claude fetchUsage return needsAuth after clearTokens without silent CLI re-import")
    func testFetchUsageAfterClearDoesNotSilentlyReimport() async {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AILimitsTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ConfigStore(directoryURL: tempDir)
        ChatGPTOAuthService.saveTokens(
            ChatGPTOAuthTokens(accessToken: "tok-gpt", refreshToken: "ref-gpt", accountId: "acc-1"),
            to: store
        )
        ClaudeOAuthService.saveTokens(
            ClaudeOAuthTokens(accessToken: "tok-claude", refreshToken: "ref-claude"),
            to: store
        )

        ChatGPTOAuthService.clearTokens(in: store)
        ClaudeOAuthService.clearTokens(in: store)

        #expect(ChatGPTOAuthService.loadTokens(from: store) == nil)
        #expect(ClaudeOAuthService.loadTokens(from: store) == nil)

        let gptResult = await ChatGPTOAuthService.fetchUsage(configStore: store)
        guard case .needsAuth = gptResult else {
            Issue.record("Expected .needsAuth from ChatGPTOAuthService after clearTokens, got \(gptResult)")
            return
        }
        #expect(ChatGPTOAuthService.loadTokens(from: store) == nil)

        let claudeResult = await ClaudeOAuthService.fetchUsage(configStore: store)
        guard case .needsAuth = claudeResult else {
            Issue.record("Expected .needsAuth from ClaudeOAuthService after clearTokens, got \(claudeResult)")
            return
        }
        #expect(ClaudeOAuthService.loadTokens(from: store) == nil)

        // Calling legacy no-op hook or ChatGPTProvider must also not resurrect tokens.
        ChatGPTOAuthService.importCodexAuthIfNeeded(configStore: store)
        #expect(ChatGPTOAuthService.loadTokens(from: store) == nil)
    }

    @Test("ConfigStore.setSecret returns an error when persistence path is blocked")
    func testConfigStoreSetSecretReturnsErrorOnFailure() throws {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("AILimitsTests-file-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempFile) }
        try Data("not-a-directory".utf8).write(to: tempFile)

        let store = ConfigStore(directoryURL: tempFile)
        let err = store.setSecret("secret-value", for: "grok")
        #expect(err != nil)
    }

    @Test("Default providers include ZCode enabled")
    func testZCodeDefaultProviderPresent() {
        let defaults = ProviderConfig.defaultProviders()
        let zcode = defaults.first { $0.id == "zcode" }
        #expect(zcode != nil)
        #expect(zcode?.kind == .zcode)
        #expect(zcode?.isEnabled == true)
    }

    @Test("ZCode quota parser maps 5h token limit, extra MCP limit, and 401")
    func testZCodeQuotaResponseParsing() throws {
        let json = """
        {
          "code": 200,
          "success": true,
          "data": {
            "level": "pro",
            "limits": [
              {
                "type": "TOKENS_LIMIT",
                "unit": 3,
                "number": 5,
                "usage": 800000000,
                "currentValue": 120000000,
                "remaining": 680000000,
                "percentage": 15,
                "nextResetTime": 1770648402389
              },
              {
                "type": "TIME_LIMIT",
                "unit": 5,
                "number": 1,
                "usage": 4000,
                "currentValue": 1000,
                "remaining": 3000,
                "percentage": 25,
                "nextResetTime": 1770652000000
              }
            ]
          }
        }
        """
        let result = ZCodeProvider.parseQuotaResponse(
            Data(json.utf8),
            providerId: "zcode",
            region: .global
        )
        guard case .success(let snapshot) = result else {
            Issue.record("Expected .success, got \(result)")
            return
        }
        #expect(snapshot.planName == "Pro")
        #expect(snapshot.fiveHour?.usedPercent == 15)
        #expect(snapshot.fiveHour?.resetsAt != nil)
        #expect(snapshot.extraWindows.count == 1)
        #expect(snapshot.extraWindows.first?.usedPercent == 25)

        let creditJSON = """
        {
          "code": 200,
          "success": true,
          "data": {
            "level": "lite",
            "limits": [
              {
                "type": "CREDIT_LIMIT",
                "unit": 3,
                "number": 5,
                "usage": 2000,
                "currentValue": 214,
                "percentage": 10,
                "nextResetTime": 1796135162764
              },
              {
                "type": "CREDIT_LIMIT",
                "unit": 6,
                "number": 1,
                "usage": 10000,
                "currentValue": 3925,
                "percentage": 39,
                "nextResetTime": 1796293746983
              }
            ]
          }
        }
        """
        let creditResult = ZCodeProvider.parseQuotaResponse(
            Data(creditJSON.utf8),
            providerId: "zcode",
            region: .global
        )
        guard case .success(let creditSnap) = creditResult else {
            Issue.record("Expected .success for CREDIT_LIMIT, got \(creditResult)")
            return
        }
        #expect(creditSnap.planName == "Lite")
        #expect(creditSnap.fiveHour?.title == "5ч окно")
        #expect(creditSnap.fiveHour?.usedPercent == 10)
        #expect(creditSnap.fiveHour?.usedValue == nil)
        #expect(creditSnap.weekly?.title == "Неделя")
        #expect(creditSnap.weekly?.usedPercent == 39)
        #expect(creditSnap.weekly?.usedValue == nil)

        let unauthJSON = #"{"code":401,"msg":"token expired or incorrect","success":false}"#
        let unauth = ZCodeProvider.parseQuotaResponse(
            Data(unauthJSON.utf8),
            providerId: "zcode",
            region: .global
        )
        guard case .needsAuth = unauth else {
            Issue.record("Expected .needsAuth, got \(unauth)")
            return
        }
    }

    @Test("Claude web cookie normalization handles sessionKey, bare token, and cURL")
    func testClaudeWebCookieNormalization() {
        #expect(
            ClaudeOAuthService.normalizedWebCookieHeader(from: "sk-ant-sid01-abc123")
                == "sessionKey=sk-ant-sid01-abc123"
        )
        #expect(
            ClaudeOAuthService.normalizedWebCookieHeader(from: "sessionKey=sk-ant-sid01-xyz; __cf_bm=123")
                == "sessionKey=sk-ant-sid01-xyz; __cf_bm=123"
        )
        let curl = """
        curl 'https://claude.ai/api/organizations/1234/usage' \
          -H 'accept: */*' \
          -b 'sessionKey=sk-ant-sid01-curl; anthropic-device-id=dev1'
        """
        #expect(
            ClaudeOAuthService.normalizedWebCookieHeader(from: curl)
                == "sessionKey=sk-ant-sid01-curl; anthropic-device-id=dev1"
        )
        #expect(ClaudeOAuthService.normalizedWebCookieHeader(from: "   ") == nil)
    }

    @Test("Claude organization selection prefers chat capability")
    func testClaudeOrganizationSelection() throws {
        let json = """
        [
          {
            "uuid": "org-api-only",
            "name": "API Org",
            "capabilities": ["api"]
          },
          {
            "uuid": "org-chat",
            "name": "Personal Pro",
            "capabilities": ["chat", "claude_max"]
          }
        ]
        """
        let selected = ClaudeOAuthService.parseOrganizationSelection(from: Data(json.utf8))
        #expect(selected?.uuid == "org-chat")
        #expect(selected?.name == "Personal Pro")
    }

    @Test("PKCE state is 43 chars and Claude OAuth URL matches Claude Code authorize params")
    func testClaudeOAuthAuthorizationURLAndPKCEState() throws {
        let state = PKCE.generateState()
        #expect(state.count == 43)

        let url = try #require(
            ClaudeOAuthService.buildAuthorizationURL(
                state: state,
                codeChallenge: "test-challenge_123",
                redirectURI: "http://localhost:54545/callback"
            )
        )
        let query = try #require(url.query(percentEncoded: false))
        let abs = url.absoluteString
        #expect(abs.hasPrefix("https://claude.ai/oauth/authorize?"))
        #expect(abs.contains("code=true"))
        #expect(abs.contains("client_id=9d1c250a-e61b-44d9-88ed-5944d1962f5e"))
        #expect(abs.contains("response_type=code"))
        #expect(abs.contains("redirect_uri=http%3A%2F%2Flocalhost%3A54545%2Fcallback"))
        #expect(abs.contains("user%3Asessions%3Aclaude_code"))
        #expect(abs.contains("code_challenge=test-challenge_123"))
        #expect(abs.contains("code_challenge_method=S256"))
        #expect(abs.contains("state=\(state)"))
        #expect(query.contains("user:profile"))
    }

    @Test("Legacy config.json decodes without new multi-account fields and avoids resurrecting deleted accounts")
    func testLegacyConfigMigrationAndDeletionSafety() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AILimitsTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        // Legacy config missing `accountLabel`, `accountEmail`, `seededBuiltInKinds`, and missing `zcode`.
        let legacyJSON = """
        {
          "refreshIntervalSeconds": 180,
          "providers": [
            {
              "id": "grok",
              "name": "Grok",
              "kind": "grok",
              "isEnabled": true,
              "accentHex": "#38BDF8",
              "symbolName": "bolt.horizontal.circle.fill",
              "grokAuthMode": "webSession"
            },
            {
              "id": "chatgpt",
              "name": "ChatGPT / Codex",
              "kind": "chatgpt",
              "isEnabled": true,
              "accentHex": "#10B981",
              "symbolName": "sparkles"
            },
            {
              "id": "gemini-antigravity",
              "name": "Gemini / Antigravity",
              "kind": "geminiAntigravity",
              "isEnabled": true,
              "accentHex": "#A855F7",
              "symbolName": "globe.americas.fill"
            },
            {
              "id": "claude",
              "name": "Claude",
              "kind": "claude",
              "isEnabled": true,
              "accentHex": "#D97757",
              "symbolName": "brain.head.profile"
            }
          ]
        }
        """
        try Data(legacyJSON.utf8).write(to: tempDir.appendingPathComponent("config.json"))

        let store = ConfigStore(directoryURL: tempDir)
        var settings = store.loadSettings()

        #expect(settings.refreshIntervalSeconds == 180)
        #expect(settings.providers.first(where: { $0.id == "grok" })?.accountLabel == nil)
        #expect(settings.providers.first(where: { $0.id == "grok" })?.accountEmail == nil)
        #expect(settings.providers.first(where: { $0.id == "gemini-antigravity" })?.name == "Antigravity")
        // Missing built-in kind (zcode) was seeded once.
        #expect(settings.providers.contains(where: { $0.kind == .zcode }))
        #expect(settings.seededBuiltInKinds?.contains(.grok) == true)
        #expect(settings.seededBuiltInKinds?.contains(.zcode) == true)

        // Deleting legacy "grok" must not resurrect it on next loadSettings().
        settings.providers.removeAll { $0.id == "grok" }
        store.saveSettings(settings)

        let reloaded = store.loadSettings()
        #expect(!reloaded.providers.contains(where: { $0.id == "grok" }))
        #expect(reloaded.providers.filter { $0.kind == .grok }.isEmpty)
    }

    @Test("Multiple accounts of the same kind round-trip through ConfigStore with distinct labels")
    func testMultiAccountRoundTripAndDisplayTitle() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AILimitsTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ConfigStore(directoryURL: tempDir)
        let first = ProviderConfig.makeAccount(kind: .geminiAntigravity, accountLabel: "personal@gmail.com", id: "gemini-antigravity")
        var second = ProviderConfig.makeAccount(kind: .geminiAntigravity, accountLabel: "Work")
        second.accountEmail = "work@company.com"
        let third = ProviderConfig.makeAccount(kind: .zcode, accountLabel: "China", zcodeRegion: .china)

        #expect(first.displayTitle == "Antigravity · personal@gmail.com")
        #expect(second.displayTitle == "Antigravity · Work")
        #expect(second.id.hasPrefix("gemini-antigravity-"))
        #expect(third.zcodeRegion == .china)

        let settings = AppSettings(providers: [first, second, third])
        store.saveSettings(settings)

        let loaded = store.loadSettings()
        let antigravityAccounts = loaded.providers.filter { $0.kind == .geminiAntigravity }
        #expect(antigravityAccounts.count == 2)
        #expect(antigravityAccounts[0].id == "gemini-antigravity")
        #expect(antigravityAccounts[0].accountLabel == "personal@gmail.com")
        #expect(antigravityAccounts[1].id == second.id)
        #expect(antigravityAccounts[1].accountLabel == "Work")
        #expect(antigravityAccounts[1].accountEmail == "work@company.com")
        #expect(loaded.providers.first(where: { $0.id == third.id })?.zcodeRegion == .china)
    }

    @Test("OAuth services derive legacy secret keys for legacy ids and namespaced keys for additional accounts")
    func testPerAccountSecretKeyDerivationAndIsolation() throws {
        #expect(GrokOAuthService.secretKey(for: "grok") == "grok-oauth")
        #expect(GrokOAuthService.secretKey(for: "grok-2") == "grok-oauth.grok-2")
        #expect(ChatGPTOAuthService.secretKey(for: "chatgpt") == "chatgpt-oauth")
        #expect(ChatGPTOAuthService.secretKey(for: "chatgpt-work") == "chatgpt-oauth.chatgpt-work")
        #expect(AntigravityOAuthService.secretKey(for: "gemini-antigravity") == "antigravity-oauth")
        #expect(AntigravityOAuthService.secretKey(for: "gemini-antigravity-2") == "antigravity-oauth.gemini-antigravity-2")
        #expect(ClaudeOAuthService.secretKey(for: "claude") == "claude-oauth")
        #expect(ClaudeOAuthService.secretKey(for: "claude-team") == "claude-oauth.claude-team")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AILimitsTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = ConfigStore(directoryURL: tempDir)

        let gptA = ChatGPTOAuthTokens(accessToken: "tok-a", refreshToken: "ref-a", accountId: "acc-a", email: "a@gpt.test")
        let gptB = ChatGPTOAuthTokens(accessToken: "tok-b", refreshToken: "ref-b", accountId: "acc-b", email: "b@gpt.test")
        ChatGPTOAuthService.saveTokens(gptA, to: store, providerId: "chatgpt")
        ChatGPTOAuthService.saveTokens(gptB, to: store, providerId: "chatgpt-work")

        #expect(ChatGPTOAuthService.loadTokens(from: store, providerId: "chatgpt")?.accessToken == "tok-a")
        #expect(ChatGPTOAuthService.loadTokens(from: store, providerId: "chatgpt-work")?.accessToken == "tok-b")

        let antA = AntigravityOAuthTokens(accessToken: "ag-a", refreshToken: "ag-ref-a", email: "a@gmail.com")
        let antB = AntigravityOAuthTokens(accessToken: "ag-b", refreshToken: "ag-ref-b", email: "b@gmail.com")
        AntigravityOAuthService.saveTokens(antA, to: store, providerId: "gemini-antigravity")
        AntigravityOAuthService.saveTokens(antB, to: store, providerId: "gemini-antigravity-work")

        #expect(AntigravityOAuthService.loadTokens(from: store, providerId: "gemini-antigravity")?.email == "a@gmail.com")
        #expect(AntigravityOAuthService.loadTokens(from: store, providerId: "gemini-antigravity-work")?.email == "b@gmail.com")

        // Deleting/clearing account B secrets removes both OAuth and manual secret for B without touching A.
        store.setSecret("manual-cookie-a", for: "claude")
        store.setSecret("manual-cookie-b", for: "claude-work")
        ClaudeOAuthService.saveTokens(ClaudeOAuthTokens(accessToken: "cl-a"), to: store, providerId: "claude")
        ClaudeOAuthService.saveTokens(ClaudeOAuthTokens(accessToken: "cl-b"), to: store, providerId: "claude-work")

        store.clearAllSecrets(for: "claude-work", kind: .claude)

        #expect(store.secret(for: "claude-work") == nil)
        #expect(ClaudeOAuthService.loadTokens(from: store, providerId: "claude-work") == nil)
        #expect(store.secret(for: "claude") == "manual-cookie-a")
        #expect(ClaudeOAuthService.loadTokens(from: store, providerId: "claude")?.accessToken == "cl-a")
    }

    @Test("Parsers stamp passed non-legacy providerId onto UsageSnapshot and surface ChatGPT credits")
    func testParsersPreserveProviderIdAndChatGPTCredits() throws {
        let agJSON: [String: Any] = [
            "response": [
                "groups": [[
                    "displayName": "Gemini Models",
                    "buckets": [[
                        "bucketId": "gemini-5h",
                        "displayName": "Five Hour Limit",
                        "window": "5h",
                        "remainingFraction": 0.75
                    ]]
                ]]
            ]
        ]
        let agSnap = try #require(
            AntigravityQuotaParser.parse(json: agJSON, rawJSON: "{}", email: "u@work.com", providerId: "gemini-antigravity-2")
        )
        #expect(agSnap.providerId == "gemini-antigravity-2")

        let gptJSON: [String: Any] = [
            "plan_type": "pro",
            "email": "u@openai.test",
            "rate_limit": [
                "primary_window": ["used_percent": 20, "limit_window_seconds": 18000],
                "custom_window": ["used_percent": 35, "limit_window_seconds": 3600]
            ],
            "credits": [
                "has_credits": true,
                "unlimited": false,
                "balance": 14.5
            ]
        ]
        let gptSnap = try #require(
            ChatGPTUsageParser.parseWhamUsage(json: gptJSON, rawJSON: "{}", accountFallback: nil, providerId: "chatgpt-2")
        )
        #expect(gptSnap.providerId == "chatgpt-2")
        #expect(gptSnap.extraWindows.contains(where: { $0.id == "wham-credits" && $0.limitValue == 14.5 }))
        #expect(gptSnap.extraWindows.contains(where: { $0.id == "wham-custom_window" }))

        let claudeJSON: [String: Any] = [
            "five_hour": ["utilization": 12.0]
        ]
        let claudeSnap = try #require(
            ClaudeUsageParser.parseOAuthUsage(
                json: claudeJSON,
                rawJSON: "{}",
                accountLabel: "u@claude.test",
                planName: "Max",
                providerId: "claude-2"
            )
        )
        #expect(claudeSnap.providerId == "claude-2")

        let grokACPJSON: [String: Any] = [
            "config": [
                "currentPeriod": ["type": "USAGE_PERIOD_TYPE_WEEKLY"],
                "creditUsagePercent": 18.0
            ]
        ]
        let grokSnap = try #require(
            GrokParsers.parseACPBillingPayload(jsonObject: grokACPJSON, rawJSON: "{}", providerId: "grok-2")
        )
        #expect(grokSnap.providerId == "grok-2")

        let grokWebSnap = try #require(
            GrokParsers.parseGrokWebResponses(
                rateLimitPayloads: [("DEFAULT grok-3", ["remainingQueries": 50, "totalQueries": 100, "windowSizeSeconds": 7200])],
                rawCombinedJSON: "{}",
                providerId: "grok-3"
            )
        )
        #expect(grokWebSnap.providerId == "grok-3")
    }

    @Test("Antigravity OAuth URL uses select_account consent and GrokWebFetcher isolates non-legacy data stores")
    func testAccountChooserPromptAndWebKitStoreIdentifiers() throws {
        let url = try #require(
            AntigravityOAuthService.buildAuthorizationURL(state: "st", codeChallenge: "ch")
        )
        let comps = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(query["prompt"] == "select_account consent")

        #expect(GrokWebFetcher.websiteDataStoreIdentifier(for: "grok") == nil)
        let idA = try #require(GrokWebFetcher.websiteDataStoreIdentifier(for: "grok-acc-1"))
        let idA2 = try #require(GrokWebFetcher.websiteDataStoreIdentifier(for: "grok-acc-1"))
        let idB = try #require(GrokWebFetcher.websiteDataStoreIdentifier(for: "grok-acc-2"))
        #expect(idA == idA2)
        #expect(idA != idB)
    }
}
