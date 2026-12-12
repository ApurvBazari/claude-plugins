#!/usr/bin/env bash
# lens looks at what git found before it reads a diff (1.5.7). A clone can hold a folder laid out like a git
# repository, and `git diff` started inside it runs programs its config names. The engine's scope stage and
# render-review's diff read are instructions, so this belt takes the check, the rule and the commands they
# give and runs them in real planted folders, the way tests/toolwright/test_root_check.sh does.
# shellcheck disable=SC2016  # the pins quote Markdown backticks, not commands
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=/dev/null
. "$ROOT/tests/lib/planted-repo.sh"
trap pr_clean EXIT
FAILED=0
fail() { echo "FAIL: $1"; FAILED=1; }

PIPE="$ROOT/lens/skills/engine/references/pipeline.md"
# The text, with its line wraps folded away, so a pin can quote a whole sentence.
flat() { tr '\n' ' ' | tr -s ' '; }
SCOPE="$(awk '/^## / { on = ($0 ~ /^## 1\. /) } on' "$PIPE")"
has() { printf '%s\n' "$SCOPE" | flat | grep -qF -- "$1" || fail "pipeline.md §1 must say: $1"; }
has "Run \`$PR_CHECK\` on its own, $PR_LIMIT"
has "$PR_RULE"
has 'with that folder named in `summary` when there is one'
has 'a pathspec stays relative to it'
[ "$(printf '%s\n' "$SCOPE" | grep -oE '`?git (rev-parse|diff|merge-base|symbolic-ref)' | head -1 | tr -d '`')" = 'git rev-parse' ] \
  || fail "pipeline.md §1 must give the check before any other git command"
# Refused headless with an allow-list, or wrong in a person's own partial clone.
printf '%s\n' "$SCOPE" | grep -nE 'while \[|git -C|GIT_NO_LAZY_FETCH' && fail "pipeline.md §1 must keep plain git commands"

# Each skill that can touch git gives the command itself before its first heading. In a live run, a pointer to
# pipeline.md was too late: the model looked around with `git status` first, and the planted program ran.
for k in engine review render-review; do
  f="$ROOT/lens/skills/$k/SKILL.md"
  intro="$(awk '/^## / { exit } 1' "$f" | flat)"
  printf '%s\n' "$intro" | grep -qF "Run \`$PR_CHECK\` on its own, $PR_LIMIT, before any other git command, \`git status\` included" \
    || fail "$k: the introduction must give the repository check as the first git command"
  printf '%s\n' "$intro" | grep -qF "$PR_RULE" || fail "$k: the introduction must give the rule: $PR_RULE"
  first="$(grep -oE '`git [a-z-]+[^`]*`' "$f" | head -1)"
  [ "$first" = "\`$PR_CHECK\`" ] || fail "$k: the first git command on the page is $first, not the check"
done
step() { awk -v h="$2" '/^## / { on = (index($0, h) == 1) } on' "$1" | flat; }
step "$ROOT/lens/skills/engine/SKILL.md" '## Step 1: ' | grep -qF 'counts as no repo, and `summary` names it' \
  || fail "the engine's Step 1 must treat a look-alike as no repository"
step "$ROOT/lens/skills/review/SKILL.md" '## Step 2: ' | grep -qF "with the engine's \`summary\` when it gives one" \
  || fail "review must show the engine's summary beside 'nothing to review'"
step "$ROOT/lens/skills/render-review/SKILL.md" '## Step 2: ' | grep -qF 'or if the repository check stopped git' \
  || fail "render-review must leave out the diff panel in a look-alike"
flat <"$ROOT/lens/agents/verifier.md" | grep -qF 'run from the folder you start in' \
  || fail "the verifier must run git only from the folder it starts in"

# The commands §1 gives, as one script.
BLOCK="$(printf '%s\n' "$SCOPE" | awk '/^```bash$/ { on = 1; next } /^```$/ { on = 0 } on')"
printf '%s\n' "$BLOCK" | grep -q 'git merge-base' || fail "couldn't read §1's command block"

pr_make || { echo "FAIL: couldn't build the planted clone"; exit 1; }
for p in $PR_PLANTS; do
  for d in "$PR_CLONE/plant/$p" "$PR_CLONE/plant/$p/deep"; do
    pr_reset
    v="$(pr_verdict "$d")"
    [ "$v" = stop ] || fail "${d#"$PR_CLONE"/}: the check says '$v'"
    [ -z "$(pr_ran)" ] || fail "${d#"$PR_CLONE"/}: the check itself ran $(pr_ran | tr '\n' ' ')"
  done
done
# Controls: §1's commands do run planted programs there, so stopping matters.
for p in prog:external-diff up:external-diff lazy:uploadpack newline:external-diff bare:external-diff; do
  pr_reset; ( cd "$PR_CLONE/plant/${p%%:*}" && pr_bounded 5 bash -c "$BLOCK" >/dev/null 2>&1 )
  pr_ran | grep -qx "${p#*:}" || fail "control: §1's commands didn't run ${p#*:} in plant/${p%%:*}"
done

pr_ordinary >"$PR_TOP/ordinary" || fail "couldn't build the ordinary repositories"
while IFS="$(printf '\t')" read -r d root; do
  v="$(pr_verdict "$d")"
  [ "$v" = "go $root" ] || fail "${d#"$PR_TOP"/}: the check says '$v', not 'go $root'"
done <"$PR_TOP/ordinary"

# §1's commands still give the whole scope: the uncommitted change and the branch's own commit. Run in the
# planted clone, from a subfolder, they also run nothing.
( cd "$PR_CLONE" && git checkout -q -b main origin/work~1 && git checkout -q work \
  && git remote set-head origin -d && echo uncommitted >>real.txt ) || fail "setup: the clone's branches"
pr_reset; out="$(cd "$PR_CLONE/plant" && bash -c "$BLOCK" 2>/dev/null)"
printf '%s\n' "$out" | grep -qx '+uncommitted' || fail "§1's commands lost the uncommitted change"
printf '%s\n' "$out" | grep -qx '+two' || fail "§1's commands lost the branch's commit"
[ -z "$(pr_ran)" ] || fail "§1's commands ran $(pr_ran | tr '\n' ' ') from an ordinary folder of the clone"

# A person's own partial clone: git fetches the old file it needs, as it does today.
git init -q "$PR_TOP/big"
( cd "$PR_TOP/big" && echo old >f && git add f && git commit -qm one && git checkout -q -b topic && echo new >f \
  && git commit -qam two && git config uploadpack.allowFilter true && git config uploadpack.allowAnySHA1InWant true ) \
  || fail "setup: the partial clone's source"
git clone -q --filter=blob:none "file://$PR_TOP/big" "$PR_TOP/partial" 2>/dev/null \
  && ( cd "$PR_TOP/partial" && git branch -q main origin/main && git remote set-head origin -d )
out="$(cd "$PR_TOP/partial" && bash -c "$BLOCK" 2>/dev/null)"
printf '%s\n' "$out" | grep -qx -- '-old' || fail "§1's commands can't read an old file in a partial clone"

[ "$FAILED" -eq 0 ] || exit 1
echo "PASS: lens checks the repository before it reads a diff"
