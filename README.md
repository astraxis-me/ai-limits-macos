# AI Limits for macOS

Меню-бар + виджет на рабочем столе: лимиты **Grok**, **ChatGPT / Codex**, **Antigravity** (Gemini Models), **Claude**. Вход через браузер, без обязательного CLI.

**Репозиторий:** [astraxis-me/ai-limits-macos](https://github.com/astraxis-me/ai-limits-macos)  
**Релизы:** [Releases](https://github.com/astraxis-me/ai-limits-macos/releases)

## Установка (для всех)

Одна команда — скачает последний релиз и поставит в `/Applications`:

```bash
curl -fsSL https://raw.githubusercontent.com/astraxis-me/ai-limits-macos/main/scripts/install.sh | bash
```

Или скачайте `AI-Limits-macOS.zip` со страницы [Releases](https://github.com/astraxis-me/ai-limits-macos/releases), распакуйте и перетащите **AI Limits.app** в «Программы».

При первом запуске macOS может спросить про неизвестного разработчика — **Системные настройки → Конфиденциальность и безопасность → Всё равно открыть** (сборка с ad-hoc подписью).

## Обновления

Приложение само проверяет GitHub Releases (раз в ~12 часов и по кнопке):

- **Трей** → иконка ↻  
- **Настройки → Версия приложения → Проверить обновления**

Новая версия скачивается и **заменяет** `/Applications/AI Limits.app`, затем приложение перезапускается.

## Возможности

| Провайдер | Вход | Что показывается |
|-----------|------|------------------|
| Grok | OAuth xAI | Недельный пул (X Subscription) |
| ChatGPT / Codex | OAuth ChatGPT | 5ч + неделя |
| Antigravity | OAuth Google | Квоты Gemini Models (5ч + неделя) |
| Claude | OAuth Claude / Claude Code | 5ч + неделя |

- Прозрачное стекло в трее и на виджете  
- Выбор %, какой провайдер в строке меню  
- Порядок провайдеров перетаскиванием в настройках  
- Виджет: перетаскивание, компактный режим, поверх окон / на столе  

## Сборка из исходников

Требования: macOS 14+, Swift 5.10 / Command Line Tools (или Xcode).

```bash
./scripts/build-app.sh --install   # → /Applications/AI Limits.app
./scripts/build-app.sh --dist      # → dist/AI Limits.app + AI-Limits-macOS.zip
```

Версия берётся из файла [`VERSION`](VERSION).

## Публикация релиза (maintainers)

```bash
# 1) bump VERSION + CHANGELOG.md
# 2) commit & push
./scripts/release.sh               # сборка zip + gh release create
```

## Лицензия

Используйте свободно для личных и рабочих нужд. Токены OAuth хранятся локально в  
`~/Library/Application Support/AILimits/` и **не** попадают в репозиторий.
