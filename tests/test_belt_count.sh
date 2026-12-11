#!/usr/bin/env bash
# test_belt_count.sh — tests/README.md states the suite's size, and that number is derived here, not
# trusted. tests/run-all.sh finds belts with `git ls-files`, so a new belt that is not staged is
# invisible to the runner. A hand-written count goes stale the moment a belt is added or removed, and
# an unstaged belt is exactly what a stale count would hide. So the count below uses run-all's own
# discovery filter, copied as-is, and a commit that adds or removes a belt must update the count in
# tests/README.md in the same commit.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
README="$ROOT/tests/README.md"
fail() { echo "FAIL: $*"; exit 1; }

# The filter of tests/run-all.sh, verbatim; only the final count differs.
BELT_COUNT="$(git -C "$ROOT" ls-files -- 'tests/*.sh' \
  | grep -E '/(test_[^/]+|test-[^/]+|[^/]+-smoke)\.sh$' \
  | grep -v '/lib\.sh$' \
  | grep -v '/run\.sh$' \
  | grep -v '/run-all\.sh$' \
  | grep -c . || true)"
[ "$BELT_COUNT" -gt 0 ] || fail "no belts were discovered — the count derivation is broken"
grep -F "**$BELT_COUNT** belts" "$README" >/dev/null 2>&1 \
  || fail "tests/README.md must state the derived suite size (**$BELT_COUNT** belts) — a hand-written count goes stale, and an unstaged belt the runner cannot see is what that number would otherwise hide"

echo "PASS: tests/README.md states the suite's $BELT_COUNT belts"
