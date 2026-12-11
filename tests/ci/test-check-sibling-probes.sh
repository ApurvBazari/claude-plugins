#!/usr/bin/env bash
# test-check-sibling-probes.sh — fixture belt for .github/scripts/check-sibling-probes.sh.
# Each case builds its own repo root with a marketplace.json and plugin folders, so a pass cannot
# come from the real tree or from a neighbouring case.
# The fixtures write ${CLAUDE_PLUGIN_ROOT} literally, so single quotes are meant:
# shellcheck disable=SC2016
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GUARD="${REPO_ROOT}/.github/scripts/check-sibling-probes.sh"
PASS=0; FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# root <name> <plugin...> — a repo root whose marketplace lists each plugin as ./<plugin>. Every
# listed folder is created with a clean README and skill; the skill warns against the sibling form
# in prose, which the guard must not mistake for a probe.
root() {
  local name="$1"; shift
  local dir="$tmp/$name" p entries=""
  mkdir -p "$dir/.claude-plugin"
  for p in "$@"; do
    entries="${entries:+$entries,}{\"name\":\"$p\",\"source\":\"./$p\"}"
    mkdir -p "$dir/$p/skills/run"
    printf '%s\n' "# $p" "A plugin." > "$dir/$p/README.md"
    printf '%s\n' "# run" \
      'Never reach a sibling through `${CLAUDE_PLUGIN_ROOT}/../<plugin>`; ask `claude plugin list --json`.' \
      'ls "${CLAUDE_PLUGIN_ROOT}/references"' > "$dir/$p/skills/run/SKILL.md"
  done
  printf '{"name":"fixture","plugins":[%s]}\n' "$entries" > "$dir/.claude-plugin/marketplace.json"
}

run() {  # $1 name; sets OUT and RC
  OUT="$(bash "$GUARD" "$tmp/$1" 2>&1)"; RC=$?
}

PROBE='ls "${CLAUDE_PLUGIN_ROOT}/../other"'

# (a) a sibling probe in a plugin's Markdown fails the guard, and the output names the file
root a alpha beta
printf '%s\n' "$PROBE" >> "$tmp/a/alpha/skills/run/SKILL.md"
run a
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -F "alpha/skills/run/SKILL.md" >/dev/null; then
  pass "sibling probe in alpha/skills/run/SKILL.md rejected and named"
else
  fail "a sibling probe should exit 1 naming alpha/skills/run/SKILL.md (rc=$RC, out=$OUT)"
fi

# (b) the same text in that plugin's CHANGELOG.md is history, and exempt
root b alpha beta
printf '%s\n' "## 1.0.0" "- removed $PROBE" > "$tmp/b/alpha/CHANGELOG.md"
run b
if [ "$RC" -eq 0 ]; then
  pass "the same probe in alpha/CHANGELOG.md is exempt"
else
  fail "a probe in CHANGELOG.md should be exempt (rc=$RC, out=$OUT)"
fi

# (c) a plugin the marketplace lists whose folder is missing fails the guard, naming it
root c alpha beta
rm -rf "$tmp/c/beta"
run c
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -F "./beta" >/dev/null; then
  pass "listed but missing ./beta rejected and named"
else
  fail "a listed plugin whose folder is missing should exit 1 naming ./beta (rc=$RC, out=$OUT)"
fi

# (d) a clean tree passes
root d alpha beta
run d
if [ "$RC" -eq 0 ]; then pass "clean tree accepted"; else fail "a clean tree should pass (rc=$RC, out=$OUT)"; fi

echo "check-sibling-probes: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" -eq 0 ]
