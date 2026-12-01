#!/usr/bin/env bash
# Launch smoke test: starts the built Task Boss.app, makes sure it is still
# running after a few seconds, then stops it. Exits non-zero if the app fails to
# start (missing dylib, crash on launch, early exit), so a broken build never
# replaces the installed app.
#
# Usage: scripts/launch-check.sh [path/to/Task Boss.app] [seconds]
#   LAUNCH_CHECK_SECONDS overrides the default wait (5s).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="${1:-${ROOT_DIR}/dist/Task Boss.app}"
WAIT_SECONDS="${2:-${LAUNCH_CHECK_SECONDS:-5}}"
BINARY_NAME="TaskBoss"
EXECUTABLE="${APP_BUNDLE}/Contents/MacOS/${BINARY_NAME}"

if [[ ! -x "${EXECUTABLE}" ]]; then
    echo "launch-check: FAIL - no executable at ${EXECUTABLE}" >&2
    exit 1
fi

# The app's single-instance guard makes a second copy exit right away, which
# would look like a crash. Require that no other Task Boss is running.
if pgrep -x "${BINARY_NAME}" >/dev/null 2>&1; then
    echo "launch-check: FAIL - another ${BINARY_NAME} is already running; quit it first (install.sh does this)." >&2
    exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/taskboss-launch-check.XXXXXX")"
LOG_FILE="${WORK_DIR}/launch.log"
APP_PID=""

cleanup() {
    if [[ -n "${APP_PID}" ]] && kill -0 "${APP_PID}" 2>/dev/null; then
        kill -TERM "${APP_PID}" 2>/dev/null || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            kill -0 "${APP_PID}" 2>/dev/null || break
            sleep 0.2
        done
        kill -KILL "${APP_PID}" 2>/dev/null || true
    fi
    rm -rf "${WORK_DIR}"
}
trap cleanup EXIT

echo "==> Launch check: starting ${APP_BUNDLE} for ${WAIT_SECONDS}s..."
# Point the task list at a scratch file (NSUserDefaults argument domain; this is
# read-only and never written back) so the check never touches the real one.
"${EXECUTABLE}" -taskboss.markdownFilePath "${WORK_DIR}/tasks.md" >"${LOG_FILE}" 2>&1 &
APP_PID=$!

sleep "${WAIT_SECONDS}"

if ! kill -0 "${APP_PID}" 2>/dev/null; then
    set +e
    wait "${APP_PID}"
    STATUS=$?
    set -e
    APP_PID=""
    echo "launch-check: FAIL - ${BINARY_NAME} exited within ${WAIT_SECONDS}s (status ${STATUS})." >&2
    if [[ -s "${LOG_FILE}" ]]; then
        echo "---- app output ----" >&2
        tail -n 50 "${LOG_FILE}" >&2
        echo "--------------------" >&2
    fi
    exit 1
fi

echo "==> Launch check passed: ${BINARY_NAME} (pid ${APP_PID}) stayed up for ${WAIT_SECONDS}s."
