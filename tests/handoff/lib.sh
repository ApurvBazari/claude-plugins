#!/usr/bin/env bash
# Shared helpers for handoff bash tests.
# Usage from a test: `. "$(dirname "$0")/lib.sh"` then `setup_fake_project`.

set -uo pipefail

# A fixed identity for the fixture repos. CI runners have no git identity, so without
# this `git commit` fails there, the fixture repo has no commits, and every git-backed
# assertion quietly sees an empty history.
export GIT_AUTHOR_NAME="handoff-test" GIT_AUTHOR_EMAIL="handoff-test@example.invalid"
export GIT_COMMITTER_NAME="handoff-test" GIT_COMMITTER_EMAIL="handoff-test@example.invalid"

FIXTURE_ROOT=""
PASS_COUNT=0
FAIL_COUNT=0

setup_fake_project() {
  FIXTURE_ROOT="$(mktemp -d 2>/dev/null || mktemp -d -t handoff-test)"
  mkdir -p "$FIXTURE_ROOT/.claude/handoff/archive"
  # Initialize a git repo so the hook's git probes do not crash.
  (cd "$FIXTURE_ROOT" && git init -q && git commit -q --allow-empty -m "init")
  echo "$FIXTURE_ROOT"
}

cleanup() {
  [[ -n "$FIXTURE_ROOT" && -d "$FIXTURE_ROOT" ]] && rm -rf "$FIXTURE_ROOT"
  FIXTURE_ROOT=""
}

write_active_handoff() {
  # Usage: write_active_handoff <iso8601> <sha> <branch> <cwd> [<deferred-at>]
  local saved_at="$1" sha="$2" branch="$3" cwd="$4" deferred="${5:-}"
  {
    echo "---"
    echo "saved-at: $saved_at"
    echo "saved-at-sha: $sha"
    echo "saved-at-branch: $branch"
    echo "saved-from-cwd: $cwd"
    [[ -n "$deferred" ]] && echo "deferred-at: $deferred"
    echo "---"
    echo "Test directive body."
  } > "$FIXTURE_ROOT/.claude/handoff/active.md"
}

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

assert_file_exists() {
  if [[ -f "$1" ]]; then
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: exists $1"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: missing $1"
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

# Run the SessionStart hook the way Claude Code does: from the project directory,
# with the hook's stdin JSON. The hook reads nothing but relative paths.
# Usage: run_hook_in <project-root>
run_hook_in() {
  local root="$1"
  local hook
  hook="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/handoff/hooks/session-start.sh"
  (cd "$root" && printf '{"cwd":"%s"}' "$root" | bash "$hook" 2>/dev/null)
}

# Run compute-progress.sh for <root> and print one signal from the file it writes,
# <root>/.claude/handoff/progress.txt: everything after the first `=` on that key's line.
# Any old file is removed first, so a run that writes nothing reads back as empty.
# The value is only printed, never run, which is how the skills read it.
# Usage: progress_value <project-root> <key>
progress_value() {
  local root="$1" key="$2" script
  script="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/handoff/scripts/compute-progress.sh"
  rm -f "$root/.claude/handoff/progress.txt"
  bash "$script" "$root" >/dev/null
  sed -n "s/^${key}=//p" "$root/.claude/handoff/progress.txt" 2>/dev/null | head -1
}

# Set the snooze marker's mtime <seconds> from now (negative = in the past).
# Usage: set_snooze_marker <project-root> <seconds-offset>
set_snooze_marker() {
  local root="$1" off="$2" when
  when="$(date -u -d "@$(( $(date +%s) + off ))" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
          || date -u -r "$(( $(date +%s) + off ))" +%Y-%m-%dT%H:%M:%SZ)"
  touch -d "$when" "$root/.claude/handoff/snooze-until"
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

# Run a skill block with `<shell> -c` from <dir>; stdout and stderr together.
# Usage: run_block <shell> <skill> <name> <dir>
run_block() {
  local shell="$1" skill="$2" name="$3" dir="$4" code
  code="$(skill_block "$skill" "$name")" || return 1
  (cd "$dir" && "$shell" -c "$code" 2>&1)
}

# Shells every block belt loops over: bash always, zsh when installed.
block_shells() {
  echo bash
  command -v zsh >/dev/null 2>&1 && echo zsh
  return 0
}
