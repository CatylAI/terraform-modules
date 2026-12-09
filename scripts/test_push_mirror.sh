#!/usr/bin/env bash
# Tests scripts/push_mirror.sh against a local bare repository standing in for the mirror, so no
# case needs the network or a token. Uses the released gcp/gcs-bucket module.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT # claude-allow-rm-rf: a mktemp dir this script created

# The script commits and tags. Turn signing off for this process, so a developer's signing setup
# (an SSH agent that may be locked) cannot fail a test that never pushes anywhere real.
export GIT_CONFIG_COUNT=2
export GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false
export GIT_CONFIG_KEY_1=tag.gpgsign GIT_CONFIG_VALUE_1=false

failures=0
fail() { echo "FAIL: $*"; failures=$((failures + 1)); }
pass() { echo "ok    $*"; }

module="modules/gcp/gcs-bucket"
version="$(python3 -c "import json;print(json.load(open('$repo/.release-please-manifest.json'))['$module'])")"
bare="$work/mirror.git"
git init -q --bare "$bare"

run() {
  MODULE_PATH="$module" MIRROR_REPO=terraform-google-gcs-bucket OWNER=acme SOURCE_SHA=0123abc \
    MIRROR_REMOTE="$bare" bash "$repo/scripts/push_mirror.sh"
}

out="$(run)"
if git --git-dir="$bare" rev-parse -q --verify "refs/tags/v${version}" >/dev/null; then
  pass "first publish pushes tag v${version}"
else
  fail "first publish did not push tag v${version}: $out"
fi
if git --git-dir="$bare" cat-file -e "main:modules/context/main.tf" 2>/dev/null &&
  git --git-dir="$bare" show main:main.tf | grep -q 'source = "./modules/context"'; then
  pass "main holds the split tree with vendored context"
else
  fail "main does not hold the split tree"
fi
if git --git-dir="$bare" cat-file -e "main:.context-digest" 2>/dev/null; then
  fail ".context-digest reached the mirror"
else
  pass ".context-digest stays out of the mirror"
fi

before="$(git --git-dir="$bare" rev-parse main)"
out="$(run)"
if [[ "$(git --git-dir="$bare" rev-parse main)" == "$before" && "$out" == *"already published"* ]]; then
  pass "publishing the same version twice is a no-op"
else
  fail "second publish changed the mirror: $out"
fi

if MODULE_PATH="modules/_internal/context" MIRROR_REPO=x OWNER=acme SOURCE_SHA=0123abc \
  MIRROR_REMOTE="$bare" bash "$repo/scripts/push_mirror.sh" >/dev/null 2>&1; then
  fail "a path that is not a module was published"
else
  pass "a path that is not a module fails"
fi

# A backfill splits an older release tag with today's scripts: SOURCE_ROOT points at that checkout.
old="$work/old-release"
git -C "$repo" worktree add -q --detach "$old" HEAD
rm -rf "$old/scripts" # claude-allow-rm-rf: a worktree this script created; the tag predates the scripts
bare2="$work/mirror2.git"
git init -q --bare "$bare2"
out="$(MODULE_PATH="$module" MIRROR_REPO=terraform-google-gcs-bucket OWNER=acme SOURCE_SHA=0123abc \
  SOURCE_ROOT="$old" MIRROR_REMOTE="$bare2" bash "$repo/scripts/push_mirror.sh")"
git -C "$repo" worktree remove --force "$old"
if git --git-dir="$bare2" rev-parse -q --verify "refs/tags/v${version}" >/dev/null &&
  git --git-dir="$bare2" cat-file -e "main:modules/context/main.tf" 2>/dev/null; then
  pass "SOURCE_ROOT publishes from a checkout without the scripts"
else
  fail "SOURCE_ROOT publish failed: $out"
fi

if ((failures)); then
  echo "push_mirror tests: ${failures} failed"
  exit 1
fi
echo "push_mirror tests: ok"
