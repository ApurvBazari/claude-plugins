#!/usr/bin/env bash
# run-ref-guards.sh — run check-skill-refs.sh and check-ref-paths.sh on every plugin the
# marketplace lists, so a plugin cannot sit outside both guards.
# Usage: run-ref-guards.sh [repo-root]   (default: .)
# Each guard prints its own "(N file(s) scanned)" line. Ends with a summary line and exits 1 when
# any plugin failed, or when no plugin was listed (a missing marketplace, a jq failure, or an
# empty list), because a run that checked nothing must not read as a pass. jq's own error is left to
# show, so a missing jq or broken JSON isn't read as an empty marketplace.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${1:-.}"
cd "$ROOT" || { echo "ref-guards: cannot enter $ROOT" >&2; exit 1; }

NOTHING="ref-guards: no plugins listed in .claude-plugin/marketplace.json — nothing was checked"

plugins="$(jq -r '.plugins[].source' .claude-plugin/marketplace.json)" || plugins=""
if [ -z "$plugins" ]; then
  echo "$NOTHING"
  exit 1
fi

checked=0
failed=0
while IFS= read -r src; do
  p="${src#./}"
  [ -n "$p" ] || continue
  checked=$((checked + 1))
  echo "== $p =="
  bad=0
  "$HERE/check-skill-refs.sh" "$p" || bad=1
  "$HERE/check-ref-paths.sh" "$p" || bad=1
  failed=$((failed + bad))
done <<< "$plugins"

if [ "$checked" -eq 0 ]; then
  echo "$NOTHING"
  exit 1
fi

echo "ref-guards: $checked plugin(s) checked, $failed failed"
[ "$failed" -eq 0 ]
