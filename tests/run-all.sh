#!/usr/bin/env bash
# Run every plugin/tooling test belt. Excludes shared lib.sh helpers. Discovery covers the repo's mixed test naming.
# Usage: run-all.sh [--skip-slow | --only-slow] [--list]   (flags in any order)
#   --list       print the belts it would run, one per line, and run none
#   --skip-slow  leave out the belts marked slow
#   --only-slow  run only the belts marked slow
# A belt is slow when the line `# run-all: slow` is among its first five lines.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"

belts() {
  git -C "$HERE/.." -c core.quotePath=false ls-files -- 'tests/*.sh' \
    | grep -E '/(test_[^/]+|test-[^/]+|[^/]+-smoke)\.sh$' \
    | grep -v '/lib\.sh$' \
    | grep -v '/run\.sh$' \
    | grep -v '/run-all\.sh$' \
    | sed "s|^tests/|$HERE/|"
}

# One awk reads at most five lines and matches a whole line, so no pipe can lose the marker.
is_slow() { awk 'NR > 5 { exit } $0 == "# run-all: slow" { found = 1; exit } END { exit !found }' "$1"; }

# Fails when git does, so a missing repository is not mistaken for an empty suite.
select_belts() {
  local t all
  all="$(belts)" || return 1
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    case "$mode" in
      skip) ! is_slow "$t" || continue ;;
      only) is_slow "$t" || continue ;;
    esac
    printf '%s\n' "$t"
  done <<EOF_BELTS
$all
EOF_BELTS
}

mode=all; list=0
for arg in "$@"; do
  case "$arg" in
    --list) list=1 ;;
    --skip-slow) [ "$mode" != only ] || { echo "run-all.sh: --skip-slow and --only-slow conflict" >&2; exit 2; }; mode=skip ;;
    --only-slow) [ "$mode" != skip ] || { echo "run-all.sh: --skip-slow and --only-slow conflict" >&2; exit 2; }; mode=only ;;
    *) echo "run-all.sh: unknown argument: $arg" >&2; exit 2 ;;
  esac
done

selected="$(select_belts)" || selected=""

# --list must stay above the loop. tests/test_belt_count.sh is itself a belt and counts this list: if
# --list reached the loop, it would run the whole suite, which runs that belt again, without end.
if [ "$list" -eq 1 ]; then
  [ -n "$selected" ] || exit 1
  printf '%s\n' "$selected"
  exit 0
fi

failures=0; ran=0

while IFS= read -r t; do
  [ -n "$t" ] || continue
  ran=$((ran + 1))
  echo "=== ${t#"$HERE"/} ==="
  if ! bash "$t" </dev/null; then
    failures=$((failures + 1))
    echo "  ^ FAILED"
  fi
done <<EOF_RUN
$selected
EOF_RUN

echo
echo "Ran $ran belt script(s); $failures failed."
[ "$ran" -gt 0 ] || { echo "No belts discovered — check the discovery filter"; exit 1; }
[ "$failures" -eq 0 ]
