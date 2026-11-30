#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

TARGET_MODE="install"
for arg in "$@"; do
    case "${arg}" in
        --dist) TARGET_MODE="dist" ;;
        --install) TARGET_MODE="install" ;;
        *)
            echo "Использование: $0 [--install | --dist]"
            exit 1
            ;;
    esac
done

VERSION="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
if [[ -z "${VERSION}" ]]; then
    echo "Ошибка: пустой файл VERSION"
    exit 1
fi
# Build number = digits only from version + date stamp for uniqueness
BUILD_NUMBER="$(echo "${VERSION}" | tr -cd '0-9')"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

if [[ -z "${SDKROOT:-}" ]] && [[ ! -d "/Applications/Xcode.app" ]]; then
    if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
        export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    fi
fi

EXTRA_SWIFT_FLAGS=()
if [[ -n "${SWIFTPM_SANDBOX_CACHE:-}" ]]; then
    EXTRA_SWIFT_FLAGS+=(--disable-sandbox --cache-path /tmp/swiftpm-cache --config-path /tmp/swiftpm-config --security-path /tmp/swiftpm-security)
fi

echo "▶ Сборка release-бинарника AI Limits ${VERSION} (build ${BUILD_NUMBER})..."
swift build -c release ${EXTRA_SWIFT_FLAGS[@]+"${EXTRA_SWIFT_FLAGS[@]}"}

BIN_PATH="$(swift build -c release ${EXTRA_SWIFT_FLAGS[@]+"${EXTRA_SWIFT_FLAGS[@]}"} --show-bin-path)/AILimits"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Ошибка: бинарник не найден по пути ${BIN_PATH}"
    exit 1
fi

STAGE_DIR="$(mktemp -d /tmp/ai-limits-build.XXXXXX)"
trap 'rm -rf "${STAGE_DIR}"' EXIT

APP_NAME="AI Limits.app"
STAGE_APP="${STAGE_DIR}/${APP_NAME}"
CONTENTS_DIR="${STAGE_APP}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/AILimits"
chmod +x "${MACOS_DIR}/AILimits"

# Copy brand logos into app Resources (avoid Bundle.module crash inside .app).
LOGO_SRC="${ROOT_DIR}/Sources/AILimits/Resources/Logos"
if [[ -d "${LOGO_SRC}" ]]; then
    cp -f "${LOGO_SRC}"/logo-*.png "${RESOURCES_DIR}/" 2>/dev/null || true
    echo "▶ Логотипы: $(ls "${RESOURCES_DIR}"/logo-*.png 2>/dev/null | wc -l | tr -d ' ') файлов"
fi
# Also keep SPM bundle next to binary as a fallback.
BIN_DIR="$(dirname "${BIN_PATH}")"
shopt -s nullglob
for bundle in "${BIN_DIR}"/*.bundle; do
    cp -R "${bundle}" "${MACOS_DIR}/"
done
shopt -u nullglob

echo "▶ Генерация иконки AppIcon.icns..."
swift "${SCRIPT_DIR}/generate-icon.swift" "${RESOURCES_DIR}/AppIcon.icns"

cat > "${CONTENTS_DIR}/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ru</string>
    <key>CFBundleExecutable</key>
    <string>AILimits</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.batyaos.ailimits</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>AI Limits</string>
    <key>CFBundleDisplayName</key>
    <string>AI Limits</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>AILimitsUpdateGitHubOwner</key>
    <string>astraxis-me</string>
    <key>AILimitsUpdateGitHubRepo</key>
    <string>ai-limits-macos</string>
</dict>
</plist>
EOF

echo "▶ Очистка расширенных атрибутов и ad-hoc подпись приложения..."
xattr -cr "${STAGE_APP}"
codesign --force --deep --sign - "${STAGE_APP}"
codesign --verify --deep --strict "${STAGE_APP}"

if [[ "${TARGET_MODE}" == "dist" ]]; then
    DIST_DIR="${ROOT_DIR}/dist"
    APP_DIR="${DIST_DIR}/${APP_NAME}"
    ZIP_PATH="${DIST_DIR}/AI-Limits-macOS.zip"
    mkdir -p "${DIST_DIR}"
    rm -rf "${APP_DIR}" "${ZIP_PATH}"
    ditto --norsrc "${STAGE_APP}" "${APP_DIR}"
    # Zip keeps .app bundle intact for GitHub Releases + in-app updater.
    ditto -c -k --sequesterRsrc --keepParent "${APP_DIR}" "${ZIP_PATH}"
    echo "✅ Готово: ${APP_DIR}"
    echo "✅ Архив:  ${ZIP_PATH}"
else
    APP_DIR="/Applications/${APP_NAME}"
    pkill -x AILimits 2>/dev/null || true
    rm -rf "${APP_DIR}"
    ditto --norsrc "${STAGE_APP}" "${APP_DIR}"
    xattr -cr "${APP_DIR}"
    codesign --force --deep --sign - "${APP_DIR}"
    codesign --verify --deep --strict "${APP_DIR}"
    echo "✅ Установлено: ${APP_DIR} (v${VERSION})"
fi
