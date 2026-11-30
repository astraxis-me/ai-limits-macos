#!/usr/bin/env bash
# Build dist zip and publish GitHub Release for auto-update + install.sh.
# Usage: ./scripts/release.sh [--draft]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

VERSION="$(tr -d '[:space:]' < VERSION)"
TAG="v${VERSION}"
DRAFT_FLAG=()
for arg in "$@"; do
    case "${arg}" in
        --draft) DRAFT_FLAG+=(--draft) ;;
    esac
done

if ! command -v gh >/dev/null 2>&1; then
    echo "Нужен GitHub CLI: https://cli.github.com/"
    exit 1
fi

echo "▶ Сборка дистрибутива ${TAG}…"
SWIFTPM_SANDBOX_CACHE=1 ./scripts/build-app.sh --dist

ZIP="${ROOT_DIR}/dist/AI-Limits-macOS.zip"
if [[ ! -f "${ZIP}" ]]; then
    echo "Нет архива ${ZIP}"
    exit 1
fi

NOTES="$(mktemp)"
trap 'rm -f "${NOTES}"' EXIT
{
    echo "## AI Limits ${VERSION}"
    echo
    if [[ -f CHANGELOG.md ]]; then
        # Take notes until next ## heading after this version, best-effort.
        awk -v ver="${VERSION}" '
            $0 ~ "^##[ ]*"ver {p=1; next}
            p && /^## / {exit}
            p {print}
        ' CHANGELOG.md
    fi
    echo
    echo "### Установка"
    echo '```bash'
    echo "curl -fsSL https://raw.githubusercontent.com/astraxis-me/ai-limits-macos/main/scripts/install.sh | bash"
    echo '```'
} > "${NOTES}"

echo "▶ Публикация GitHub Release ${TAG}…"
gh release create "${TAG}" "${ZIP}" \
    --title "AI Limits ${VERSION}" \
    --notes-file "${NOTES}" \
    ${DRAFT_FLAG[@]+"${DRAFT_FLAG[@]}"} \
    --verify-tag 2>/dev/null || \
gh release create "${TAG}" "${ZIP}" \
    --title "AI Limits ${VERSION}" \
    --notes-file "${NOTES}" \
    ${DRAFT_FLAG[@]+"${DRAFT_FLAG[@]}"}

echo "✅ Релиз: https://github.com/astraxis-me/ai-limits-macos/releases/tag/${TAG}"
