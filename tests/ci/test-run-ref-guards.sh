#!/usr/bin/env bash
# test-run-ref-guards.sh — fixture belt for .github/scripts/run-ref-guards.sh.
# Each case builds its own repo root, so a pass cannot come from the real tree except R1, which
# runs the wrapper on the real repo to prove every listed plugin is reached.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WRAP="${REPO_ROOT}/.github/scripts/run-ref-guards.sh"
PASS=0; FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# root <name> <plugin...> — a repo root whose marketplace lists each plugin as ./<plugin>, each
# with a clean README.
root() {
  local name="$1"; shift
  local dir="$tmp/$name" p entries=""
  mkdir -p "$dir/.claude-plugin"
  for p in "$@"; do
    entries="${entries:+$entries,}{\"name\":\"$p\",\"source\":\"./$p\"}"
    mkdir -p "$dir/$p"
    printf '%s\n' "# $p" "A plugin." > "$dir/$p/README.md"
  done
  printf '{"name":"fixture","plugins":[%s]}\n' "$entries" > "$dir/.claude-plugin/marketplace.json"
}

run() {  # $1 root dir; sets OUT and RC
  OUT="$(bash "$WRAP" "$1" 2>&1)"; RC=$?
}

# R1 real repo: every plugin is checked by both guards and none is broken
run "$REPO_ROOT"
n="$(printf '%s\n' "$OUT" | grep -c 'file(s) scanned')"
if [ "$RC" -eq 0 ] && [ "$n" -eq 10 ] && printf '%s' "$OUT" | grep -F '5 plugin(s) checked, 0 failed' >/dev/null; then
  pass "R1 real repo: 10 guard runs, 5 plugins checked, 0 failed"
else
  fail "R1 real repo should exit 0 with 10 'file(s) scanned' lines and '5 plugin(s) checked, 0 failed' (rc=$RC, scanned=$n, out=$OUT)"
fi

# R2 a broken skill ref in the second plugin is found
root r2 aa bb
printf '%s\n' "See \`run/SKILL.md\`." >> "$tmp/r2/bb/README.md"
run "$tmp/r2"
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -F "BROKEN: bb/README.md -> 'run/SKILL.md'" >/dev/null; then
  pass "R2 second plugin's broken skill ref reported"
else
  fail "R2 should exit 1 naming bb/README.md -> 'run/SKILL.md' (rc=$RC, out=$OUT)"
fi

# R3 the ref-paths guard runs too
root r3 cc
mkdir -p "$tmp/r3/cc/skills/run" "$tmp/r3/cc/references"
printf '%s\n' "# doc" > "$tmp/r3/cc/references/doc.md"
printf '%s\n' "# run" "Read \`references/doc.md\`." > "$tmp/r3/cc/skills/run/SKILL.md"
run "$tmp/r3"
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -F "BROKEN: cc/skills/run/SKILL.md -> 'references/doc.md'" >/dev/null; then
  pass "R3 ref-paths arm reported"
else
  fail "R3 should exit 1 naming cc/skills/run/SKILL.md -> 'references/doc.md' (rc=$RC, out=$OUT)"
fi

# R4 a marketplace with no plugins is a failure, not a pass
mkdir -p "$tmp/r4/.claude-plugin"
printf '%s\n' '{"plugins":[]}' > "$tmp/r4/.claude-plugin/marketplace.json"
run "$tmp/r4"
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -F 'nothing was checked' >/dev/null; then
  pass "R4 empty marketplace fails"
else
  fail "R4 should exit 1 with 'nothing was checked' (rc=$RC, out=$OUT)"
fi

# R5 a missing marketplace is a failure, not a pass
mkdir -p "$tmp/r5"
run "$tmp/r5"
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -F 'nothing was checked' >/dev/null; then
  pass "R5 missing marketplace fails"
else
  fail "R5 should exit 1 with 'nothing was checked' (rc=$RC, out=$OUT)"
fi

# R6 a marketplace that isn't valid JSON: jq's own error shows, so the summary line isn't read as an
# empty marketplace
mkdir -p "$tmp/r6/.claude-plugin"
printf '%s\n' '{"plugins":[{"name":"aa" "source":"./aa"}]}' > "$tmp/r6/.claude-plugin/marketplace.json"
run "$tmp/r6"
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -F 'jq: parse error' >/dev/null && printf '%s' "$OUT" | grep -F 'nothing was checked' >/dev/null; then
  pass "R6 malformed marketplace fails with jq's own error"
else
  fail "R6 should exit 1 with jq's parse error above 'nothing was checked' (rc=$RC, out=$OUT)"
fi

echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
