#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT_DIR}/scripts/common-swift.sh"

APP_NAME="Task Boss"
BINARY_NAME="TaskBoss"
BUNDLE_ID="com.taskboss.app"
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
BUILD_ID="${BUILD_ID:-$(git -C "${ROOT_DIR}" rev-parse HEAD 2>/dev/null || echo dev)}"

DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
FRAMEWORKS_DIR="${CONTENTS_DIR}/Frameworks"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/taskboss-build.XXXXXX")"

cleanup() {
    rm -rf "${STAGE_DIR}"
    cleanup_swift_vfs
}
trap cleanup EXIT

echo "==> Building ${APP_NAME} (${VERSION}) in release configuration..."
cd "${ROOT_DIR}"
setup_swift_flags

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${FRAMEWORKS_DIR}" "${RESOURCES_DIR}"

# Build TaskBossCore dynamic library
swiftc -parse-as-library \
    -target arm64-apple-macosx14.0 \
    -O \
    ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"} \
    -module-name TaskBossCore \
    -emit-module -emit-module-path "${STAGE_DIR}/TaskBossCore.swiftmodule" \
    -emit-library -o "${FRAMEWORKS_DIR}/libTaskBossCore.dylib" \
    -Xlinker -install_name -Xlinker "@rpath/libTaskBossCore.dylib" \
    Sources/TaskBossCore/*.swift

# Build TaskBoss executable linked against bundled TaskBossCore
swiftc -parse-as-library \
    -target arm64-apple-macosx14.0 \
    -O \
    ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"} \
    -I "${STAGE_DIR}" \
    -L "${FRAMEWORKS_DIR}" \
    -lTaskBossCore \
    -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
    Sources/TaskBossApp/*.swift \
    -o "${MACOS_DIR}/${BINARY_NAME}"

chmod +x "${MACOS_DIR}/${BINARY_NAME}"

# Generate native .icns app icon
swiftc \
    -target arm64-apple-macosx14.0 \
    ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"} \
    "${ROOT_DIR}/scripts/generate-icon.swift" \
    -o "${STAGE_DIR}/generate-icon"
"${STAGE_DIR}/generate-icon" "${RESOURCES_DIR}/AppIcon.icns"

# Write Info.plist (LSUIElement=true keeps Task Boss as a clean menu bar app)
cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${BINARY_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>TaskBossBuildID</key>
    <string>${BUILD_ID}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
EOF

plutil -lint "${CONTENTS_DIR}/Info.plist"

echo "==> Codesigning ${APP_BUNDLE} (ad-hoc unless SIGN_IDENTITY is set)..."
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
codesign --force --sign "${SIGN_IDENTITY}" "${FRAMEWORKS_DIR}/libTaskBossCore.dylib"
codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

APP_SIZE="$(du -sh "${APP_BUNDLE}" | awk '{print $1}')"
echo "==> Done! Built ${APP_BUNDLE} (${APP_SIZE})"
