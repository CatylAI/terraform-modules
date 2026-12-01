#!/usr/bin/env bash
# Publishes one released module to its read-only registry mirror (ADR-0018): splits it with
# split_module.py, replaces the mirror's main branch contents, and pushes a plain vX.Y.Z tag.
# Publishing a version twice is a no-op: an existing tag is never moved.
#
# Env: MODULE_PATH (modules/<provider>/<name>), MIRROR_REPO, OWNER, SOURCE_SHA, and GH_TOKEN
# (contents: write on the mirror). SOURCE_ROOT is a checkout to split from (default: this one), so
# a backfill can publish a release tag that predates these scripts. MIRROR_REMOTE overrides the
# remote URL, for tests.
set -euo pipefail

: "${MODULE_PATH:?}" "${MIRROR_REPO:?}" "${OWNER:?}" "${SOURCE_SHA:?}"
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
remote="${MIRROR_REMOTE:-https://x-access-token:${GH_TOKEN:?}@github.com/${OWNER}/${MIRROR_REPO}.git}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT # claude-allow-rm-rf: a mktemp dir this script created

src="$(cd "${SOURCE_ROOT:-$repo}" && pwd)"
version="$(cd "$src" && SPLIT_ROOT="$src" python3 "$repo/scripts/split_module.py" "$MODULE_PATH" "$work/tree" "$OWNER")"
tag="v${version}"

git init -q "$work/mirror"
cd "$work/mirror"
git remote add origin "$remote"
if git ls-remote --exit-code --tags origin "refs/tags/${tag}" >/dev/null 2>&1; then
  echo "${MIRROR_REPO} ${tag} is already published; nothing to do"
  exit 0
fi
if git ls-remote --exit-code --heads origin main >/dev/null 2>&1; then
  git fetch -q --depth 1 origin main
  git checkout -q -B main FETCH_HEAD
else
  git checkout -q -b main
fi

# Replace everything but .git with the split tree, so files removed upstream go too.
find . -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} + # claude-allow-rm-rf: the mirror's own checkout
cp -R "$work/tree/." .
git add -A
git -c user.name="terraform-modules release" -c user.email="noreply@users.noreply.github.com" \
  commit -q --allow-empty -m "release ${tag}" -m "From ${OWNER}/terraform-modules ${MODULE_PATH} at ${SOURCE_SHA}."
git -c user.name="terraform-modules release" -c user.email="noreply@users.noreply.github.com" \
  tag -a "${tag}" -m "${MODULE_PATH} ${tag}"
git push -q origin "HEAD:refs/heads/main" "refs/tags/${tag}"
echo "published ${MIRROR_REPO} ${tag}"
