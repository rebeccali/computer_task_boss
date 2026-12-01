#!/usr/bin/env bash
# Non-disruptive deploy, used by CI on the self-hosted Mac.
#
# Launch-checks dist/Task Boss.app, then:
#   - if Task Boss is running, copies the build to
#     ~/Library/Application Support/TaskBoss/PendingUpdate/Task Boss.app.
#     The running app notices within a minute and shows "Update ready" with a
#     Restart button at the bottom of its menu bar dropdown.
#   - if Task Boss isn't running, installs it to /Applications directly.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="${ROOT_DIR}/dist/Task Boss.app"
STAGING_DIR="${HOME}/Library/Application Support/TaskBoss/PendingUpdate"
STAGED_APP="${STAGING_DIR}/Task Boss.app"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    "${ROOT_DIR}/scripts/build-app.sh"
fi

if ! "${ROOT_DIR}/scripts/launch-check.sh" "${APP_BUNDLE}"; then
    echo "==> Launch check failed; nothing was staged or installed." >&2
    exit 1
fi

if ! pgrep -x TaskBoss >/dev/null 2>&1; then
    echo "==> Task Boss isn't running; installing directly."
    SKIP_LAUNCH_CHECK=1 "${ROOT_DIR}/scripts/install.sh"
    exit 0
fi

echo "==> Staging update at ${STAGED_APP}..."
mkdir -p "${STAGING_DIR}"
# Copy beside the final path, then rename, so the app never sees a half-copied bundle.
rm -rf "${STAGING_DIR}/.Task Boss.app.new"
cp -R "${APP_BUNDLE}" "${STAGING_DIR}/.Task Boss.app.new"
rm -rf "${STAGED_APP}"
mv "${STAGING_DIR}/.Task Boss.app.new" "${STAGED_APP}"
echo "==> Staged. Task Boss will show \"Update ready\" in its menu within a minute."
