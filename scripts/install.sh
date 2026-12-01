#!/usr/bin/env bash
# One-line install:
#   curl -fsSL https://raw.githubusercontent.com/astraxis-me/ai-limits-macos/main/scripts/install.sh | bash
set -euo pipefail

REPO="astraxis-me/ai-limits-macos"
APP_NAME="AI Limits.app"
INSTALL_DIR="/Applications"
TARGET="${INSTALL_DIR}/${APP_NAME}"
STAGING="${INSTALL_DIR}/.${APP_NAME}.new"
BACKUP="${INSTALL_DIR}/.${APP_NAME}.backup"
MOVED_BACKUP=0
INSTALLED_NEW=0
TMP="$(mktemp -d /tmp/ai-limits-install.XXXXXX)"

cleanup() {
    local rc=$?
    if [[ ${rc} -ne 0 ]]; then
        rm -rf "${STAGING}" || true
        if [[ ${MOVED_BACKUP} -eq 1 && ${INSTALLED_NEW} -eq 0 && -d "${BACKUP}" ]]; then
            rm -rf "${TARGET}" || true
            mv "${BACKUP}" "${TARGET}" || true
        fi
    fi
    rm -rf "${TMP}" || true
}
trap cleanup EXIT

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

INFO_PLIST="${APP_SRC}/Contents/Info.plist"
if [[ ! -f "${INFO_PLIST}" ]]; then
    echo "Ошибка: в бандле отсутствует Info.plist"
    exit 1
fi
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${INFO_PLIST}" 2>/dev/null || true)"
if [[ "${BUNDLE_ID}" != "com.batyaos.ailimits" ]]; then
    echo "Ошибка: неверный CFBundleIdentifier (${BUNDLE_ID:-none})"
    exit 1
fi

echo "▶ Проверка и подпись бандла…"
rm -rf "${STAGING}" "${BACKUP}"
ditto --norsrc "${APP_SRC}" "${STAGING}"
xattr -cr "${STAGING}"
codesign --force --deep --sign - "${STAGING}"
codesign --verify --deep --strict "${STAGING}"

echo "▶ Установка в ${TARGET}…"
pkill -x AILimits 2>/dev/null || true
sleep 0.4

if [[ -d "${TARGET}" ]]; then
    mv "${TARGET}" "${BACKUP}"
    MOVED_BACKUP=1
fi

mv "${STAGING}" "${TARGET}"
INSTALLED_NEW=1
rm -rf "${BACKUP}"

echo "✅ Установлено: ${TARGET} (${TAG})"
open "${TARGET}"
echo "Готово. Приложение в строке меню macOS."
