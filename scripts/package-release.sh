#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${VERSION:-1.0.0}"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/Task Boss.app"
ZIP_PATH="${DIST_DIR}/Task-Boss-${VERSION}-macOS.zip"
DMG_PATH="${DIST_DIR}/Task-Boss-${VERSION}-macOS.dmg"
DMG_STAGE="${DIST_DIR}/dmg-stage"

if [[ ! -f "${APP_BUNDLE}/Contents/Info.plist" || ! -f "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" ]]; then
    VERSION="${VERSION}" "${ROOT_DIR}/scripts/build-app.sh"
fi

echo "==> Creating ZIP archive: ${ZIP_PATH}"
rm -f "${ZIP_PATH}" "${ZIP_PATH}.sha256"
ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"
(cd "${DIST_DIR}" && shasum -a 256 "$(basename "${ZIP_PATH}")" > "$(basename "${ZIP_PATH}").sha256")

echo "==> Creating DMG installer: ${DMG_PATH}"
rm -rf "${DMG_STAGE}" "${DMG_PATH}" "${DMG_PATH}.sha256"
mkdir -p "${DMG_STAGE}"
cp -R "${APP_BUNDLE}" "${DMG_STAGE}/"
ln -s /Applications "${DMG_STAGE}/Applications"

if hdiutil create \
    -volname "Task Boss ${VERSION}" \
    -srcfolder "${DMG_STAGE}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"; then
    (cd "${DIST_DIR}" && shasum -a 256 "$(basename "${DMG_PATH}")" > "$(basename "${DMG_PATH}").sha256")
    echo "==> Created DMG: ${DMG_PATH}"
else
    echo "==> Note: hdiutil skipped (disk-image creation requires a non-sandboxed macOS session)."
    rm -f "${DMG_PATH}" "${DMG_PATH}.sha256"
fi

rm -rf "${DMG_STAGE}"

echo "==> Release artifacts ready:"
ls -lh "${DIST_DIR}"
