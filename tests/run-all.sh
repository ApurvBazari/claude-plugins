#!/usr/bin/env bash
# Run every plugin/tooling test belt. Excludes shared lib.sh helpers. Discovery covers the repo's mixed test naming.
# Usage: run-all.sh [--list]   (--list prints the belts it would run, one per line, and runs none)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"

belts() {
  git -C "$HERE/.." ls-files -- 'tests/*.sh' \
    | grep -E '/(test_[^/]+|test-[^/]+|[^/]+-smoke)\.sh$' \
    | grep -v '/lib\.sh$' \
    | grep -v '/run\.sh$' \
    | grep -v '/run-all\.sh$' \
    | sed "s|^tests/|$HERE/|"
}

# --list must stay above the loop. tests/test_belt_count.sh is itself a belt and counts this list: if
# --list reached the loop, it would run the whole suite, which runs that belt again, without end.
if [ "${1:-}" = "--list" ]; then
  belts
  exit
fi

failures=0; ran=0

while IFS= read -r t; do
  [ -n "$t" ] || continue
  ran=$((ran + 1))
  echo "=== ${t#"$HERE"/} ==="
  if ! bash "$t"; then
    failures=$((failures + 1))
    echo "  ^ FAILED"
  fi
done < <(belts)

echo
echo "Ran $ran belt script(s); $failures failed."
[ "$ran" -gt 0 ] || { echo "No belts discovered — check the discovery filter"; exit 1; }
[ "$failures" -eq 0 ]
