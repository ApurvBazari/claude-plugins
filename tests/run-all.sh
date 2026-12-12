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
  git -C "$HERE/.." ls-files -- 'tests/*.sh' \
    | grep -E '/(test_[^/]+|test-[^/]+|[^/]+-smoke)\.sh$' \
    | grep -v '/lib\.sh$' \
    | grep -v '/run\.sh$' \
    | grep -v '/run-all\.sh$' \
    | sed "s|^tests/|$HERE/|"
}

is_slow() { sed -n '1,5p' "$1" | grep -qx '# run-all: slow'; }

select_belts() {
  local t
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    case "$mode" in
      skip) ! is_slow "$t" || continue ;;
      only) is_slow "$t" || continue ;;
    esac
    printf '%s\n' "$t"
  done < <(belts)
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

# --list must stay above the loop. tests/test_belt_count.sh is itself a belt and counts this list: if
# --list reached the loop, it would run the whole suite, which runs that belt again, without end.
if [ "$list" -eq 1 ]; then
  select_belts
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
done < <(select_belts)

echo
echo "Ran $ran belt script(s); $failures failed."
[ "$ran" -gt 0 ] || { echo "No belts discovered — check the discovery filter"; exit 1; }
[ "$failures" -eq 0 ]
