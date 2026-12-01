#!/usr/bin/env bash
# Installs dist/Task Boss.app to /Applications right away (quits the running app).
# For a non-disruptive install that waits for you to click Restart, use stage-update.sh.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="${ROOT_DIR}/dist/Task Boss.app"
TARGET="/Applications/Task Boss.app"
STAGED="/Applications/.Task Boss.app.new"
BACKUP="/Applications/.Task Boss.app.old"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    "${ROOT_DIR}/scripts/build-app.sh"
fi

# Make sure the new build actually launches before it replaces the installed app.
if [[ "${SKIP_LAUNCH_CHECK:-0}" != "1" ]]; then
    if ! "${ROOT_DIR}/scripts/launch-check.sh" "${APP_BUNDLE}"; then
        echo "==> Launch check failed; keeping the currently installed ${TARGET}." >&2
        exit 1
    fi
fi

pkill -x TaskBoss 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -x TaskBoss >/dev/null 2>&1 || break
    sleep 0.3
done

echo "==> Installing Task Boss.app to /Applications..."
rm -rf "${STAGED}" "${BACKUP}"
cp -R "${APP_BUNDLE}" "${STAGED}"
if [[ -d "${TARGET}" ]]; then
    mv "${TARGET}" "${BACKUP}"
fi
mv "${STAGED}" "${TARGET}"
rm -rf "${BACKUP}"
# Anything staged for the Restart prompt is now older than what's installed.
rm -rf "${HOME}/Library/Application Support/TaskBoss/PendingUpdate"
echo "==> Installed to ${TARGET}"
echo "    Launch with: open \"${TARGET}\""
