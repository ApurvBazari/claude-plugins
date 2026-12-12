#!/usr/bin/env bash
# test-check-structure.sh — fixture belt for .github/scripts/check-structure.sh's icon layout.
# The guard reads the marketplace in its working directory, so each case runs it from a repo root
# of its own that holds one plugin. The clean case comes first: every other case is that same
# plugin with one thing broken, and must fail with that one problem named and no other.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GUARD="${REPO_ROOT}/.github/scripts/check-structure.sh"
PASS=0; FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# root <name> — a repo root with one plugin, aa, that passes every check. Sets DIR (the root) and
# META (the plugin's .claude-plugin folder).
root() {
  DIR="$tmp/$1"; META="$DIR/aa/.claude-plugin"
  mkdir -p "$DIR/.claude-plugin" "$META" "$DIR/aa/skills/run"
  printf '%s\n' '{"name":"fixture","plugins":[{"name":"aa","source":"./aa"}]}' > "$DIR/.claude-plugin/marketplace.json"
  printf '%s\n' '{"name":"aa","icon":"./.claude-plugin/icon.png"}' > "$META/plugin.json"
  printf 'png\n' > "$META/icon.png"
  printf 'svg\n' > "$META/icon.svg"
  printf '%s\n' '# aa' > "$DIR/aa/README.md"
  printf '%s\n' '# Run — Do the Thing' > "$DIR/aa/skills/run/SKILL.md"
}

run() { OUT="$(cd "$DIR" && bash "$GUARD" 2>&1)"; RC=$?; }

# broken <label> <FAIL text> — the guard exits 1 and its only FAIL line is this one.
broken() {
  run
  if [ "$RC" -eq 1 ] && [ "$(printf '%s\n' "$OUT" | grep '  FAIL: ')" = "  FAIL: $2" ]; then
    pass "$1"
  else
    fail "$1: should exit 1 with the one line 'FAIL: $2' (rc=$RC, out=$OUT)"
  fi
}

# S1 clean: the manifest, the icon pair and a .DS_Store, which macOS leaves and git ignores
root s1
: > "$META/.DS_Store"
run
if [ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -F 'All plugin structures validated successfully' >/dev/null; then
  pass "S1 a clean plugin with a .DS_Store passes"
else
  fail "S1 a clean plugin with a .DS_Store should exit 0 (rc=$RC, out=$OUT)"
fi

# S2 the manifest's icon field points somewhere else
root s2
printf '%s\n' '{"name":"aa","icon":"./assets/icon.png"}' > "$META/plugin.json"
broken "S2 a wrong icon field" 'plugin.json'"'"'s icon must be "./.claude-plugin/icon.png", not "./assets/icon.png"'

# S3 the PNG is missing
root s3
rm "$META/icon.png"
broken "S3 a missing icon.png" 'Missing .claude-plugin/icon.png (the listing icon and its SVG source sit beside the manifest)'

# S4 the SVG source is missing
root s4
rm "$META/icon.svg"
broken "S4 a missing icon.svg" 'Missing .claude-plugin/icon.svg (the listing icon and its SVG source sit beside the manifest)'

# S5 another file sits beside the manifest
root s5
: > "$META/extra.txt"
broken "S5 a stray file in .claude-plugin/" 'aa/.claude-plugin/extra.txt: .claude-plugin/ holds only plugin.json, icon.png and icon.svg'

# S6 the old assets/ folder is back
root s6
mkdir "$DIR/aa/assets"
broken "S6 an assets/ folder" 'aa/assets/ must not exist (the listing icon pair lives in .claude-plugin/)'

echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
