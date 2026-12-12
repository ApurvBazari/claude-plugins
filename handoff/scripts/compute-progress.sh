#!/usr/bin/env bash
# compute-progress.sh — compute progress signals for the pickup and check skills.
#
# Usage: compute-progress.sh <project-root>
#
# Reads frontmatter from <project-root>/.claude/handoff/active.md, optional
# overrides from .claude/handoff/settings.md, and the snooze marker
# .claude/handoff/snooze-until. Writes one raw `key=value` line per signal to
# <project-root>/.claude/handoff/progress.txt, which the skills show with `cat`
# and remove in the same command. Prints nothing on success.
#
# A value that can't be worked out is written as "unknown", except cwd_match
# (`mismatch`, so pickup asks) and progress_tags (`none`); that never fails the run.
# Exits 0 once the file is written. Exits 1 when the file can't be written, or when
# `.claude` or `.claude/handoff` is a symlink (it refuses to write through one): the
# same lines are then printed on stdout, and one line on stderr says why.

set -uo pipefail

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/handoff-lib.sh"

PROJECT_ROOT="${1:-$(pwd)}"
ACTIVE_FILE="$PROJECT_ROOT/.claude/handoff/active.md"
SETTINGS_FILE="$PROJECT_ROOT/.claude/handoff/settings.md"
SNOOZE_FILE="$PROJECT_ROOT/.claude/handoff/snooze-until"
ARCHIVE_DIR="$PROJECT_ROOT/.claude/handoff/archive"

saved_at="$(hf_get_fm_value "$ACTIVE_FILE" 'saved-at')"
saved_at_sha="$(hf_get_fm_value "$ACTIVE_FILE" 'saved-at-sha')"
# The file may come from someone else (a handoff committed to the repo). Accept only a
# 7–40 character hex object name before it reaches git: a value such as `--output=<path>`
# would otherwise be parsed as a git option rather than a revision.
[[ "$saved_at_sha" =~ ^[0-9a-fA-F]{7,40}$ ]] || saved_at_sha="unknown"
saved_at_branch="$(hf_get_fm_value "$ACTIVE_FILE" 'saved-at-branch')"
saved_from_cwd="$(hf_get_fm_value "$ACTIVE_FILE" 'saved-from-cwd')"

# Thresholds: whole numbers (leading zeros ignored), capped; anything else falls back to the default.
stale_commit_threshold="$(hf_int_setting "$(hf_get_fm_value "$SETTINGS_FILE" 'stale-commit-threshold')" 3 999999)"
stale_day_threshold="$(hf_int_setting "$(hf_get_fm_value "$SETTINGS_FILE" 'stale-day-threshold')" 90 999999)"

now_epoch="$(date +%s)"
days_old="unknown"
stale="unknown"
if [[ -n "$saved_at" ]]; then
  saved_epoch="$(hf_iso_to_epoch "$saved_at")"
  if [[ "$saved_epoch" -gt 0 ]]; then
    days_old=$(( (now_epoch - saved_epoch) / 86400 ))
    if [[ "$days_old" -ge "$stale_day_threshold" ]]; then stale="yes"; else stale="no"; fi
  fi
fi

# Every git call goes through repo_git, which runs in the project's own repository: the
# first folder, from the project root up, that has a `.git` entry. Never let git look for
# the repository by itself, and never start it in another folder. A clone can hold a
# folder laid out as a bare repository (a project subfolder, or the state folder), and git
# started there takes it for the repository: it obeys that folder's config, which can name
# programs to run through more than one setting, and follows its refs, which can be links
# that never end. git never checks out a path named `.git`, so a clone can't plant that.
#
# Two settings keep the check to what is already on this machine, in the project's own
# repository too: GIT_NO_LAZY_FETCH, because in a partial clone git fetches an object it
# doesn't have, and a saved-at-sha can name one; and core.fsmonitor=false, because listing
# files doesn't need the monitor program a repository may set.
export GIT_NO_LAZY_FETCH=1
real_root="$(cd -P -- "$PROJECT_ROOT" >/dev/null 2>&1 && pwd -P)"
top="${real_root%/}"
while [[ -n "$top" && ! -e "$top/.git" ]]; do top="${top%/*}"; done
repo_git() { [[ -n "$top" ]] && git -c core.fsmonitor=false -C "$top" "$@" 2>/dev/null; }

current_branch="$(repo_git branch --show-current)"
[[ -z "$current_branch" ]] && current_branch="unknown"

branch_changed="unknown"
if [[ -n "$saved_at_branch" && "$saved_at_branch" != "unknown" && "$current_branch" != "unknown" ]]; then
  if [[ "$saved_at_branch" == "$current_branch" ]]; then branch_changed="no"; else branch_changed="yes"; fi
fi

commits_past="unknown"
if [[ -n "$saved_at_sha" && "$saved_at_sha" != "unknown" ]]; then
  count="$(repo_git rev-list --count "${saved_at_sha}..HEAD")"
  [[ -n "$count" ]] && commits_past="$count"
fi

progress_tags="none"
tags=()
if [[ "$commits_past" =~ ^[0-9]+$ ]] && [[ "$commits_past" -ge "$stale_commit_threshold" ]]; then
  tags+=("progress-made")
fi
[[ "$branch_changed" == "yes" ]] && tags+=("branch-changed")
if [[ "${#tags[@]}" -gt 0 ]]; then progress_tags="$(IFS=','; echo "${tags[*]}")"; fi

cwd_match="mismatch"
[[ -n "$saved_from_cwd" && "$saved_from_cwd" == "$(pwd)" ]] && cwd_match="match"

# A handoff tracked by git may have been written by someone else (it arrived with
# a clone or a pull). The pickup skill warns the user when this is "yes", and says it
# couldn't tell when it is "unknown".
#
# Asking for `.claude/handoff/active.md` by name isn't enough: git doesn't match a path
# behind a symlink, and a disk that ignores letter case opens the file though it was
# committed as `Active.md`. So list every tracked file of that name, in any case, and
# check whether one of them is the very file this script reads (-ef: same file on disk).
#
# Outside a git repository the answer is "no". Inside one, when none of them is the file,
# say "no" only if this repository can tell: the list was read to its end (git succeeded,
# so `listed` follows it; every path ends in active.md, so none can be taken for it), no
# link is in the way, and the state folder isn't a submodule or a repository of its own
# (a .git in it). Otherwise it stays "unknown".
tracked_in_git="unknown"
[[ -n "$real_root" && -z "$top" ]] && tracked_in_git="no"
if [[ -n "$top" ]]; then
  listed=""
  while IFS= read -r -d '' path; do
    if [[ "$path" == "listed" ]]; then
      listed="yes"
    elif [[ "$top/$path" -ef "$ACTIVE_FILE" ]]; then
      tracked_in_git="yes"
      break
    fi
  done < <(repo_git ls-files -z -- ':(top,icase,glob)**/active.md' && printf 'listed\0')
  if [[ "$tracked_in_git" != "yes" && -n "$listed" \
        && ! -L "$PROJECT_ROOT/.claude" && ! -L "$PROJECT_ROOT/.claude/handoff" \
        && ! -e "$PROJECT_ROOT/.claude/.git" && ! -e "$PROJECT_ROOT/.claude/handoff/.git" ]]; then
    tracked_in_git="no"
  fi
fi

# Snooze: the marker's mtime is the end of the window. Use the SAME test as the
# SessionStart hook (find -newermt now) so this display and the hook cannot
# disagree. A deferred-at with no marker (a 1.0.x snooze) does not snooze.
snooze_remaining="not snoozed"
if [[ -f "$SNOOZE_FILE" ]]; then
  if find "$SNOOZE_FILE" -newermt now 2>/dev/null | grep . >/dev/null; then
    until_epoch="$(stat -c %Y "$SNOOZE_FILE" 2>/dev/null || stat -f %m "$SNOOZE_FILE" 2>/dev/null || echo 0)"
    remaining=$(( (until_epoch - now_epoch + 3599) / 3600 ))
    snooze_remaining="snoozed (${remaining}h remaining)"
  else
    snooze_remaining="snooze expired — will surface at next SessionStart"
  fi
fi

archive_count=0
if [[ -d "$ARCHIVE_DIR" ]]; then
  archive_count="$(find "$ARCHIVE_DIR" -name '*.md' 2>/dev/null | wc -l | tr -d ' ')"
fi

# Normalize to the canonical form both this script (display) and prune-archive
# (behavior) agree on (audit H6): `unlimited` | non-negative int | `10` (default).
# hf_normalize_retention also collapses anything else a hostile settings.md
# holds to `10`.
retention_value="$(hf_normalize_retention "$(hf_get_fm_value "$SETTINGS_FILE" 'archive-retention')")"

# Output: <project-root>/.claude/handoff/progress.txt, one `key=value` line per
# signal, in a fixed order. Values are written raw (never shell-quoted): the
# skills only show the file with `cat`, so quotes, `$` and backticks in a branch
# or folder name stay plain text. A CR or LF inside a value is removed so each
# signal stays on its own line. The file is built under a temporary name and
# moved into place, so a reader never sees half of it. Whatever already sits at
# progress.txt is removed first: a link planted there (say, in a cloned repo)
# would otherwise make `mv` drop the file in the folder it points to.
OUT_DIR="$PROJECT_ROOT/.claude/handoff"
OUT_FILE="$OUT_DIR/progress.txt"

# Both failure paths print the values first, so pickup and check still have them.
cannot_write() {
  print_progress
  printf 'compute-progress: cannot write %s\n' "$OUT_FILE" >&2
  exit 1
}

emit() { # <key> <value>
  printf '%s=%s\n' "$1" "${2//[$'\r\n']/}"
}

print_progress() {
  emit days_old               "$days_old"
  emit stale                  "$stale"
  emit stale_day_threshold    "$stale_day_threshold"
  emit stale_commit_threshold "$stale_commit_threshold"
  emit current_branch         "$current_branch"
  emit branch_changed         "$branch_changed"
  emit commits_past           "$commits_past"
  emit progress_tags          "$progress_tags"
  emit cwd_match              "$cwd_match"
  emit tracked_in_git         "$tracked_in_git"
  emit snooze_remaining       "$snooze_remaining"
  emit archive_count          "$archive_count"
  emit retention_value        "$retention_value"
}

refuse_symlink() {
  print_progress
  printf 'compute-progress: refusing to write through a symlink: %s\n' "$1" >&2
  exit 1
}

# A cloned repo can ship `.claude` or `.claude/handoff` as a symlink to a folder
# elsewhere, and mkdir, mktemp and mv all follow it. Refuse before creating
# anything, then check after mkdir that the folder really is this project's own.
for link in "$PROJECT_ROOT/.claude" "$OUT_DIR"; do
  [[ -L "$link" ]] && refuse_symlink "$link"
done
# mkdir -p would also create a project root that doesn't exist. That happens in a folder
# whose name ends in a newline: the skills pass "$(pwd)", which loses that newline.
[[ -d "$PROJECT_ROOT" ]] || cannot_write
mkdir -p "$OUT_DIR" 2>/dev/null || cannot_write
real_out="$(cd -P -- "$OUT_DIR" >/dev/null 2>&1 && pwd -P)"
[[ -n "$real_root" && "$real_out" == "${real_root%/}/.claude/handoff" ]] || refuse_symlink "$OUT_DIR"

# mktemp gives an unpredictable name, and the trap removes it if anything stops
# the run between the write and the move.
tmp="$(mktemp "$OUT_DIR/.progress.XXXXXX" 2>/dev/null)" || cannot_write
trap 'rm -f "$tmp"' EXIT
if ! { print_progress > "$tmp" && rm -f "$OUT_FILE" && mv -f "$tmp" "$OUT_FILE"; } 2>/dev/null; then
  cannot_write
fi

exit 0
