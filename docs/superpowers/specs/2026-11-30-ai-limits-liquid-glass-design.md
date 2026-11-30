# AI Limits — Liquid Glass, Browser Auth, Draggable Widget

**Date:** 2026-11-30  
**Status:** Approved for planning  
**Approach:** Unified browser OAuth + token-backed usage APIs (Approach 1)

## Goal

Upgrade the existing macOS menu-bar + desktop widget app so that:

1. UI uses light **Liquid Glass** (Tahoe-style).
2. **Grok**, **ChatGPT**, and **Gemini/Antigravity** connect via the **default browser** only — confirm login, no CLI install required, no auth-mode clutter.
3. The desktop widget is **draggable**, defaults to **desktop-pinned** (under app windows), and can be raised above windows with an in-widget **pin**.

## Non-goals

- Antigravity as a separate top-level provider card (limits live under **Gemini**).
- Manual cURL / Cookie paste as primary UX (may remain as last-resort code path, hidden from main connect flow).
- Requiring `agy`, `grok`, or `codex` CLI installs for first-time connect.
- Full redesign of custom HTTP/script provider builder beyond glass styling.

---

## 1. Liquid Glass UI

### Visual language

- Light glass: strong blur, soft specular highlight, white/light edge stroke, no heavy dark underlay.
- Outer widget shell: continuous rounded rect (~20–22pt), translucent fill over `NSVisualEffectView` (or equivalent glass material on supported OS).
- Provider rows: **compact nested glass cards** (approved mockup A), not a single flat list pane.
- Accent colors stay per-provider (Grok cyan, ChatGPT green, Gemini/Antigravity purple).
- Progress bars: label left, **remaining %** right (bold, color-coded: green >50, amber 20–50, red <20), thin capsule track.
- Menu bar popover and Settings adopt the same glass tokens (materials, radii, stroke, spacing).

### Information density (required)

Every connected provider card must show, when data exists:

- Provider name + plan badge + connection dot
- **5-hour** remaining % + bar
- **Weekly** remaining % + bar

For Gemini/Antigravity, primary windows are the **Gemini Models** group (5h + weekly). Additional Antigravity groups (e.g. Claude/GPT) may appear as extra windows in non-compact mode only.

Compact mode keeps both % rows but tightens padding; it must not hide the percentage numbers.

### Components to restyle

- `DesktopWidgetView`, `ProviderCardView`, `LimitProgressBar`
- `MenuBarPopoverView`, `SettingsView`, auth status chrome
- Shared glass helpers in `Components.swift` (material wrapper, stroke, card fill)

---

## 2. Browser authentication

### UX contract

1. User taps **Подключить** on a provider card (widget or popover).
2. App opens the **system default browser** (`NSWorkspace.shared.open`).
3. A small non-blocking status surface shows “Ожидание входа…” with Cancel / Re-open URL.
4. On success, tokens are stored; usage refresh runs; status closes.
5. No browser picker, no primary cURL UI, no auth-mode segmented control in the connect path. Remove the cURL/Cookie disclosure from `BrowserAuthWindowController` so connect UI is status-only.

Settings may still show connected account email + **Выйти**. Advanced secret paste is out of the connect happy path (existing Settings fields for Grok cookie may stay collapsed/secondary until a later cleanup).

### Shared infrastructure

Generalize the existing Grok loopback OAuth pattern:

- `LoopbackOAuthServer` (or shared module) per-provider callback port/path
- PKCE where the IdP supports it
- Secure token persistence via `ConfigStore` secrets
- Refresh-token handling where available
- `BrowserAuthCoordinator` parameterized by provider id (replace Grok-only window title/flow)

### Provider specifics

| Provider | Auth | Usage source | Windows shown |
|----------|------|--------------|---------------|
| **Grok** | Existing xAI OAuth 2.1 + PKCE → keep; simplify UI | Existing billing/`GrokOAuthService.fetchBillingUsage` | 5h + weekly |
| **ChatGPT** | Browser OAuth compatible with Codex CLI login (`auth.openai.com`, PKCE, loopback redirect). Use the same public Codex client parameters the CLI uses — do not invent a new “Sign in with ChatGPT” direct-OAuth client (those tokens cannot call `wham/usage`). | `GET https://chatgpt.com/backend-api/wham/usage` with Bearer + `ChatGPT-Account-Id` | Identify windows by `limit_window_seconds` (18000 = 5h, 604800 = weekly), never by primary/secondary slot alone |
| **Gemini** | Google OAuth in default browser using Antigravity’s consumer OAuth client (resolve from installed `Antigravity.app` when present; otherwise use the documented Antigravity Hub client id/secret pair required for Cloud Code quota calls). | `POST …/v1internal:retrieveUserQuotaSummary` (Cloud Code / Antigravity), with Antigravity-compatible `User-Agent` | **Gemini Models** 5h + weekly as primary; other model groups optional extras |

### Token / local credential reuse

If valid local credentials already exist (e.g. prior OAuth secrets in `ConfigStore`, or already-imported compatible tokens), refresh usage without forcing a new browser login. Do **not** require installing CLIs; reading already-present local auth files is allowed as a silent optimization only when it does not change the primary “Подключить → browser” story.

### Error handling

- Timeout (~180s) → clear message + Retry
- User cancel → idle `needsAuth`
- HTTP 401 after refresh failure → `needsAuth` + Подключить again
- Partial/unrecognized payload → `error` with short reason; keep last good snapshot if any

---

## 3. Draggable widget + layer modes

### Default behavior

- Default `widgetLevel = .desktopPinned` (desktop icon level + 1): app windows cover the widget.
- `isMovableByWindowBackground = true` plus a reliable drag path that SwiftUI controls do not swallow (header/background drag region; buttons remain clickable).
- Persist `widgetOriginX/Y` on move (already present); clamp to visible screen frame.

### Pin toggle

- Header pin button switches `.desktopPinned` ↔ `.floatingAboveWindows`.
- Floating uses `.floating` level + join-all-spaces behavior (existing floating branch).
- Pin state persists in settings.

### Bugfix scope

Current panel already sets movable-by-background and saves origin, but users experience a stuck corner + always-on-top feel. Implementation must:

1. Change default level to desktop-pinned.
2. Ensure mouse-down on non-control chrome moves the `NSPanel` (hit-testing / `NSView` drag if SwiftUI blocks `isMovableByWindowBackground`).
3. Re-apply level whenever settings change without resetting origin to the default corner unless no saved origin exists.

---

## 4. Architecture sketch

```
AILimits (AppKit/SwiftUI)
  AppDelegate
  FloatingWidgetController   ← drag + level
  BrowserAuthCoordinator     ← multi-provider browser login UI
  UsageManager               ← refresh orchestration
  Views (Liquid Glass)

AILimitsCore
  GrokOAuthService           ← keep; share loopback helpers
  ChatGPTOAuthService + ChatGPTUsageFetcher (new)
  AntigravityOAuthService + AntigravityQuotaFetcher (new)
  ChatGPTProvider / GeminiAntigravityProvider (replace placeholders)
  ConfigStore secrets keys: grok-oauth, chatgpt-oauth, antigravity-oauth
```

Provider factory wires real implementations instead of `.planned` stubs for chatgpt and geminiAntigravity.

### Data model notes

- Reuse `UsageSnapshot` / `LimitWindow`.
- Gemini card `name` can stay “Gemini” or “Gemini / Antigravity”; plan badge should reflect Antigravity / Google AI plan when known.
- Rename of provider id is **not** required for this change.

---

## 5. Testing

- Unit tests for: ChatGPT `wham/usage` window classification by `limit_window_seconds`; Antigravity quota summary parsing into 5h/weekly; OAuth callback query parsing (shared); percent formatting unchanged.
- Manual: connect each provider in default browser; drag widget; pin on/off; relaunch preserves position and pin; glass readable on light wallpaper.

---

## 6. Implementation order

1. Widget drag + default desktop pin (unblocks daily UX).
2. Liquid Glass restyle of widget/popover/components.
3. Grok auth UX cleanup (browser-only happy path).
4. ChatGPT OAuth + usage.
5. Gemini/Antigravity OAuth + quota.
6. README update for the three connect flows.

---

## Decisions log

- Approach: unified browser OAuth (not cookie-scraping-first, not CLI-required).
- Gemini limits source: **Antigravity** quotas, not gemini.google.com app usage page.
- Widget layer: **C** — desktop default, pin for floating.
- Visual: **A** — nested glass cards; percentages always visible for all providers.
