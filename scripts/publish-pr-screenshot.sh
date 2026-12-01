#!/usr/bin/env bash
# CI only: publishes PR screenshots so they show up on the pull request.
# Commits the PNGs to the `pr-screenshots` branch (never merged, keeps images
# out of main) under pr-<number>/, then adds or updates one PR comment that
# shows them. Needs GH_TOKEN with contents:write and pull-requests:write.
#
# Usage: scripts/publish-pr-screenshot.sh <screenshot-dir>
#   Env: GH_TOKEN, GITHUB_REPOSITORY, PR_NUMBER, HEAD_SHA
set -euo pipefail

SHOT_DIR="$(cd "${1:?screenshot dir}" && pwd)"
BRANCH="pr-screenshots"
SHORT_SHA="${HEAD_SHA:0:7}"
MARKER="<!-- taskboss-pr-screenshot -->"
REMOTE="https://x-access-token:${GH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git"

shopt -s nullglob
shots=("${SHOT_DIR}"/*.png)
if (( ${#shots[@]} == 0 )); then
    echo "publish-pr-screenshot: no screenshots in ${SHOT_DIR}, nothing to publish."
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
cd "${WORK}"
git init -q
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
if git fetch -q --depth 1 "${REMOTE}" "${BRANCH}" 2>/dev/null; then
    git checkout -q -b "${BRANCH}" FETCH_HEAD
else
    git checkout -q --orphan "${BRANCH}"
    printf '# PR screenshots\n\nCaptured by CI for pull request review. Not meant to be merged.\n' > README.md
    git add README.md
fi

DEST="pr-${PR_NUMBER}"
mkdir -p "${DEST}"
images=""
for shot in "${shots[@]}"; do
    name="$(basename "${shot}" .png)-${SHORT_SHA}.png"
    cp "${shot}" "${DEST}/${name}"
    git add "${DEST}/${name}"
    images+="![${name}](https://github.com/${GITHUB_REPOSITORY}/blob/${BRANCH}/${DEST}/${name}?raw=true)"$'\n\n'
done
git commit -q -m "Screenshots for PR #${PR_NUMBER} at ${SHORT_SHA}"
git push -q "${REMOTE}" "HEAD:refs/heads/${BRANCH}"

BODY="${MARKER}
### Screenshot

Task prompt with sample tasks, built from ${HEAD_SHA}. Updated on every push.

${images}"

existing="$(gh api "repos/${GITHUB_REPOSITORY}/issues/${PR_NUMBER}/comments?per_page=100" \
    --jq "[.[] | select(.body | startswith(\"${MARKER}\"))][0].id // empty")"
if [[ -n "${existing}" ]]; then
    gh api -X PATCH "repos/${GITHUB_REPOSITORY}/issues/comments/${existing}" -f body="${BODY}" >/dev/null
else
    gh api "repos/${GITHUB_REPOSITORY}/issues/${PR_NUMBER}/comments" -f body="${BODY}" >/dev/null
fi
echo "==> Published screenshots to PR #${PR_NUMBER}"
