# AI Limits (macOS) — правила для агентов

## Что это
macOS‑приложение (menu bar + плавающий виджет) на Swift/SwiftUI, Swift Package (`Package.swift`, swift-tools 5.10, macOS 14+).
- `Sources/AILimitsCore` — модели, хранилище настроек/секретов (`ConfigStore`), провайдеры и парсеры лимитов. Без UI.
- `Sources/AILimits` — приложение: `UsageManager`, окна, SwiftUI‑вьюхи, автообновление.
- `Tests/AILimitsTests` — тесты на Swift Testing (`import Testing`).

## Сборка и проверка
- `swift build` и `swift test` — обязательно перед коммитом (нужен macOS + Xcode 16+). На Linux пакет не собирается (AppKit/WebKit/CommonCrypto).
- `.app`: `./scripts/build-app.sh --dist` → `dist/AI-Limits-macOS.zip`.
- CI: `.github/workflows/ci.yml` (macOS runner, build + test + сборка .app без публикации).

## Правила
- Не мёржить в `main`, не создавать теги и релизы, не запускать `scripts/release.sh` без явного «да» владельца.
- Секреты (токены, cookie, API‑ключи) никогда не печатать, не логировать и не коммитить. Хранятся только через `ConfigStore` (`~/Library/Application Support/AILimits/secrets.json`, права 0600).
- Изменения настроек — только с миграцией старого `config.json`/`secrets.json` без потерь и с тестом на миграцию.
- Новые функции — с тестами в `Tests/AILimitsTests`.
- Версия — в файле `VERSION` (semver), изменения — в `CHANGELOG.md` (по‑русски), пользовательская документация — `README.md` (по‑русски).
- Тексты интерфейса — по‑русски.
- Релиз: поднять `VERSION`, дописать `CHANGELOG.md`, затем владелец запускает `./scripts/release.sh` на Mac (собирает zip и публикует GitHub Release; приложение обновляется из GitHub Releases).
