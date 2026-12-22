#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
AD="$ROOT/lens/skills/engine/references/adapter-dispatch.md"
REG="$ROOT/lens/skills/engine/references/finder-registry.md"
fail(){ echo "FAIL: $1"; exit 1; }
[ -s "$AD" ] || fail "adapter-dispatch.md missing"

# Part 1 — the generic forcing wrapper-prompt (read-only + emit the finding shape).
grep -qi 'findings-only' "$AD" || fail "no findings-only wrapper instruction"
grep -qiE 'review-findings|finding shape' "$AD" || fail "wrapper must force the review-findings finding shape"

# Part 2 — a mapping section per adapter.
for a in silent-failure-hunter type-design-analyzer comment-analyzer pr-test-analyzer feature-dev:code-reviewer security-pass; do
  grep -q "$a" "$AD" || fail "no per-adapter map for $a"
done

# finder-registry references the dispatch doc.
grep -qi 'adapter-dispatch' "$REG" || fail "finder-registry must reference adapter-dispatch.md"

# The two load-bearing semantic clauses most likely to be 'simplified away'.
grep -qiE 'no[^a-z]+info' "$AD" || fail "wrapper must keep the 'no info' severity rule"
grep -qi 'skip pure missing-coverage' "$AD" || fail "pr-test-analyzer must keep its skip-missing-coverage scoping"

echo "PASS: adapter dispatch contract"
