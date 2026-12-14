#!/usr/bin/env bash
# A cloned project can hold a folder laid out as a git repository of its own. git started in such a
# folder obeys its config, which can name programs to run, and reads its refs, which can be links
# that never end. The blocks in the skills must run git only in the project's real repository, and
# must not fetch a missing commit.
#
# Each case first proves that plain git starts the program or hangs, in the planted folder or, in the
# case of the project's own partial clone, in the project itself. A case is skipped by name where this
# git can't be attacked that way: without that proof, "nothing ran" would
# mean nothing. A setup step that fails is a failed row, and its case stops there, so a skip can only
# mean that this git resists the attack. The control runs the kind of command that the attack needs, which in the monitor case
# is not one the blocks run. In every case, the branch and commit rows show that the blocks answer for
# the real project and not for the planted folder. The planted program only touches a marker file
# inside this belt's own folder.
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib.sh"

TOP="$(mktemp -d)" || exit 1
trap 'exec 9>&-; rm -rf "$TOP"' EXIT
TOP="$(cd "$TOP" && pwd -P)" || exit 1
marker="$TOP/marker"
program="$TOP/program.sh"
printf '#!/bin/sh\ntouch "%s"\n' "$marker" > "$program"
chmod +x "$program"
# Standard input for every run: a pipe nobody writes to, so a git that reads it waits for ever.
never="$TOP/never"
mkfifo "$never"
exec 9<> "$never"
missing_sha=1234567890123456789012345678901234567890

# Run <command…>: 0 when it ended by itself, 1 when it had to be stopped after <seconds>. Plain bash,
# since not every machine has `timeout`. The job gets a process group of its own, so the git it
# started is stopped with it. Usage: limited <seconds> <command…>
limited() {
  local secs="$1" pid i
  shift
  set -m; "$@" & pid=$!; set +m
  for ((i = 0; i < secs * 10; i++)); do
    kill -0 "$pid" 2>/dev/null || { wait "$pid" 2>/dev/null; return 0; }
    sleep 0.1
  done
  kill -KILL -- "-$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 1
}

# Count a setup step that failed as a failed row. It returns 1, so the case can stop there.
# Usage: <step> || setup_failed <what the step does>
setup_failed() { FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: setup: $1"; return 1; }
# Usage: handoff_at <folder> <saved-at-sha>
handoff_at() {
  mkdir -p "$1/.claude/handoff" \
    && printf -- '---\nsaved-at: 2026-12-01T00:00:00Z\nsaved-at-sha: %s\n---\nbody\n' "$2" > "$1/.claude/handoff/active.md"
}
# A repository to clone, on branch `real`, with one commit. Its folder pkg/ holds a handoff saved at
# that commit and a bare repository's files on branch `planted`, copied from <git folder> when given.
# Sets PKG. Usage: planted_src <name> [<git folder>]
planted_src() {
  local src="$TOP/$1/src" sha
  PKG="$src/pkg"
  { mkdir -p "$PKG" && (cd "$src" && git init -q -b real && git commit -q --allow-empty -m first); } \
    || { setup_failed "$1: make the repository to clone"; return 1; }
  { sha="$(git -C "$src" rev-parse --short HEAD)" && handoff_at "$PKG" "$sha"; } \
    || { setup_failed "$1: save a handoff in pkg/"; return 1; }
  if [[ -n "${2:-}" ]]; then
    cp -R "$2/HEAD" "$2/objects" "$2/refs" "$PKG/"
  else
    mkdir -p "$PKG/objects" "$PKG/refs/heads" && : > "$PKG/objects/.keep" && : > "$PKG/refs/heads/.keep" \
      && printf 'ref: refs/heads/planted\n' > "$PKG/HEAD"
  fi || { setup_failed "$1: plant a repository's files in pkg/"; return 1; }
}
# Commit it and clone it twice. Sets DIR (pkg/ in the clone) and LIVE (pkg/ in a throwaway copy).
planted_clone() { # <name>
  DIR="$TOP/$1/clone/pkg"; LIVE="$TOP/$1/live/pkg"
  (cd "$TOP/$1/src" && git add -f . && git commit -q -m planted) || { setup_failed "$1: commit pkg/"; return 1; }
  { git clone -q "$TOP/$1/src" "$TOP/$1/clone" && git clone -q "$TOP/$1/src" "$TOP/$1/live"; } \
    || { setup_failed "$1: clone the repository twice"; return 1; }
  [[ -f "$DIR/HEAD" && -f "$LIVE/HEAD" && -f "$DIR/.claude/handoff/active.md" ]] \
    || { setup_failed "$1: the clones have no planted pkg/ with a handoff"; return 1; }
}
# Mark <config file> as a partial clone whose fetch starts the program.
lazy_config() {
  local key
  for key in "core.repositoryformatversion 1" "extensions.partialClone origin" "remote.origin.url $TOP/nowhere.git" \
    "remote.origin.promisor true" "remote.origin.partialclonefilter blob:none"; do
    git config --file "$1" "${key%% *}" "${key#* }" || return 1
  done
  git config --file "$1" remote.origin.uploadpack "$program;"
}
# Plain git in <folder>, its output and errors thrown away.
plain_git() { (cd "$1" && shift && git "$@") < "$never" >/dev/null 2>&1; }

# Both blocks that run git, in every shell, from <folder>. <real> is a folder where plain git is safe
# and answers for the project. Usage: check_blocks <label> <folder> <real> <branch> <commits_since>
check_blocks() {
  local sh rc sha
  rm -f "$marker"
  sha="$(git -C "$3" rev-parse --short HEAD)"
  for sh in $(block_shells); do
    limited 20 run_block "$sh" pickup signals "$2" < "$never" > "$TOP/out" 2>&1; rc=$?
    assert_eq 0 "$rc" "$1: $sh signals ends by itself"
    assert_eq "$4" "$(sed -n 's/^branch_now=//p' "$TOP/out")" "$1: $sh signals gives the project's branch"
    assert_eq "commits_since=$5" "$(grep '^commits_since=' "$TOP/out")" "$1: $sh signals gives the project's commit count"
    limited 20 run_block "$sh" save facts "$2" < "$never" > "$TOP/out" 2>&1; rc=$?
    assert_eq 0 "$rc" "$1: $sh facts ends by itself"
    assert_eq "$4" "$(sed -n 's/^saved-at-branch: //p' "$TOP/out")" "$1: $sh facts gives the project's branch"
    assert_eq "$sha" "$(sed -n 's/^saved-at-sha: //p' "$TOP/out")" "$1: $sh facts gives the project's commit"
  done
  assert_file_absent "$marker"
}

# 1. A file-watching program named in the planted config. git starts it only for a command that reads the
# index, such as ls-files or status, so that is what the control runs. The blocks' three git commands read no
# index, so the marker row catches a block that gains such a command and runs it in the planted folder. That
# the blocks don't use the planted folder at all is what the branch and commit rows show.
case_monitor() {
  planted_src monitor || return
  printf '[core]\n\trepositoryformatversion = 0\n\tbare = false\n\tworktree = .\n\tfsmonitor = %s\n' "$program" > "$PKG/config" \
    || { setup_failed "monitor: write the planted config"; return; }
  planted_clone monitor || return
  plain_git "$LIVE" ls-files
  if [[ -e "$marker" ]]; then
    assert_eq ok ok "monitor: control: plain git ls-files in the planted folder starts its program"
    check_blocks monitor "$DIR" "$TOP/monitor/clone" real 1
  else
    echo "  skip: monitor (this git doesn't run a program from a planted folder)"
  fi
}
case_monitor

# 2. A partial clone fetches a commit it doesn't have by running the program its config names, and
# the saved commit id comes from the handoff, so it can name a missing one. The planted HEAD has to
# name a real commit, or git stops before it looks for the other one.
case_partial() {
  local seed="$TOP/seed"
  { mkdir "$seed" && (cd "$seed" && git init -q -b planted && git commit -q --allow-empty -m seed); } \
    || { setup_failed "partial: make the repository whose files are planted"; return; }
  planted_src partial "$seed/.git" || return
  { git config --file "$PKG/config" core.bare true && lazy_config "$PKG/config" && handoff_at "$PKG" "$missing_sha"; } \
    || { setup_failed "partial: make pkg/ a partial clone, with a handoff saved at a missing commit"; return; }
  planted_clone partial || return
  rm -f "$marker"
  plain_git "$LIVE" rev-list --count "$missing_sha..HEAD"
  if [[ -e "$marker" ]]; then
    assert_eq ok ok "partial: control: plain git in the planted folder starts its program"
    check_blocks partial "$DIR" "$TOP/partial/clone" real ""
  else
    echo "  skip: partial (this git doesn't start a planted folder's fetch program)"
  fi
}
case_partial

# 3. The project is itself a partial clone. Its own program must not start either.
case_own() {
  local own="$TOP/own" quiet=1
  { mkdir "$own" && (cd "$own" && git init -q -b real && git commit -q --allow-empty -m first) \
    && handoff_at "$own" "$missing_sha" && lazy_config "$own/.git/config"; } \
    || { setup_failed "own partial clone: make a partial clone with a handoff saved at a missing commit"; return; }
  rm -f "$marker"
  (export GIT_NO_LAZY_FETCH=1; plain_git "$own" rev-list --count "$missing_sha..HEAD")
  [[ -e "$marker" ]] && quiet=""
  rm -f "$marker"
  plain_git "$own" rev-list --count "$missing_sha..HEAD"
  if [[ -n "$quiet" && -e "$marker" ]]; then
    assert_eq ok ok "own partial clone: control: plain git starts its fetch program"
    check_blocks "own partial clone" "$own" "$own" real ""
  else
    echo "  skip: own partial clone (this git can't be told not to fetch, or doesn't fetch)"
  fi
}
case_own

# 4. A planted ref that links to standard input, which here never ends (a link to an endless device
# would eat memory instead).
case_endless() {
  planted_src endless || return
  { git config --file "$PKG/config" core.bare false && git config --file "$PKG/config" core.worktree . \
    && ln -s /dev/stdin "$PKG/refs/heads/planted"; } \
    || { setup_failed "endless: link the planted branch to standard input"; return; }
  planted_clone endless || return
  if limited 2 plain_git "$LIVE" branch --show-current 2>/dev/null; then
    echo "  skip: endless (this git doesn't wait on a planted ref)"
  else
    assert_eq ok ok "endless: control: plain git in the planted folder never ends"
    check_blocks endless "$DIR" "$TOP/endless/clone" real 1
  fi
}
case_endless

# A linked worktree (its .git is a file) and a normal subfolder report their own branch.
case_subfolders() {
  local normal="$TOP/normal" side="$TOP/side" first folder
  { mkdir "$normal" && (cd "$normal" && git init -q -b real && git commit -q --allow-empty -m first \
    && git worktree add -q -b side "$side" && cd "$side" && git commit -q --allow-empty -m second); } \
    || { setup_failed "subfolder: make a repository with a linked worktree"; return; }
  first="$(git -C "$normal" rev-parse --short HEAD)" || { setup_failed "subfolder: read the first commit"; return; }
  for folder in "$normal/sub/deep" "$side" "$side/sub"; do
    { mkdir -p "$folder" && handoff_at "$folder" "$first"; } || { setup_failed "subfolder: save a handoff in $folder"; return; }
  done
  check_blocks subfolder "$normal/sub/deep" "$normal" real 0
  check_blocks worktree "$side" "$side" side 1
  check_blocks "worktree subfolder" "$side/sub" "$side" side 1
}
case_subfolders
summary
