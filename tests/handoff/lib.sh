#!/usr/bin/env bash
# Shared helpers for handoff bash tests.
# Usage from a test: `. "$(dirname "$0")/lib.sh"`, then the assert_* checks, with `summary` as the last
# line. Each belt makes its own temp folder: `TOP="$(mktemp -d)" || exit 1` before the trap that removes
# it. An empty TOP is never safe. `cd ""` stays in the current folder, so the `TOP="$(cd "$TOP" && pwd -P)"`
# that most belts run next would name the folder the belt started in, and the trap would delete it. In a
# belt without that line, "$TOP/<name>" would be a path at the top of the disk. A helper that makes a folder
# and prints its path, for use in `$(…)`, returns non-zero when it can't, and no caller goes on as if it had
# worked. Most add `|| exit 1`; a helper built on another passes the failure on with `&&`, and expect_fail in
# test_shipped_files.sh counts it as a failed row and moves on to the next case. An `exit` inside `$(…)` would
# only leave the subshell. The other helpers run in the belt's own shell, and a step that fails there fails the
# rows that follow it.

set -uo pipefail

# A fixed identity for the fixture repos. CI runners have no git identity, so without
# this `git commit` fails there, the fixture repo has no commits, and every git-backed
# assertion quietly sees an empty history.
export GIT_AUTHOR_NAME="handoff-test" GIT_AUTHOR_EMAIL="handoff-test@example.invalid"
export GIT_COMMITTER_NAME="handoff-test" GIT_COMMITTER_EMAIL="handoff-test@example.invalid"

PASS_COUNT=0
FAIL_COUNT=0

assert_eq() {
  # Usage: assert_eq <expected> <actual> <label>
  if [[ "$1" == "$2" ]]; then
    PASS_COUNT=$((PASS_COUNT + 1))
    echo "  ok: $3"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1))
    echo "  FAIL: $3"
    echo "       expected: $1"
    echo "       actual:   $2"
  fi
}

assert_file_absent() {
  if [[ ! -e "$1" ]]; then
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: absent $1"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: present (should be absent) $1"
  fi
}

assert_contains() {
  # Usage: assert_contains <needle> <haystack> <label>
  if printf '%s' "$2" | grep -F -- "$1" >/dev/null; then
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: $3"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1))
    echo "  FAIL: $3"
    echo "       needle:   $1"
    echo "       haystack: $(printf '%s' "$2" | head -c 200)..."
  fi
}

assert_not_contains() {
  # Usage: assert_not_contains <needle> <haystack> <label>
  if printf '%s' "$2" | grep -F -- "$1" >/dev/null; then
    FAIL_COUNT=$((FAIL_COUNT + 1))
    echo "  FAIL: $3"
    echo "       should not contain: $1"
  else
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: $3"
  fi
}

summary() {
  echo
  echo "Pass: $PASS_COUNT  Fail: $FAIL_COUNT"
  [[ "$FAIL_COUNT" -gt 0 ]] && exit 1
  exit 0
}

# Print the fenced bash block of handoff/skills/<skill>/SKILL.md whose first line is
# `# handoff:<name>`, with the fence's own indentation removed. Returns 1 and prints to stderr
# unless there is exactly one such block.
# Usage: skill_block <skill> <name>
skill_block() {
  local skill="$1" name="$2" file
  file="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/handoff/skills/$skill/SKILL.md"
  awk -v want="# handoff:$name" '
    function flush() { if (inb && match_ok) { printf "%s", buf; found++ } inb = 0; match_ok = 0; buf = "" }
    !inb && $0 ~ /^[ \t]*```bash[ \t]*$/ { inb = 1; ind = $0; sub(/```.*/, "", ind); first = 1; buf = ""; match_ok = 0; next }
    inb && $0 ~ /^[ \t]*```[ \t]*$/ { flush(); next }
    inb {
      line = $0
      if (substr(line, 1, length(ind)) == ind) line = substr(line, length(ind) + 1)
      if (first) { first = 0; if (line == want) match_ok = 1 }
      buf = buf line "\n"
    }
    END { if (found != 1) { printf "skill_block: %d blocks named %s in %s\n", found + 0, want, FILENAME > "/dev/stderr"; exit 1 } }
  ' "$file"
}

# Run a skill block with `<shell> -c` from <dir>; stdout and stderr together. Returns 1 and runs nothing
# when there is no such folder: an empty <dir> would mean the current one.
# Usage: run_block <shell> <skill> <name> <dir>
run_block() {
  local shell="$1" skill="$2" name="$3" dir="${4:-}" code
  [[ -d "$dir" ]] || { echo "run_block: no such folder: '$dir'" >&2; return 1; }
  code="$(skill_block "$skill" "$name")" || return 1
  (cd "$dir" && "$shell" -c "$code" 2>&1)
}

# Print en_US.UTF-8 or C.UTF-8, in the spelling `locale -a` lists, or C when this machine has neither. In a
# UTF-8 locale, macOS's own sed and tr stop with an error on a byte that is not valid UTF-8, so the rows about
# such bytes have to run in one. Without one they run in C and prove less, so it says so on stderr. Other UTF-8
# locales are not looked for.
utf8_locale() {
  local l
  l="$(locale -a 2>/dev/null | grep -iE '^(en_US|C)\.utf-?8$' | head -1)"
  [[ -n "$l" ]] || echo "  skip: neither en_US.UTF-8 nor C.UTF-8 is here, so the rows about bytes that are not valid UTF-8 run in C" >&2
  echo "${l:-C}"
}

# Make <folder> with a `readlink` that has no -f, like macOS before 12.3. Put it first on PATH.
# Usage: old_readlink <folder>
old_readlink() {
  mkdir -p "$1" && cat > "$1/readlink" <<'STUB' && chmod +x "$1/readlink"
#!/bin/sh
if [ "$1" = -f ]; then echo 'readlink: illegal option -- f' >&2; exit 1; fi
PATH=/usr/bin:/bin exec readlink "$@"
STUB
}

# Make <folder> with a `readlink` that prints /a<byte FF>b for any arguments. That name is not valid UTF-8, and
# macOS can't make such a folder, so a real link can't lead to one there. It is a place that doesn't exist and
# isn't where any link leads, so the blocks show no destination for it. Put it first on PATH.
# Usage: bad_byte_readlink <folder>
bad_byte_readlink() {
  mkdir -p "$1" && cat > "$1/readlink" <<'STUB' && chmod +x "$1/readlink"
#!/bin/sh
printf '/a\377b\n'
STUB
}

# Shells every block belt loops over: bash, and zsh, the default shell on macOS. Without zsh the blocks run in
# bash only, and it says so on stderr. In CI (where CI is set) zsh is listed all the same, so its rows fail there
# instead of going missing.
block_shells() {
  echo bash
  if command -v zsh >/dev/null 2>&1 || [[ -n "${CI:-}" ]]; then
    echo zsh
  else
    echo "  skip: zsh is not installed, so the blocks run in bash only" >&2
  fi
  return 0
}

# Print everything in <dir>: each file with its checksum, each link as `ls -ld` prints it (with its target),
# each folder. Equal output before and after a run means the run added, removed or changed no file, link or
# folder. For files and folders, a change of mode or time alone does not show. For a link it does, as `ls -ld`
# prints its mode and its time to the minute.
# Usage: tree_state <dir>
tree_state() {
  (cd "$1" && { find . -type f -exec cksum {} +; find . -type l -exec ls -ld {} +; find . -type d; } | LC_ALL=C sort)
}
