#!/usr/bin/env bash
# One-line install:
#   curl -fsSL https://raw.githubusercontent.com/astraxis-me/ai-limits-macos/main/scripts/install.sh | bash
set -euo pipefail

REPO="astraxis-me/ai-limits-macos"
APP_NAME="AI Limits.app"
INSTALL_DIR="/Applications"
TMP="$(mktemp -d /tmp/ai-limits-install.XXXXXX)"
trap 'rm -rf "${TMP}"' EXIT

echo "▶ AI Limits — загрузка последнего релиза с GitHub…"

API="https://api.github.com/repos/${REPO}/releases/latest"
JSON="$(curl -fsSL -H 'Accept: application/vnd.github+json' -H 'User-Agent: AILimits-Installer' "${API}")"

TAG="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])' <<<"${JSON}")"
ZIP_URL="$(python3 -c '
import json,sys
rel=json.load(sys.stdin)
for a in rel.get("assets",[]):
    n=(a.get("name") or "").lower()
    if n.endswith(".zip") and ("ai-limits" in n or "ailimits" in n):
        print(a["browser_download_url"]); break
' <<<"${JSON}")"

if [[ -z "${ZIP_URL}" ]]; then
    echo "Ошибка: в релизе ${TAG} нет zip-архива AI-Limits-macOS.zip"
    exit 1
fi

echo "▶ Версия ${TAG}"
echo "▶ Скачивание…"
curl -fL --progress-bar -o "${TMP}/AI-Limits-macOS.zip" "${ZIP_URL}"

echo "▶ Распаковка…"
ditto -x -k "${TMP}/AI-Limits-macOS.zip" "${TMP}/out"

APP_SRC="$(find "${TMP}/out" -name "AI Limits.app" -type d | head -n 1)"
if [[ -z "${APP_SRC}" ]]; then
    echo "Ошибка: в архиве нет ${APP_NAME}"
    exit 1
fi

echo "▶ Установка в ${INSTALL_DIR}/${APP_NAME}…"
pkill -x AILimits 2>/dev/null || true
sleep 0.4
rm -rf "${INSTALL_DIR}/${APP_NAME}"
ditto --norsrc "${APP_SRC}" "${INSTALL_DIR}/${APP_NAME}"
xattr -cr "${INSTALL_DIR}/${APP_NAME}" || true
codesign --force --deep --sign - "${INSTALL_DIR}/${APP_NAME}" 2>/dev/null || true

echo "✅ Установлено: ${INSTALL_DIR}/${APP_NAME} (${TAG})"
open "${INSTALL_DIR}/${APP_NAME}"
echo "Готово. Приложение в строке меню macOS."
