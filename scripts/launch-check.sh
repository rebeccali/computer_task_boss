#!/usr/bin/env bash
# Launch smoke test: starts a copy of the built Task Boss.app, makes sure it is
# still running after a few seconds, then stops it. Exits non-zero if the app
# fails to start (missing dylib, crash on launch, early exit).
#
# The copy gets its own bundle ID (com.taskboss.app.launchcheck), so it runs
# next to an already-running Task Boss without tripping the single-instance
# guard, and uses its own preferences: no launch prompt, scratch task file.
# A second menu bar icon may show for the few seconds it runs.
#
# Usage: scripts/launch-check.sh [path/to/Task Boss.app] [seconds]
#   LAUNCH_CHECK_SECONDS overrides the default wait (5s).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="${1:-${ROOT_DIR}/dist/Task Boss.app}"
WAIT_SECONDS="${2:-${LAUNCH_CHECK_SECONDS:-5}}"
BINARY_NAME="TaskBoss"
CHECK_BUNDLE_ID="com.taskboss.app.launchcheck"

if [[ ! -x "${APP_BUNDLE}/Contents/MacOS/${BINARY_NAME}" ]]; then
    echo "launch-check: FAIL - no executable at ${APP_BUNDLE}/Contents/MacOS/${BINARY_NAME}" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/taskboss-launch-check.XXXXXX")"
LOG_FILE="${WORK_DIR}/launch.log"
CHECK_APP="${WORK_DIR}/Task Boss.app"
EXECUTABLE="${CHECK_APP}/Contents/MacOS/${BINARY_NAME}"
APP_PID=""

cleanup() {
    if [[ -n "${APP_PID}" ]] && kill -0 "${APP_PID}" 2>/dev/null; then
        kill -TERM "${APP_PID}" 2>/dev/null || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            kill -0 "${APP_PID}" 2>/dev/null || break
            sleep 0.2
        done
        kill -KILL "${APP_PID}" 2>/dev/null || true
        wait "${APP_PID}" 2>/dev/null || true
    fi
    defaults delete "${CHECK_BUNDLE_ID}" >/dev/null 2>&1 || true
    rm -rf "${WORK_DIR}"
}
trap cleanup EXIT

cp -R "${APP_BUNDLE}" "${CHECK_APP}"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${CHECK_BUNDLE_ID}" "${CHECK_APP}/Contents/Info.plist"
codesign --force --deep --sign - "${CHECK_APP}" >/dev/null 2>&1

defaults write "${CHECK_BUNDLE_ID}" taskboss.triggerOnAppLaunch -bool false
defaults write "${CHECK_BUNDLE_ID}" taskboss.markdownFilePath -string "${WORK_DIR}/tasks.md"

echo "==> Launch check: starting a copy of ${APP_BUNDLE} for ${WAIT_SECONDS}s..."
"${EXECUTABLE}" >"${LOG_FILE}" 2>&1 &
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
