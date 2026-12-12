#!/usr/bin/env bash
# test-run-all-selection.sh — run-all.sh's --skip-slow and --only-slow. On the real repo it uses --list
# only, never the suite. Fixture repos hold a copy of run-all.sh and their own belts.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RUN_ALL="$ROOT/tests/run-all.sh"
MARK='# run-all: slow'
PASS=0; FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }
expect() { # <label> <want> <got>
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (want '$2', got '$3')"; fi
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# --- fixture repos
fixture() { # <name> — a git repo with a copy of run-all.sh; prints its path
  local d="$tmp/$1"
  mkdir -p "$d/tests/x"
  cp "$RUN_ALL" "$d/tests/run-all.sh"
  git -C "$d" init -q
  printf '%s\n' "$d"
}
belt() { # <repo> <file under tests/x> <exit code> [lines before the body...]
  local d="$1" f="$2" rc="$3"; shift 3
  { echo '#!/usr/bin/env bash'; printf '%s\n' "$@"; echo "echo ran-$f"; echo "exit $rc"; } >"$d/tests/x/$f"
}
runall() { # <repo> <args...> — sets OUT and RC; runs the repo's own copy
  local d="$1"; shift
  OUT="$(cd "$d" && bash tests/run-all.sh "$@" 2>&1)"; RC=$?
}
lacks() { case "$OUT" in *"$2"*) fail "$1" ;; *) pass "$1" ;; esac; }
has() { case "$OUT" in *"$2"*) pass "$1" ;; *) fail "$1 (output: $OUT)" ;; esac; }

# Bad arguments come first. A run-all.sh that ignores flags would run the real suite on the --list calls
# below, and that suite runs this belt again, so stop here when they are not rejected.
# Bad arguments run nothing.
d="$(fixture bad)"
belt "$d" test_fast.sh 0
git -C "$d" add -A
for args in "--bogus" "--skip-slow --only-slow" "--only-slow --skip-slow" "--skip-slow --bogus --list"; do
  # shellcheck disable=SC2086 # the words are meant to split
  runall "$d" $args
  expect "'$args' exits 2" 2 "$RC"
  lacks "  and runs nothing" "ran-test_fast.sh"
done

if [ "$FAIL" -ne 0 ]; then
  echo "run-all.sh does not reject bad arguments; not touching the real repo"
  exit 1
fi

# --- the real repo: exactly these three belts are slow, and the flags split the list with nothing lost
real_slow="$(bash "$RUN_ALL" --only-slow --list | sed "s|^$ROOT/||")"
want_slow="tests/release-docs/test_og_regen.sh
tests/release-docs/test_post_checks.sh
tests/release-docs/test_render_check.sh"
expect "the slow belts are exactly the three docs-tooling belts" "$want_slow" "$(printf '%s\n' "$real_slow" | sort)"

all_sorted="$(bash "$RUN_ALL" --list | sort)"
split_sorted="$( { bash "$RUN_ALL" --skip-slow --list; bash "$RUN_ALL" --only-slow --list; } | sort)"
expect "--skip-slow plus --only-slow is the full list" "$all_sorted" "$split_sorted"
expect "no belt is in both halves" "" "$(printf '%s\n' "$split_sorted" | uniq -d)"
expect "flags in either order give the same list" \
  "$(bash "$RUN_ALL" --list --skip-slow)" "$(bash "$RUN_ALL" --skip-slow --list)"

# A marker on line 6 is not in the first five lines, so the belt is not slow.
d="$(fixture late)"
belt "$d" test_late.sh 1 'a' 'b' 'c' 'd' "$MARK"
git -C "$d" add -A
runall "$d" --only-slow
expect "a marker on line 6 does not make a belt slow: --only-slow finds none" 1 "$RC"
has "  and says nothing ran" "Ran 0 belt script(s)"
runall "$d" --skip-slow
expect "a marker on line 6 does not make a belt slow: --skip-slow still runs it" 1 "$RC"
has "  and it ran" "ran-test_late.sh"

# Only a whole line inside the first five lines counts.
d="$(fixture marker)"
belt "$d" test_line5.sh 0 'a' 'b' 'c' "$MARK"
belt "$d" test_slowish.sh 1 "$MARK""ish"
belt "$d" test_extra.sh 1 "$MARK extra"
belt "$d" test_indented.sh 1 " $MARK"
git -C "$d" add -A
runall "$d" --only-slow
expect "only a marker on line 5 is slow" 0 "$RC"
has "  line 5 ran" "ran-test_line5.sh"
has "  and nothing else is slow" "Ran 1 belt script(s)"

# A belt reading stdin must not swallow the rest of the list.
d="$(fixture stdin)"
belt "$d" test_a_reads.sh 0 'cat >/dev/null'
belt "$d" test_b_fails.sh 1
git -C "$d" add -A
runall "$d"
expect "a belt that reads stdin does not hide the next belt's failure" 1 "$RC"
has "  the next belt ran" "ran-test_b_fails.sh"

# A tracked name with a non-ASCII character is still a belt.
d="$(fixture utf8)"
u="test_$(printf '\303\251').sh"
belt "$d" "$u" 0
git -C "$d" add -A
runall "$d" --list
has "a non-ASCII belt name is listed" "$u"

# --list fails when it finds nothing, and when git fails.
d="$(fixture empty)"
runall "$d" --list
expect "--list with no belts exits 1" 1 "$RC"
mkdir -p "$tmp/nogit/tests"
cp "$RUN_ALL" "$tmp/nogit/tests/run-all.sh"
runall "$tmp/nogit" --list
expect "--list outside a git repository exits 1" 1 "$RC"

# A marker inside the first five lines does.
d="$(fixture early)"
belt "$d" test_slow.sh 1 "$MARK"
belt "$d" test_fast.sh 0
git -C "$d" add -A
runall "$d" --skip-slow
expect "--skip-slow does not run a failing slow belt" 0 "$RC"
lacks "  its output is absent" "ran-test_slow.sh"
has "  the fast belt ran" "ran-test_fast.sh"
runall "$d" --only-slow
expect "--only-slow runs the failing slow belt, so it fails" 1 "$RC"
has "  it ran" "ran-test_slow.sh"
lacks "  the fast belt did not" "ran-test_fast.sh"
runall "$d"
expect "no flag runs both, and the slow one fails" 1 "$RC"
has "  slow ran" "ran-test_slow.sh"
has "  fast ran" "ran-test_fast.sh"
runall "$d" --only-slow --list
expect "--list with a selector lists and exits 0" 0 "$RC"
has "  names the slow belt" "tests/x/test_slow.sh"
lacks "  does not run it" "ran-test_slow.sh"

# No slow belt at all.
d="$(fixture none)"
belt "$d" test_fast.sh 0
git -C "$d" add -A
runall "$d" --only-slow
expect "--only-slow with no slow belt exits 1" 1 "$RC"

echo
echo "run-all selection: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
