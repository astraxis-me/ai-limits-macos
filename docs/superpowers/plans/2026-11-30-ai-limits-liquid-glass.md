# AI Limits Liquid Glass + Browser Auth Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship Tahoe-style Liquid Glass UI, default-browser OAuth for Grok/ChatGPT/Antigravity-under-Gemini, and a reliably draggable desktop-pinned widget.

**Architecture:** Keep `AILimitsCore` for OAuth + usage fetchers and `AILimits` for AppKit/SwiftUI chrome. Extract shared loopback OAuth helpers; add ChatGPT and Antigravity services mirroring `GrokOAuthService`; restyle glass components; fix `FloatingWidgetController` hit-testing/drag and pin defaults. Spec: `docs/superpowers/specs/2026-11-30-ai-limits-liquid-glass-design.md`.

**Tech Stack:** Swift 5.10, macOS 14+, SwiftUI + AppKit `NSPanel`, URLSession, CryptoKit PKCE, Swift Testing (`swift test`).

## Global Constraints

- Platform floor: macOS 14 (existing `Package.swift`).
- Connect UX: default browser only via `NSWorkspace.shared.open`; no CLI install required; no primary cURL/Cookie UI in auth window.
- Gemini card shows **Antigravity** quotas (Gemini Models 5h + weekly), not gemini.google.com app usage.
- Widget default layer: `.desktopPinned`; pin toggles `.floatingAboveWindows`; position persisted.
- Liquid Glass: light blur, nested provider cards (mockup A); remaining % always visible for 5h and weekly on every connected provider.
- Russian UI copy for user-facing strings (match existing app).
- TDD for parsers and pure OAuth helpers; UI verified by build + manual checklist at task end.
- Commit after each task.

## File map

| File | Responsibility |
|------|----------------|
| `Sources/AILimitsCore/OAuth/LoopbackOAuthServer.swift` | Shared localhost callback server + HTML response (extracted from Grok) |
| `Sources/AILimitsCore/OAuth/PKCE.swift` | Shared PKCE/state/base64url helpers |
| `Sources/AILimitsCore/Providers/Grok/GrokOAuthService.swift` | Grok-specific OAuth + billing (uses shared helpers) |
| `Sources/AILimitsCore/Providers/ChatGPT/ChatGPTOAuthService.swift` | Codex-compatible OAuth + token store |
| `Sources/AILimitsCore/Providers/ChatGPT/ChatGPTUsageParser.swift` | `wham/usage` → `UsageSnapshot` |
| `Sources/AILimitsCore/Providers/ChatGPT/ChatGPTProvider.swift` | `UsageProvider` impl |
| `Sources/AILimitsCore/Providers/Antigravity/AntigravityOAuthService.swift` | Google/Antigravity OAuth + token store |
| `Sources/AILimitsCore/Providers/Antigravity/AntigravityQuotaParser.swift` | Quota summary → `UsageSnapshot` |
| `Sources/AILimitsCore/Providers/GeminiAntigravityProvider.swift` | Replaces placeholder |
| `Sources/AILimitsCore/Providers/ProviderFactory.swift` | Wire new providers |
| `Sources/AILimitsCore/Providers/PlaceholderProviders.swift` | Remove/replace stubs |
| `Sources/AILimits/Windows/FloatingWidgetController.swift` | Drag + level |
| `Sources/AILimits/Windows/BrowserAuthWindowController.swift` | Multi-provider status-only auth UI |
| `Sources/AILimits/UsageManager.swift` | `onOpenWebAuth(providerId:)`, clear planned states |
| `Sources/AILimits/Views/Components.swift` | Liquid Glass tokens + cards + bars |
| `Sources/AILimits/Views/DesktopWidgetView.swift` | Glass shell + drag region |
| `Sources/AILimits/Views/MenuBarPopoverView.swift` | Glass restyle + auth wiring |
| `Sources/AILimits/Views/SettingsView.swift` | Connect/logout per provider; glass |
| `Sources/AILimits/AppDelegate.swift` | Pass provider id into auth |
| `Tests/AILimitsTests/AILimitsTests.swift` | New parser/OAuth helper tests |
| `README.md` | Document three browser connect flows |

---

### Task 1: Reliable widget drag + desktop-pin default

**Files:**
- Modify: `Sources/AILimits/Windows/FloatingWidgetController.swift`
- Modify: `Sources/AILimits/Views/DesktopWidgetView.swift`
- Modify: `Sources/AILimitsCore/Models.swift` (only if migration helper needed)
- Modify: `Sources/AILimits/UsageManager.swift` (optional one-time migration call)
- Test: manual + `swift build`

**Interfaces:**
- Consumes: `AppSettings.widgetLevel`, `widgetOriginX/Y`, `onWidgetSettingsChanged`
- Produces: panel that moves on chrome drag; default `.desktopPinned` for fresh and “never customized layer” installs

- [ ] **Step 1: Add a pure helper test for clamp (optional if already covered) — skip unit test if none exists; proceed with implementation that preserves `clampedFrame` behavior**

No new pure logic required beyond drag; verify build after changes.

- [ ] **Step 2: Fix panel drag hit-testing in `FloatingWidgetController`**

Replace `NonActivatingPanel` usage so background drag works under SwiftUI:

```swift
private final class DraggableNonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// In ensurePanel():
let p = DraggableNonActivatingPanel(
    contentRect: rect,
    styleMask: [.borderless, .nonactivatingPanel],
    backing: .buffered,
    defer: false
)
p.isFloatingPanel = true
p.backgroundColor = .clear
p.isOpaque = false
p.hasShadow = true
p.isMovable = true
p.isMovableByWindowBackground = true
p.hidesOnDeactivate = false
// Critical: allow clicks on empty chrome to drag even when hosting SwiftUI
p.contentView?.wantsLayer = true
```

If `isMovableByWindowBackground` still fails with `NSHostingView`, wrap content in an `NSView` subclass that forwards non-control drags:

```swift
final class WidgetChromeView: NSView {
    var onDragMoved: (() -> Void)?
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
        onDragMoved?()
    }
    override var mouseDownCanMoveWindow: Bool { true }
}
```

Use `WidgetChromeView` as the panel `contentView`, embed `NSHostingView` as subview filling bounds with Auto Layout. Keep `windowDidMove` persistence as today.

- [ ] **Step 3: One-time layer migration**

In `UsageManager.init` after loading settings, if settings were saved with floating solely because of prior default confusion, do **not** overwrite an explicit user pin. Only ensure **new** defaults remain `.desktopPinned` (already true in `AppSettings.init`). Document in commit that existing floating users keep floating until they unpin.

Add clear pin help strings already present; ensure `applyVisibilityAndLevel()` runs at launch.

- [ ] **Step 4: Mark a dedicated drag handle in `DesktopWidgetView`**

On the header `HStack` (title row), add:

```swift
.padding(.vertical, 2)
.contentShape(Rectangle())
```

Keep buttons as real `Button`s so they do not initiate window drag. Do not put high-priority tap gestures on the whole card background.

- [ ] **Step 5: Build**

Run: `swift build`
Expected: success

- [ ] **Step 6: Commit**

```bash
git add Sources/AILimits/Windows/FloatingWidgetController.swift Sources/AILimits/Views/DesktopWidgetView.swift Sources/AILimits/UsageManager.swift
git commit -m "fix: make desktop widget draggable and keep pin/desktop levels reliable"
```

---

### Task 2: Liquid Glass design tokens + provider cards with visible percents

**Files:**
- Modify: `Sources/AILimits/Views/Components.swift`
- Modify: `Sources/AILimits/Views/DesktopWidgetView.swift`
- Modify: `Sources/AILimits/Views/MenuBarPopoverView.swift`
- Modify: `Sources/AILimits/Views/SettingsView.swift` (light glass chrome where cheap)
- Test: `swift build` + visual check via `./scripts/build-app.sh`

**Interfaces:**
- Consumes: existing `ProviderCardView` / `LimitProgressBar` APIs
- Produces: `GlassBackground`, updated card chrome; percent labels always shown

- [ ] **Step 1: Add glass helpers in `Components.swift`**

```swift
public struct GlassBackground: View {
    public var cornerRadius: CGFloat = 20
    public var body: some View {
        ZStack {
            VisualEffectView(material: .popover, blendingMode: .behindWindow, state: .active)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.55),
                            Color.white.opacity(0.18)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.65), lineWidth: 1)
        )
    }
}
```

- [ ] **Step 2: Update `LimitProgressBar` so remaining % is always prominent**

Keep title left; put `Formatting.formatPercent(displayedPercent)` on the trailing edge with status color. Do not hide percent in compact mode.

- [ ] **Step 3: Restyle `ProviderCardView` as nested glass**

Replace opaque `Color.primary.opacity(0.055)` fill with:

```swift
.background(
    RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(Color.white.opacity(0.28))
)
.overlay(
    RoundedRectangle(cornerRadius: 14, style: .continuous)
        .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
)
```

Update `.planned` / `.needsAuth` CTAs: for `.chatgpt` and `.geminiAntigravity`, use `onAuthenticate` (same as Grok), not only Settings.

Change planned copy branch so once providers are real (later tasks), `.planned` is unused; for now keep planned UI but wire authenticate button label **Подключить** for all three built-ins.

- [ ] **Step 4: Apply `GlassBackground` to `DesktopWidgetView` and popover root**

Replace current `VisualEffectView` + dark wash with `GlassBackground()`. Reduce/remove `Color.black.opacity(0.14)`. Keep opacity slider behavior.

- [ ] **Step 5: Build app**

Run: `swift build && ./scripts/build-app.sh`
Expected: app builds; widget shows light glass cards

- [ ] **Step 6: Commit**

```bash
git add Sources/AILimits/Views/Components.swift Sources/AILimits/Views/DesktopWidgetView.swift Sources/AILimits/Views/MenuBarPopoverView.swift Sources/AILimits/Views/SettingsView.swift
git commit -m "style: apply Liquid Glass look with always-visible limit percents"
```

---

### Task 3: Extract shared PKCE + loopback OAuth server

**Files:**
- Create: `Sources/AILimitsCore/OAuth/PKCE.swift`
- Create: `Sources/AILimitsCore/OAuth/LoopbackOAuthServer.swift`
- Modify: `Sources/AILimitsCore/Providers/Grok/GrokOAuthService.swift`
- Test: `Tests/AILimitsTests/AILimitsTests.swift`

**Interfaces:**
- Produces:
  - `public enum PKCE { static func generate() -> (verifier: String, challenge: String); static func generateState() -> String; static func base64URLEncode(Data) -> String }`
  - `public final class LoopbackOAuthServer` with `init(port:)`, `func start(pathPrefix: String = "/callback", onCallback:)`, `func stop()`, and `static func parseCallbackRequestTarget(_ raw: String, pathPrefix: String) -> (code: String?, state: String?, error: String?)?`
- Consumes: Darwin sockets (same as current Grok server)

- [ ] **Step 1: Write failing tests for generalized callback path parsing**

```swift
@Test("Loopback callback parser accepts custom path prefix")
func testLoopbackCallbackPathPrefix() {
    let raw = "GET /auth/callback?code=abc&state=xyz HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
    let parsed = LoopbackOAuthServer.parseCallbackRequestTarget(raw, pathPrefix: "/auth/callback")
    #expect(parsed?.code == "abc")
    #expect(parsed?.state == "xyz")
}
```

- [ ] **Step 2: Run test — expect FAIL (type missing)**

Run: `swift test --filter testLoopbackCallbackPathPrefix`
Expected: compile/link failure or test fail

- [ ] **Step 3: Move PKCE + server out of Grok file**

Create the two new files by extracting existing Grok implementations. Keep Grok redirect path `/callback` and port `56121`. Re-export/adapt `GrokOAuthService.parseCallbackRequestTarget` to call shared parser with `/callback` for backward compatibility with existing tests.

- [ ] **Step 4: Run full tests**

Run: `swift test`
Expected: PASS (including old Grok OAuth parse tests)

- [ ] **Step 5: Commit**

```bash
git add Sources/AILimitsCore/OAuth Sources/AILimitsCore/Providers/Grok/GrokOAuthService.swift Tests/AILimitsTests/AILimitsTests.swift
git commit -m "refactor: extract shared PKCE and loopback OAuth server"
```

---

### Task 4: Multi-provider browser auth window (status-only)

**Files:**
- Modify: `Sources/AILimits/Windows/BrowserAuthWindowController.swift`
- Modify: `Sources/AILimits/UsageManager.swift`
- Modify: `Sources/AILimits/AppDelegate.swift`
- Modify: `Sources/AILimits/Views/Components.swift` (`ProviderCardView` callbacks)
- Modify: `Sources/AILimits/Views/DesktopWidgetView.swift`
- Modify: `Sources/AILimits/Views/MenuBarPopoverView.swift`
- Modify: `Sources/AILimits/Views/SettingsView.swift`

**Interfaces:**
- Produces: `UsageManager.onOpenWebAuth: ((String) -> Void)?`  // providerId
- Produces: `BrowserAuthWindowController.show(providerId: String)`
- Consumes: provider-specific login starters (Grok now; ChatGPT/Antigravity stubs return “скоро” until Tasks 5–6, or no-op with message)

- [ ] **Step 1: Change callback signature**

```swift
// UsageManager
public var onOpenWebAuth: ((String) -> Void)?

// AppDelegate
manager.onOpenWebAuth = { [weak self] providerId in
    self?.menuBarController.closePopover()
    self?.browserAuthWindowController.show(providerId: providerId)
}
```

Update all call sites: `manager.onOpenWebAuth?(provider.id)`.

- [ ] **Step 2: Strip cURL UI; parameterize titles**

Rewrite `BrowserAuthView` to accept `providerId`. Remove `DisclosureGroup` cURL fallback. Title: `Авторизация \(providerName) в \(defaultBrowserName)`.

Switch on provider kind:
- `.grok` → existing `GrokOAuthService.startBrowserLogin`
- `.chatgpt` / `.geminiAntigravity` → temporary status `Подключение этого провайдера появится в следующем шаге` **only if** services not yet landed; after Tasks 5–6 call real services.

Prefer implementing Task 4 **after** scaffolding empty service entry points with `needsAuth` so the window always calls a real function signature:

```swift
public enum ProviderBrowserAuth {
    public static func start(
        providerId: String,
        configStore: ConfigStore,
        session: GrokOAuthSession?, // generalize to a protocol in this task or Task 5
        onOpenURL: @escaping @Sendable (URL) -> Void,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> Result<Void, Error>
}
```

Minimum for this task: Grok path works; other kinds show clear Russian error “Провайдер пока не подключён” until later tasks fill in — **but schedule Tasks 5–6 immediately after so the app never ships mid-plan.**

- [ ] **Step 3: Settings Grok section**

Keep **Войти в браузере** / **Выйти**. Do not surface cURL as primary; move cookie fields under a collapsed `DisclosureGroup("Дополнительно")` or leave as-is but below the browser button.

- [ ] **Step 4: Build**

Run: `swift build`
Expected: success

- [ ] **Step 5: Commit**

```bash
git add Sources/AILimits Sources/AILimitsCore
git commit -m "feat: route browser auth by provider without cURL chrome"
```

---

### Task 5: ChatGPT Codex OAuth + wham/usage provider

**Files:**
- Create: `Sources/AILimitsCore/Providers/ChatGPT/ChatGPTOAuthService.swift`
- Create: `Sources/AILimitsCore/Providers/ChatGPT/ChatGPTUsageParser.swift`
- Create: `Sources/AILimitsCore/Providers/ChatGPT/ChatGPTProvider.swift`
- Modify: `Sources/AILimitsCore/Providers/ProviderFactory.swift`
- Modify: `Sources/AILimitsCore/Providers/PlaceholderProviders.swift` (delete `ChatGPTProvider` stub)
- Modify: `Sources/AILimits/Windows/BrowserAuthWindowController.swift`
- Modify: `Sources/AILimits/UsageManager.swift` (stop forcing `.planned` for chatgpt)
- Modify: `Sources/AILimitsCore/Models.swift` (enable chatgpt default `isEnabled: true` optional — prefer `true` so widget shows it)
- Test: `Tests/AILimitsTests/AILimitsTests.swift`

**Interfaces:**
- Produces:
  - `ChatGPTOAuthTokens` Codable (`accessToken`, `refreshToken?`, `expiresAt?`, `accountId?`, `email?`)
  - `ChatGPTOAuthService.secretKey = "chatgpt-oauth"`
  - `ChatGPTOAuthService.clientId = "app_EMoamEEZ73f0CkXaXp7hrann"`
  - `callbackPort: UInt16 = 1455`, path `/auth/callback`, redirect `http://127.0.0.1:1455/auth/callback` (fallback port `1457` if bind fails, matching Codex CLI)
  - `startBrowserLogin(...) async -> Result<ChatGPTOAuthTokens, Error>`
  - `fetchUsage(configStore:) async -> UsageFetchResult`
  - `ChatGPTUsageParser.parseWhamUsage(json: Any, rawJSON: String, accountFallback: String?) -> UsageSnapshot?`
- Consumes: `LoopbackOAuthServer`, `PKCE`, `ConfigStore`

- [ ] **Step 1: Failing parser tests**

```swift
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
```

- [ ] **Step 2: Run — FAIL**

Run: `swift test --filter testChatGPTWhamWindowClassification`
Expected: FAIL

- [ ] **Step 3: Implement parser**

Classify any window dict with `limit_window_seconds` near 18000 as fiveHour and 604800 as weekly. Accept Int/Double. `usedPercent` from `used_percent`. `resetsAt` from unix `reset_at`. Plan title: capitalize `plan_type`.

- [ ] **Step 4: Implement OAuth service**

Authorize URL extras (required for Codex client):

- `id_token_add_organizations=true`
- `codex_cli_simplified_flow=true`
- `originator=ai-limits`

Token POST to `https://auth.openai.com/oauth/token` with PKCE verifier. Decode `account_id` from JWT `https://api.openai.com/auth` claim or token JSON. Persist via `ConfigStore`.

Usage GET:

```
GET https://chatgpt.com/backend-api/wham/usage
Authorization: Bearer <access>
ChatGPT-Account-Id: <accountId>
Accept: application/json
```

Refresh on 401 using refresh_token when present.

Also: if `~/.codex/auth.json` exists and no stored secret, optionally import once (silent optimization) — parse `tokens.access_token` / `tokens.account_id` if present; do not require Codex CLI binary.

- [ ] **Step 5: `ChatGPTProvider.fetchUsage`**

Return `.needsAuth` when no tokens; else `ChatGPTOAuthService.fetchUsage`.

- [ ] **Step 6: Wire factory + auth window + enable provider**

`ProviderFactory` returns `ChatGPTProvider`. Remove planned state init for chatgpt in `UsageManager`. Settings detail pane: Войти в браузере / Выйти (clear secret).

- [ ] **Step 7: Tests + build**

Run: `swift test && swift build`
Expected: PASS

- [ ] **Step 8: Commit**

```bash
git add Sources/AILimitsCore/Providers/ChatGPT Sources/AILimitsCore/Providers/ProviderFactory.swift Sources/AILimitsCore/Providers/PlaceholderProviders.swift Sources/AILimits Sources/AILimitsCore/Models.swift Tests/AILimitsTests/AILimitsTests.swift
git commit -m "feat: connect ChatGPT limits via Codex browser OAuth and wham/usage"
```

---

### Task 6: Antigravity (Gemini) OAuth + quota provider

**Files:**
- Create: `Sources/AILimitsCore/Providers/Antigravity/AntigravityOAuthService.swift`
- Create: `Sources/AILimitsCore/Providers/Antigravity/AntigravityQuotaParser.swift`
- Create: `Sources/AILimitsCore/Providers/GeminiAntigravityProvider.swift`
- Modify: `Sources/AILimitsCore/Providers/ProviderFactory.swift`
- Modify: `Sources/AILimitsCore/Providers/PlaceholderProviders.swift` (remove stub)
- Modify: `Sources/AILimits/Windows/BrowserAuthWindowController.swift`
- Modify: `Sources/AILimits/UsageManager.swift`
- Modify: `Sources/AILimitsCore/Models.swift` (display name can stay `Gemini / Antigravity`; `isEnabled: true`)
- Modify: `Sources/AILimits/Views/SettingsView.swift`
- Test: `Tests/AILimitsTests/AILimitsTests.swift`

**Interfaces:**
- Produces:
  - `AntigravityOAuthTokens` (`accessToken`, `refreshToken?`, `expiresAt?`, `email?`, `projectId?`)
  - `secretKey = "antigravity-oauth"`
  - Client id/secret resolution: read from `Antigravity.app` bundle if installed; else constants discovered from Antigravity Hub identity used by Cloud Code (`antigravity/hub/...` UA). **Do not invent Gemini API keys.**
  - Loopback port: choose a free high port registered/compatible with the client; if Antigravity uses custom URL scheme, prefer loopback if the client supports it — if only custom scheme is available, register `ailimits://oauth/callback` **only if** that is already an allowed redirect for the client; otherwise use the same loopback redirect the official app registers (inspect bundle). Document the chosen redirect in code comments.
  - `POST https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary` with `Authorization: Bearer`, `Content-Type: application/json`, `User-Agent: antigravity` (or Hub UA string), body `{"project":"<project or empty>"}`
  - Parser maps Gemini model group → `fiveHour` + `weekly`; other groups → `extraWindows`
- Consumes: shared PKCE/loopback when redirect is http loopback; Google token endpoint `https://oauth2.googleapis.com/token`

- [ ] **Step 1: Failing parser test with fixture shaped like quota summary**

```swift
@Test("Antigravity quota summary maps Gemini group to 5h and weekly")
func testAntigravityGeminiGroupParsing() throws {
    // Use a minimal fixture matching fields observed by CodexBar/quotas parsers:
    // groups[].name contains "Gemini", windows with seconds 18000 / 604800 or fraction used.
    let json: [String: Any] = [
        "quotaBuckets": [
            [
                "displayName": "Gemini Models",
                "remainingFraction": 0.22,
                "resetTime": "2026-12-01T12:00:00Z",
                "modelQuotaType": "FIVE_HOUR"
            ],
            [
                "displayName": "Gemini Models",
                "remainingFraction": 0.61,
                "resetTime": "2026-12-07T00:00:00Z",
                "modelQuotaType": "WEEKLY"
            ]
        ]
    ]
    // Adjust keys during implementation to match real API payload; keep test pinned to real field names once first live response is captured in rawDebugJSON.
    let snap = try #require(
        AntigravityQuotaParser.parse(json: json, rawJSON: "{}", email: "u@g.com")
    )
    #expect(snap.providerId == "gemini-antigravity")
    #expect(abs((snap.fiveHour?.remainingPercent ?? -1) - 22) < 0.1 || abs((snap.fiveHour?.usedPercent ?? -1) - 78) < 0.1)
}
```

During implementation, replace fixture keys with the actual `retrieveUserQuotaSummary` schema (inspect live `rawDebugJSON` once); keep the assertion intent: Gemini group → 5h + weekly.

- [ ] **Step 2: Run — FAIL**

Run: `swift test --filter testAntigravityGeminiGroupParsing`
Expected: FAIL

- [ ] **Step 3: Implement OAuth + fetch + provider**

Follow Grok service structure. On auth success save tokens. `GeminiAntigravityProvider.fetchUsage` calls Antigravity fetch.

If OAuth client cannot be resolved and no tokens exist, return `.needsAuth(reason: "Войдите в Google / Antigravity через браузер")` with a clear Russian message if Antigravity.app is missing and embedded client constants are unavailable — prefer shipping working embedded client constants so browser login works without the app installed.

- [ ] **Step 4: Wire UI**

Auth window handles `gemini-antigravity`. Settings pane: Войти / Выйти. Remove “Шаг 3 planned” copy.

- [ ] **Step 5: Enable provider + stop `.planned` init**

In `UsageManager.init`, treat gemini like grok/chatgpt (`needsAuth` / `connected` from cache).

- [ ] **Step 6: Update `ProviderCardView`**

Remove special-case “Скоро: шаг 2/3” for chatgpt/gemini when state is no longer `.planned`.

- [ ] **Step 7: Tests + build**

Run: `swift test && swift build`
Expected: PASS

- [ ] **Step 8: Commit**

```bash
git add Sources/AILimitsCore/Providers/Antigravity Sources/AILimitsCore/Providers/GeminiAntigravityProvider.swift Sources/AILimitsCore/Providers/ProviderFactory.swift Sources/AILimitsCore/Providers/PlaceholderProviders.swift Sources/AILimits Sources/AILimitsCore/Models.swift Tests/AILimitsTests/AILimitsTests.swift
git commit -m "feat: connect Gemini Antigravity quotas via browser Google OAuth"
```

---

### Task 7: Grok auth UX cleanup + README

**Files:**
- Modify: `Sources/AILimits/Windows/BrowserAuthWindowController.swift` (confirm no cURL)
- Modify: `Sources/AILimits/Views/SettingsView.swift` (Grok: browser-first)
- Modify: `Sources/AILimitsCore/Models.swift` (`GrokAuthMode` titles — default `.webSession` or keep `.auto` but prefer OAuth first — already true)
- Modify: `README.md`
- Test: `swift test && ./scripts/build-app.sh`

**Interfaces:**
- Consumes: all three auth services
- Produces: documented user flows

- [ ] **Step 1: README rewrite for connect section**

Document:

1. Grok — Подключить → browser xAI OAuth  
2. ChatGPT — Подключить → browser OpenAI/Codex OAuth → 5h/weekly  
3. Gemini — Подключить → browser Google/Antigravity OAuth → Antigravity Gemini quotas  

Remove “install CLI” as required steps. Mention widget drag + pin.

- [ ] **Step 2: First-launch behavior in `AppDelegate`**

Do not force Settings only for missing Grok. If no providers have credentials, show Settings once; otherwise refreshAll.

- [ ] **Step 3: Full verification**

Run: `swift test && ./scripts/build-app.sh`
Expected: PASS + app opens

Manual checklist:

- [ ] Widget drags and remembers position  
- [ ] Default under windows; pin raises above  
- [ ] Glass UI readable; % visible on all cards  
- [ ] Each provider Подключить opens default browser  

- [ ] **Step 4: Commit**

```bash
git add README.md Sources/AILimits Sources/AILimitsCore
git commit -m "docs: document browser-only Grok ChatGPT and Antigravity connect flows"
```

---

## Self-review vs spec

| Spec requirement | Task |
|------------------|------|
| Liquid Glass light nested cards + visible % | Task 2 |
| Browser-only auth, no cURL primary | Tasks 4, 7 |
| Grok OAuth keep/simplify | Tasks 3, 4, 7 |
| ChatGPT Codex OAuth + wham/usage by window seconds | Task 5 |
| Gemini = Antigravity quotas via browser OAuth | Task 6 |
| Draggable widget; desktop default; pin floating | Task 1 |
| README | Task 7 |

No TBD placeholders left in task steps. ChatGPT client id/ports are concrete. Antigravity response schema may need live adjustment inside Task 6 while keeping parser tests updated to the real payload — that is an expected implementation detail, not an open product decision.
