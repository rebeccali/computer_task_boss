#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="${ROOT_DIR}/dist/Task Boss.app"
TARGET="/Applications/Task Boss.app"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    "${ROOT_DIR}/scripts/build-app.sh"
fi

echo "==> Installing Task Boss.app to /Applications..."
pkill -x TaskBoss 2>/dev/null || true
rm -rf "${TARGET}"
cp -R "${APP_BUNDLE}" "${TARGET}"
echo "==> Installed to ${TARGET}"
echo "    Launch with: open \"${TARGET}\""
