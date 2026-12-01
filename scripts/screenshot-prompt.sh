#!/usr/bin/env bash
# Takes a screenshot of the full-screen task prompt for pull requests.
# Runs a copy of the built app under its own bundle ID with a sample task file
# (some open, some checked off), lets the prompt appear, and captures the screen.
#
# Usage: scripts/screenshot-prompt.sh [path/to/Task Boss.app] [output.png]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="${1:-${ROOT_DIR}/dist/Task Boss.app}"
OUTPUT="${2:-${ROOT_DIR}/dist/screenshots/task-prompt.png}"
BINARY_NAME="TaskBoss"
SHOT_BUNDLE_ID="com.taskboss.app.screenshot"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/taskboss-screenshot.XXXXXX")"
SHOT_APP="${WORK_DIR}/Task Boss.app"
APP_PID=""

cleanup() {
    if [[ -n "${APP_PID}" ]] && kill -0 "${APP_PID}" 2>/dev/null; then
        kill -TERM "${APP_PID}" 2>/dev/null || true
        sleep 1
        kill -KILL "${APP_PID}" 2>/dev/null || true
    fi
    defaults delete "${SHOT_BUNDLE_ID}" >/dev/null 2>&1 || true
    rm -rf "${WORK_DIR}"
}
trap cleanup EXIT

cat > "${WORK_DIR}/tasks.md" <<'MD'
# Tasks

- [ ] Reply to the design review thread
- [ ] Write the quarterly update
- [ ] Book dentist appointment
- [x] Pay the electricity bill
- [x] Water the plants
MD

# Sample Obsidian weekly note, so the first prompt of the day shows the weekly-note sidebar.
mkdir -p "${WORK_DIR}/vault"
cat > "${WORK_DIR}/vault/2026-11-30.md" <<'MD'
# Week
> [!NOTE]
> Goals this Week:
> - [ ] Draft the quarterly planning doc
## Work
- [ ] Review the onboarding checklist
- [ ] Prepare slides for Thursday 📅 2026-12-03
	- [ ] Collect last quarter's numbers
## Home
- [ ] Order a new bike light
- [ ] Call the plumber
## Reading
- [ ] Finish chapter 4
MD

cp -R "${APP_BUNDLE}" "${SHOT_APP}"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${SHOT_BUNDLE_ID}" "${SHOT_APP}/Contents/Info.plist"
codesign --force --deep --sign - "${SHOT_APP}" >/dev/null 2>&1

defaults write "${SHOT_BUNDLE_ID}" taskboss.triggerOnAppLaunch -bool true
defaults write "${SHOT_BUNDLE_ID}" taskboss.autoClearTasksDaily -bool false
defaults write "${SHOT_BUNDLE_ID}" taskboss.markdownFilePath -string "${WORK_DIR}/tasks.md"
defaults write "${SHOT_BUNDLE_ID}" taskboss.weeklyNotePathTemplate -string "${WORK_DIR}/vault/2026-11-30.md"

"${SHOT_APP}/Contents/MacOS/${BINARY_NAME}" >"${WORK_DIR}/app.log" 2>&1 &
APP_PID=$!
sleep 6

if ! kill -0 "${APP_PID}" 2>/dev/null; then
    echo "screenshot-prompt: app exited early" >&2
    cat "${WORK_DIR}/app.log" >&2 || true
    exit 1
fi

mkdir -p "$(dirname "${OUTPUT}")"
screencapture -x "${OUTPUT}"
echo "==> Saved ${OUTPUT}"
