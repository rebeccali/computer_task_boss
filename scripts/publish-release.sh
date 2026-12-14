#!/usr/bin/env bash
# Builds Task Boss on this Mac and publishes it as a GitHub Release.
#
# Usage: make release VERSION=0.1.0
#    or: VERSION=0.1.0 ./scripts/publish-release.sh
#
# Runs the tests, builds and launch-checks the app, packages the .zip and .dmg
# (scripts/package-release.sh), tags the current commit vVERSION, pushes the
# tag and creates the release with the files and their SHA-256 checksums.
# Needs the GitHub CLI, signed in: `brew install gh && gh auth login`.
# Versions with a suffix (0.2.0-beta.1) are published as pre-releases.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
VERSION="${VERSION:-}"
TAG="v${VERSION}"

fail() { echo "release: $*" >&2; exit 1; }

[[ "${VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.-]+)?$ ]] \
    || fail "set VERSION to a version like 0.1.0 (got '${VERSION}')"
command -v gh >/dev/null || fail "needs the GitHub CLI: brew install gh && gh auth login"
gh auth status >/dev/null 2>&1 || fail "GitHub CLI isn't signed in: gh auth login"

cd "${ROOT_DIR}"
REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"

echo "==> Checking the working tree matches origin/main..."
git fetch --quiet origin main --tags
[[ -z "$(git status --porcelain)" ]] || fail "working tree has uncommitted changes"
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] \
    || fail "HEAD isn't origin/main; check out main and pull first"
if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null; then
    fail "tag ${TAG} already exists"
fi

echo "==> Running tests..."
./scripts/run-tests.sh

echo "==> Building Task Boss ${VERSION}..."
rm -rf "${DIST_DIR}"
VERSION="${VERSION}" BUILD_ID="$(git rev-parse HEAD)" ./scripts/build-app.sh
codesign --verify --deep --strict "${DIST_DIR}/Task Boss.app"
./scripts/launch-check.sh "${DIST_DIR}/Task Boss.app" 8

echo "==> Packaging..."
VERSION="${VERSION}" ./scripts/package-release.sh

FILES=()
for f in "${DIST_DIR}"/Task-Boss-"${VERSION}"-macOS.{zip,dmg}{,.sha256}; do
    [[ -f "$f" ]] && FILES+=("$f")
done
[[ -f "${DIST_DIR}/Task-Boss-${VERSION}-macOS.zip" ]] || fail "packaging didn't produce a .zip"

echo "==> Tagging ${TAG} and pushing it..."
git tag -a "${TAG}" -m "Task Boss ${VERSION}"
git push origin "${TAG}"

NOTES="$(mktemp "${TMPDIR:-/tmp}/taskboss-notes.XXXXXX")"
trap 'rm -f "${NOTES}"' EXIT
cat > "${NOTES}" <<NOTES
Requires macOS 14 (Sonoma) or later on an Apple silicon Mac.

This build isn't notarized by Apple, so macOS blocks it the first time you open it.
See [Install a prebuilt release](https://github.com/${REPO}#install-a-prebuilt-release) for the one-time steps.
NOTES

PRERELEASE=()
[[ "${VERSION}" == *-* ]] && PRERELEASE=(--prerelease)

echo "==> Creating GitHub Release ${TAG}..."
gh release create "${TAG}" "${FILES[@]}" \
    --repo "${REPO}" \
    --verify-tag \
    --title "Task Boss ${VERSION}" \
    --notes-file "${NOTES}" \
    --generate-notes \
    ${PRERELEASE[@]+"${PRERELEASE[@]}"}

echo "==> Published: https://github.com/${REPO}/releases/tag/${TAG}"
