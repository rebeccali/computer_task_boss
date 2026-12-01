#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="${ROOT_DIR}/dist/Task Boss.app"
TARGET="/Applications/Task Boss.app"
STAGED="/Applications/.Task Boss.app.new"
BACKUP="/Applications/.Task Boss.app.old"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    "${ROOT_DIR}/scripts/build-app.sh"
fi

WAS_RUNNING=0
if pgrep -x TaskBoss >/dev/null 2>&1; then
    WAS_RUNNING=1
fi
pkill -x TaskBoss 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -x TaskBoss >/dev/null 2>&1 || break
    sleep 0.3
done

# Make sure the new build actually launches before it replaces the installed app.
if [[ "${SKIP_LAUNCH_CHECK:-0}" != "1" ]]; then
    if ! "${ROOT_DIR}/scripts/launch-check.sh" "${APP_BUNDLE}"; then
        echo "==> Launch check failed; keeping the currently installed ${TARGET}." >&2
        if [[ "${WAS_RUNNING}" == "1" && -d "${TARGET}" ]]; then
            open "${TARGET}" || true
        fi
        exit 1
    fi
fi

echo "==> Installing Task Boss.app to /Applications..."
rm -rf "${STAGED}" "${BACKUP}"
cp -R "${APP_BUNDLE}" "${STAGED}"
if [[ -d "${TARGET}" ]]; then
    mv "${TARGET}" "${BACKUP}"
fi
mv "${STAGED}" "${TARGET}"
rm -rf "${BACKUP}"
echo "==> Installed to ${TARGET}"
echo "    Launch with: open \"${TARGET}\""
