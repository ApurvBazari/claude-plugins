#!/usr/bin/env bash
# The subtitle names the project's own repository and branch, and nothing in the project can make that
# lookup hang (2.1.3). notify.sh runs by itself after every reply, in whatever folder the session is in.
# A clone can hold a folder laid out like a git repository; plain git started there reads that folder, and
# a ref or commondir linked to an endless file never answers. So the script first finds the folder that
# has a `.git` entry, which a clone can't plant, and asks git only there.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# shellcheck source=/dev/null
. "$HERE/lib.sh"
# shellcheck source=/dev/null
. "$ROOT/tests/lib/planted-repo.sh"
trap 'nt_cleanup; pr_clean' EXIT

FAILED=0
bad() { echo "FAIL: $1"; FAILED=1; }

nt_make_sandbox '{ "events": { "stop": { "enabled": true, "message": "Done" } } }'
pr_make || nt_fail "couldn't build the planted clone"
GIT_BIN="$(command -v git)" || nt_fail "git is required to run this belt"
ln -s "$GIT_BIN" "$FARM/git"

# subtitle_in <folder> — run the real script there, as the hook does; print the subtitle it sent, or
# "no answer" when it didn't finish in time. A fresh session id each time, so the cooldown never applies.
N=0
subtitle_in() {
  : >"$ARGS"
  ( cd "$1" && pr_bounded 5 env TMPDIR="$SANDBOX/tmp" PATH="$FARM" bash "$NOTIFY" stop \
      <<<"{\"last_assistant_message\":\"hi\",\"session_id\":\"s$2\"}" )
  [ $? -eq 124 ] && { echo "no answer"; return; }
  # macOS: `-subtitle <text>`. Linux: the first text after `--urgency <level>`.
  awk 'hit { print; exit } $0 == "-subtitle" { hit = 1; next } $0 == "--urgency" { getline; hit = 1 }' "$ARGS"
}
expect() { # <what> <folder> <subtitle>
  local got
  N=$((N + 1)); pr_reset
  got="$(subtitle_in "$2" "$N")"
  [ "$got" = "$3" ] || bad "$1: the subtitle is '$got', not '$3'"
  [ -z "$(pr_ran)" ] || bad "$1: a planted program ran: $(pr_ran | tr '\n' ' ')"
}

# Control: the plant is real. Plain git, started in it, doesn't answer.
( cd "$PR_CLONE/plant/endless" && pr_bounded 3 git rev-parse --abbrev-ref HEAD >/dev/null 2>&1 ) \
  && bad "plain git answered inside plant/endless, so this belt proves nothing about the plants"

for p in $PR_PLANTS; do
  pr_dir "$p"
  expect "plant/$p" "$PR_DIR" "clone / work"
  expect "plant/$p/deep" "$PR_DIR/deep" "clone / work"
done
# A clone kept inside a folder named `.git` is still the project's own repository.
expect "kept/.git/clone" "$PR_KEPT" "clone / work"
expect "kept/.git/clone/plant/prog" "$PR_KEPT/plant/prog" "clone / work"

# Ordinary folders.
R="$PR_TOP/my repo"
git init -q "$R"; mkdir -p "$R/a/b"; echo 1 >"$R/a/b/f"
( cd "$R" && git add -A && git commit -qm one && git worktree add -q -b feat/x "$PR_TOP/wt" ) || nt_fail "setup: $R"
git init -q "$PR_TOP/empty"
git clone -q "$R" "$PR_TOP/loose" && git -C "$PR_TOP/loose" checkout -q --detach
mkdir "$PR_TOP/plain folder"
expect "a repository's root" "$R" "my repo / main"
expect "a subfolder" "$R/a/b" "my repo / main"
expect "a linked worktree" "$PR_TOP/wt" "wt / feat/x"
expect "a branch with no commits" "$PR_TOP/empty" "empty / main"
expect "a detached HEAD" "$PR_TOP/loose" "loose / detached"
expect "a folder outside git" "$PR_TOP/plain folder" "plain folder"
rm "$FARM/git"
expect "no git installed" "$R/a/b" "b"
# macOS's own git is a stub that exits 1 when the developer tools are missing: that isn't a detached HEAD.
printf '#!/bin/sh\nexit 1\n' >"$FARM/git"; chmod +x "$FARM/git"
expect "a git that can't run" "$R/a/b" "b"

# What the plugin directory's scan reads: a machine variable is taken for a credential, and a printed
# download command for one the script runs.
# shellcheck disable=SC2016  # the literal text the script must not hold
grep -n '\$PWD\|\${PWD' "$ROOT/notify/scripts/notify.sh" && bad 'notify.sh reads $PWD; use $(pwd)'
INSTALL="$ROOT/notify/scripts/install-notifier.sh"
grep -qF 'https://brew.sh' "$INSTALL" || bad "install-notifier.sh doesn't say where Homebrew comes from"
grep -nE 'curl|raw\.githubusercontent\.com' "$INSTALL" && bad "install-notifier.sh prints a download command"

[ "$FAILED" -eq 0 ] || exit 1
echo "PASS: notify's subtitle comes only from the project's own repository"
