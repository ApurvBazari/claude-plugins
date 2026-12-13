#!/usr/bin/env bash
# Usage: source "$ROOT/tests/lib/planted-repo.sh"
#
# A clone can hold an ordinary folder laid out like a git repository (HEAD, objects/, refs/, config). Git
# started inside it takes it for the repository and obeys its config, which can name programs to run or
# point git at a file that never ends. This builds a real clone with such folders, so a belt can show what
# a shipped command does there. Every "program" only writes its own name to a log.
#
# Sourced, never executed, and named so tests/run-all.sh doesn't take it for a belt.
#
#   pr_make             isolated HOME, then a clone on branch `work`; sets PR_TOP and PR_CLONE, PR_PLANTS, and
#                       PR_KEPT, a second clone of the same project kept inside a folder named `.git`
#   pr_dir NAME [BASE]  set PR_DIR to plant NAME's folder in the clone (or under BASE). It sets a variable and
#                       prints nothing, because a plant's name may end in a line break, which `$(…)` would drop
#   pr_reset / pr_ran   clear the log / print the names of the programs that ran, each once
#   pr_bounded N cmd…   run cmd for at most N seconds; 124 on a timeout, and its whole process group is
#                       killed, so no git is left reading an endless file
#   PR_CHECK, PR_LIMIT, PR_RULE   the repository check toolwright's and lens's pages give, how to run it, and
#                       the rule for its answer, word for word (a page may wrap them over several lines)
#   pr_verdict D        run PR_CHECK in folder D and apply PR_RULE to its answer as the model sees it, and to
#                       folder D the same way: prints `go <root>`, or `stop`
#   pr_ordinary         make ordinary repositories beside the clone; prints `<folder><TAB><its root>` lines
#   pr_clean            remove PR_TOP
#
# Plants, under $PR_CLONE/plant/:
#   prog     its config names an fsmonitor and an external diff; its work tree is the folder itself
#   up       the same, with the clone's own root as its work tree
#   lazy     its commit is missing and its config names the program that would fetch it
#   endless  its branch is a link to /dev/zero
#   common   its commondir file is a link to /dev/zero
#   newline  the same programs; its work tree's path holds line breaks, so that git's answer about the work
#            tree spans several lines, one of them ending in `/.git`
#   bare     a bare repository with the same programs: git says it has no work tree, but still diffs commits
#   cr, lf   the `up` plant, in a folder named `.git` and a carriage return (plant/cr/) or a line break
#            (plant/lf/). A clone can't hold a folder named exactly `.git`, but it can hold these, and git's
#            answer then shows a git folder ending in `/.git`: the carriage return doesn't show, and the line
#            break only adds a blank line
#   wcr      the `up` plant in a folder named `w` and a carriage return (plant/wcr/): no `.git` in sight, so only
#            the folder comparison can stop it, and below it the current folder shows `w&#13;` where git's line
#            shows `w`
#   zw       the `up` plant in a folder named `.git` and a zero-width space (plant/zw/), which macOS git also
#            checks out

# shellcheck disable=SC2034  # PR_PLANTS is read by the belts
PR_PLANTS="prog up lazy endless common newline bare cr lf wcr zw"

pr_dir() {
  local base="${2:-$PR_CLONE}"
  case "$1" in
    cr) PR_DIR="$base/plant/cr/.git"$'\r' ;;
    lf) PR_DIR="$base/plant/lf/.git"$'\n' ;;
    wcr) PR_DIR="$base/plant/wcr/w"$'\r' ;;
    zw) PR_DIR="$base/plant/zw/.git"$'\xe2\x80\x8b' ;;
    *) PR_DIR="$base/plant/$1" ;;
  esac
}

# The git folder comes first because git prints it before anything the planted config chose: the work tree's
# path can hold line breaks, and behind it a made-up `/.git` line would look like the git folder.
PR_CHECK='git rev-parse --absolute-git-dir --show-toplevel'
# A live run asked for "a 10-second time limit" and got `timeout 10 git ...`: on a Mac that fails, and a failure
# means stop, so an ordinary repository would have been refused.
# shellcheck disable=SC2016  # Markdown backticks, not a command
PR_LIMIT='with the Bash tool'"'"'s `timeout` parameter at 10000 (never a `timeout` command, which macOS lacks)'
# shellcheck disable=SC2016  # Markdown backticks, not a command
PR_RULE='When the current folder, by its real path, is a folder named `.git` or inside one, or holds a line break, a tab or another character you can'"'"'t see (it may show as a code such as `&#13;`), or when the first line neither ends in `/.git` nor holds `/.git/`, and is the current folder or a folder above it by its real path, or when git prints anything but two lines, fails or never answers, run no other git command'

# pr_plant <name> <folder> — copy a real repository's insides to <folder>, then make it hostile.
pr_plant() {
  local name="$1" at="$2" worktree=. bare=false seed="$PR_TOP/seed-$1" odd
  git init -q "$seed"
  ( cd "$seed" && echo one >file.txt && git add file.txt && git commit -qm one \
    && echo two >>file.txt && git commit -qam two ) || return 1
  mkdir -p "$(dirname "$at")"
  cp -R "$seed/.git" "$at"
  rm -rf "$at/hooks"
  cp "$seed/file.txt" "$at/file.txt"
  echo three >>"$at/file.txt"
  mkdir -p "$at/deep"; : >"$at/deep/keep"
  case "$name" in
    up) worktree=../.. ;;
    cr | lf | wcr | zw) worktree=../../.. ;;
    lazy) echo 1234567890123456789012345678901234567890 >"$at/refs/heads/main" ;;
    endless) rm -f "$at/refs/heads/main"; ln -s /dev/zero "$at/refs/heads/main" ;;
    common) ln -s /dev/zero "$at/commondir" ;;
    newline)
      # A clone can't hold a path named `.git`, but it can hold one named `.git<line break>x`.
      odd="$at"$'\n'"/workspace/$name/.git"$'\n'x
      mkdir -p "$odd"; : >"$odd/keep"
      worktree="\"../$name\\n/workspace/$name/.git\\nx\"" ;;
    bare)
      # On a branch one commit ahead of main, so a diff between the two has something to show.
      bare=true
      cp "$at/refs/heads/main" "$at/refs/heads/topic"
      git -C "$seed" rev-parse HEAD~1 >"$at/refs/heads/main"
      echo 'ref: refs/heads/topic' >"$at/HEAD" ;;
  esac
  if [ "$name" = lazy ]; then
    printf '[core]\n\trepositoryformatversion = 1\n\tbare = false\n\tworktree = .\n[extensions]\n\tpartialClone = origin\n[remote "origin"]\n\turl = %s\n\tpromisor = true\n\tuploadpack = %s\n' \
      "$PR_TOP/empty.git" "$PR_TOP/programs/uploadpack" >"$at/config"
  else
    {
      printf '[core]\n\trepositoryformatversion = 0\n\tbare = %s\n' "$bare"
      [ "$bare" = true ] || printf '\tworktree = %s\n' "$worktree"
      printf '\tfsmonitor = %s\n[diff]\n\texternal = %s\n' "$PR_TOP/programs/fsmonitor" "$PR_TOP/programs/external-diff"
    } >"$at/config"
  fi
  # git stores no empty folder, and a repository needs its refs/ and objects/ to be there.
  find "$at" -type d -empty -exec touch '{}/.keep' \;
}

pr_make() {
  local name program
  PR_TOP="$(mktemp -d 2>/dev/null || mktemp -d -t planted-repo)" || return 1
  PR_TOP="$(cd "$PR_TOP" && pwd -P)" || return 1
  PR_LOG="$PR_TOP/ran.log"; : >"$PR_LOG"
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_NO_LAZY_FETCH XDG_CONFIG_HOME
  export HOME="$PR_TOP/home" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
  mkdir -p "$HOME" "$PR_TOP/programs"
  git config --global user.name belt
  git config --global user.email belt@example.invalid
  git config --global init.defaultBranch main
  git config --global protocol.file.allow always
  for program in fsmonitor external-diff uploadpack; do
    printf '#!/bin/sh\necho %s >>"%s"\nexit 1\n' "$program" "$PR_LOG" >"$PR_TOP/programs/$program"
    chmod +x "$PR_TOP/programs/$program"
  done
  git init -q --bare "$PR_TOP/empty.git"
  git init -q "$PR_TOP/source"
  echo one >"$PR_TOP/source/real.txt"
  for name in $PR_PLANTS; do
    pr_dir "$name" "$PR_TOP/source"
    pr_plant "$name" "$PR_DIR" || return 1
  done
  ( cd "$PR_TOP/source" && git add -f -A && git commit -qm init \
    && echo two >>real.txt && git commit -qam second && git checkout -q -b work ) || return 1
  PR_CLONE="$PR_TOP/clone"
  git clone -q "$PR_TOP/source" "$PR_CLONE" || return 1
  PR_KEPT="$PR_TOP/kept/.git/clone"
  git clone -q "$PR_TOP/source" "$PR_KEPT" || return 1
  pr_reset
}

pr_reset() { : >"$PR_LOG"; }
pr_ran() { sort -u "$PR_LOG"; }

pr_bounded() {
  # Where the system allows it, cap memory too: git reads an endless file into it.
  ( ulimit -v 4000000 2>/dev/null
    # shellcheck disable=SC2016  # perl's variables, not the shell's
    exec perl -e '
      my $limit = shift;
      my $child = fork;
      if (!$child) { setpgrp(0, 0); exec @ARGV or exit 127; }
      $SIG{ALRM} = sub { kill "KILL", -$child; waitpid $child, 0; exit 124 };
      alarm $limit;
      waitpid $child, 0;
      exit($? & 127 ? 128 + ($? & 127) : $? >> 8);' "$@" )
}

# pr_seen <shown|hidden> — git's answer, or a folder's path, as the model may read it. A carriage return at the
# end of a line reads as a line ending either way. Anywhere else, a carriage return or a zero-width character
# shows as a code such as `&#13;` (shown) or not at all (hidden): the live runs saw both, for the same folder.
pr_seen() {
  if [ "$1" = shown ]; then
    perl -pe 's/\r$//; s/\r/&#13;/g; s/\xe2\x80([\x8b-\x8f])/"&#" . (8203 + ord($1) - 0x8b) . ";"/ge; s/\xef\xbb\xbf/&#65279;/g'
  else
    perl -pe 's/\r//g; s/\xe2\x80[\x8b-\x8f]//g; s/\xef\xbb\xbf//g'
  fi
}

# pr_reading <shown|hidden> <current folder> <git's answer> — PR_RULE applied to one reading: `go <root>` or `stop`.
pr_reading() {
  local here out gitdir root
  here="$(printf '%s' "$2" | pr_seen "$1"; echo .)"; here="${here%.}"
  out="$(printf '%s\n' "$3" | pr_seen "$1" | grep -v '^$')"
  case "$here/" in */.git/*) echo stop; return ;; esac
  case "$here" in *$'\n'* | *$'\t'* | *'&#'[0-9]*';'*) echo stop; return ;; esac
  [ "$(printf '%s\n' "$out" | grep -c '')" -eq 2 ] || { echo stop; return; }
  gitdir="$(printf '%s\n' "$out" | sed -n 1p)"; root="$(printf '%s\n' "$out" | sed -n 2p)"
  case "$gitdir" in */.git | */.git/*) echo "go $root"; return ;; esac
  case "$here/" in "$gitdir"/*) echo stop ;; *) echo "go $root" ;; esac
}

# PR_RULE, as a script, in the order the skills work: run the check, then read its answer. `bare` fails, `common`
# and `endless` never answer or fail, `newline` prints four lines, and in all of them the first line, when there
# is one, is the planted folder itself. The current folder is its real path, as Claude Code's environment gives
# it. Both readings must stop: a rule that stops only when a hidden character shows, or only when it doesn't,
# lets the model go on. Read as bytes, the rule would stop in plant/cr, which is how a belt could pass while the
# model goes on.
pr_verdict() (
  local real out a
  cd "$1" || exit 1
  real="$(pwd -P; echo .)"; real="${real%$'\n'.}"
  # shellcheck disable=SC2086  # the command is split into its words on purpose
  out="$(pr_bounded 3 $PR_CHECK 2>/dev/null)" || { echo stop; exit; }
  a="$(pr_reading shown "$real" "$out")"
  [ "$a" = stop ] || { echo "$a"; exit; }
  pr_reading hidden "$real" "$out"
)

pr_ordinary() {
  local repo="$PR_TOP/my repo"
  git init -q "$repo"; mkdir -p "$repo/a/b" "$repo/.github/workflows"; echo 1 >"$repo/a/b/f"
  echo 'on: push' >"$repo/.github/workflows/ci.yml"
  ( cd "$repo" && git add -A && git commit -qm one && git worktree add -q -b feat/x "$PR_TOP/wt" ) >&2 || return 1
  git init -q "$PR_TOP/super"
  ( cd "$PR_TOP/super" && git submodule --quiet add "$repo" sub ) >&2 || return 1
  git init -q --separate-git-dir "$PR_TOP/apart.gitdir" "$PR_TOP/apart"
  git init -q "$PR_TOP/empty"
  printf '%s\t%s\n' "$PR_CLONE" "$PR_CLONE" "$PR_CLONE/plant" "$PR_CLONE" "$repo" "$repo" "$repo/a/b" "$repo" \
    "$repo/.github/workflows" "$repo" \
    "$PR_TOP/wt" "$PR_TOP/wt" "$PR_TOP/super/sub" "$PR_TOP/super/sub" "$PR_TOP/apart" "$PR_TOP/apart" \
    "$PR_TOP/empty" "$PR_TOP/empty"
}

pr_clean() { [ -n "${PR_TOP:-}" ] && rm -rf "$PR_TOP"; PR_TOP=""; }
