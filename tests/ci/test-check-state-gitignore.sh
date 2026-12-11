#!/usr/bin/env bash
# test-check-state-gitignore.sh — fixture belt for .github/scripts/check-state-gitignore.sh.
# Each case builds its own root, so a pass cannot come from a neighbour's .gitignore.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GUARD="${REPO_ROOT}/.github/scripts/check-state-gitignore.sh"
PASS=0; FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

root() {  # $1 name, remaining args: the .gitignore lines
  local name="$1"; shift
  mkdir -p "$tmp/$name"
  printf '%s\n' "$@" > "$tmp/$name/.gitignore"
}

run() {  # $1 name; sets OUT and RC
  OUT="$(bash "$GUARD" "$tmp/$1" 2>&1)"; RC=$?
}

ALL=(".claude/handoff/" ".claude/walkthrough/" ".claude/lens/" ".claude/private-names.txt")

# (a) all four lines present
root a "${ALL[@]}"
run a
if [ "$RC" -eq 0 ]; then pass "all four lines accepted"; else fail "all four lines should pass (rc=$RC, out=$OUT)"; fi

# (b) one line missing, and the output names it
root b ".claude/handoff/" ".claude/walkthrough/" ".claude/private-names.txt"
run b
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -F ".claude/lens/" >/dev/null; then
  pass "missing .claude/lens/ rejected and named"
else
  fail "missing .claude/lens/ should exit 1 naming it (rc=$RC, out=$OUT)"
fi

# (c) no .gitignore at all
mkdir -p "$tmp/c"
run c
if [ "$RC" -eq 1 ]; then pass "absent .gitignore rejected"; else fail "absent .gitignore should exit 1 (rc=$RC, out=$OUT)"; fi

# (d) the old onboard lines alone do not satisfy the guard
root d ".claude/onboard-snapshot.json" ".claude/onboard-meta.json"
run d
if [ "$RC" -eq 1 ]; then pass "onboard lines alone rejected"; else fail "onboard lines alone should exit 1 (rc=$RC, out=$OUT)"; fi

echo "check-state-gitignore: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" -eq 0 ]
