#!/usr/bin/env bash
# test-docs-tooling-changed.sh — .github/scripts/docs-tooling-changed.sh prints true for a change to the
# docs tooling and for anything it cannot judge, false otherwise. Each case is a scratch git repo.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/.github/scripts/docs-tooling-changed.sh"
PASS=0; FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
n=0

# repo <paths...> — a repo whose base commit holds every path; leaves it in $REPO
repo() {
  n=$((n + 1)); REPO="$tmp/r$n"
  mkdir -p "$REPO"
  git -C "$REPO" init -q
  git -C "$REPO" config user.email t@example.com
  git -C "$REPO" config user.name t
  local p
  for p in "$@"; do mkdir -p "$REPO/$(dirname "$p")"; echo base >"$REPO/$p"; done
  echo base >"$REPO/README.md"
  git -C "$REPO" add -A
  git -C "$REPO" commit -qm base
}
edit() { # <path> — change or create it, and commit
  mkdir -p "$REPO/$(dirname "$1")"; echo "change $n" >>"$REPO/$1"
  git -C "$REPO" add -A; git -C "$REPO" commit -qm change
}
check() { # <label> <want> <base-ref...> — runs the script in $REPO; stdout must be exactly the verdict
  local label="$1" want="$2"; shift 2
  local out rc
  out="$(cd "$REPO" && bash "$SCRIPT" "$@" 2>/dev/null)"; rc=$?
  if [ "$out" = "$want" ] && [ "$rc" -eq 0 ]; then pass "$label"; else fail "$label (want $want, got '$out', rc=$rc)"; fi
}

# Every docs-tooling path gives true.
for p in .claude/skills/release-docs/SKILL.md .claude/skills/release-docs/scripts/post-checks.sh \
         .claude/skills/doc-audit/SKILL.md tests/release-docs/helpers.sh tests/release-docs/sub/deep.sh \
         tests/run-all.sh site/og-card.html site/og.png .github/workflows/ci.yml; do
  repo
  edit "$p"
  check "$p -> true" true HEAD~1
done

# Near misses and unrelated paths give false.
for p in notify/skills/setup/SKILL.md site/notify/index.html .github/docs-ledger.json CLAUDE.md \
         tests/release-docs-extra/x site/og.png.bak site/og-card.html.bak tests/run-all.sh.bak \
         .github/workflows/ci.yml.bak .claude/skills/release-docs-notes/x tests/ci/test-x.sh; do
  repo
  edit "$p"
  check "$p -> false" false HEAD~1
done

# A file moved out of tests/release-docs/ counts, so renames must be off.
repo tests/release-docs/test_a.sh
git -C "$REPO" mv tests/release-docs/test_a.sh tests/ci_test_a.sh
git -C "$REPO" commit -qm move
check "a move out of tests/release-docs/ -> true" true HEAD~1

# A change inside a merge commit, against its first parent.
repo
git -C "$REPO" checkout -qb side
edit tests/release-docs/x.sh
git -C "$REPO" checkout -q -
git -C "$REPO" merge -q --no-ff side -m merge
check "a merge commit against its first parent -> true" true 'HEAD^1'

# Cannot tell: unknown ref, no argument, empty argument.
repo
edit notify/x
check "an unknown base ref -> true" true no-such-ref
check "no argument -> true" true
check "an empty argument -> true" true ''

# A shallow clone that lacks the base commit.
repo
edit notify/a
edit notify/b
shallow="$tmp/shallow"
git clone -q --depth 1 "file://$REPO" "$shallow" 2>/dev/null
REPO="$shallow"
base_sha="$(git -C "$REPO" rev-parse HEAD)"
check "a shallow clone without the base commit -> true" true "$base_sha~1"

# The reason goes to stderr, and stdout holds only the verdict.
repo
edit notify/x
err="$(cd "$REPO" && bash "$SCRIPT" no-such-ref 2>&1 >/dev/null)"
case "$err" in *"assuming the docs tooling changed"*) pass "an unsure answer says why on stderr" ;; *) fail "stderr gave no reason: '$err'" ;; esac
err="$(cd "$REPO" && bash "$SCRIPT" HEAD~1 2>&1 >/dev/null)"
[ -z "$err" ] && pass "a sure answer prints nothing on stderr" || fail "a sure answer wrote to stderr: '$err'"

# A failing mktemp still gives an answer.
repo
edit notify/x
stub="$tmp/stub"; mkdir -p "$stub"
printf '#!/bin/sh\nexit 1\n' >"$stub/mktemp"; chmod +x "$stub/mktemp"
out="$(cd "$REPO" && PATH="$stub:$PATH" bash "$SCRIPT" HEAD~1 2>/dev/null)"; rc=$?
if [ "$out" = true ] && [ "$rc" -eq 0 ]; then pass "a failing mktemp -> true, exit 0"; else fail "a failing mktemp gave '$out', rc=$rc"; fi

# A base commit whose tree is damaged, so git diff itself fails.
repo notify/a.txt
edit notify/b.txt
sub="$(git -C "$REPO" rev-parse HEAD~1:notify)"
rm -f "$REPO/.git/objects/${sub:0:2}/${sub:2}"
check "git diff failing on a missing object -> true" true HEAD~1

# diff.relative in the user's config must not hide a change from a subfolder.
repo
mkdir -p "$REPO/sub"; echo x >"$REPO/sub/f"; git -C "$REPO" add -A; git -C "$REPO" commit -qm sub
edit tests/release-docs/x.sh
git -C "$REPO" config diff.relative true
out="$(cd "$REPO/sub" && bash "$SCRIPT" HEAD~1 2>/dev/null)"
[ "$out" = true ] && pass "diff.relative=true from a subfolder -> true" || fail "diff.relative hid the change: '$out'"

# verdict <label> <want> <command...> — stdout must be exactly the one verdict line, and the exit 0.
verdict() {
  local label="$1" want="$2"; shift 2
  local out rc
  out="$("$@" 2>/dev/null)"; rc=$?
  if [ "$out" = "$want" ] && [ "$rc" -eq 0 ]; then pass "$label"; else fail "$label (want $want, got '$out', rc=$rc)"; fi
}

# A failing rm in the cleanup must not cost the answer, with an answer and without one.
stub="$tmp/stubrm"; mkdir -p "$stub"
printf '#!/bin/sh\nexit 1\n' >"$stub/rm"; chmod +x "$stub/rm"
repo
edit tests/release-docs/x.sh
verdict "a failing rm after a true answer -> true" true env -C "$REPO" PATH="$stub:$PATH" bash "$SCRIPT" HEAD~1
repo
edit notify/x
verdict "a failing rm after a false answer -> false" false env -C "$REPO" PATH="$stub:$PATH" bash "$SCRIPT" HEAD~1
repo notify/a.txt
edit notify/b.txt
sub="$(git -C "$REPO" rev-parse HEAD~1:notify)"
rm -f "$REPO/.git/objects/${sub:0:2}/${sub:2}"
verdict "a failing rm after a failed git diff -> true" true env -C "$REPO" PATH="$stub:$PATH" bash "$SCRIPT" HEAD~1

# A closed stderr must not cost the answer.
verdict "a closed stderr on an unsure answer -> true" true bash -c 'cd "$1" && exec bash "$2" no-such-ref 2>&-' _ "$REPO" "$SCRIPT"

# A temporary file that cannot be read after git diff has written it gives true, not false. The stub
# git takes the file's permissions away once diff has run. root reads it anyway, so the case is skipped there.
if [ "$(id -u)" -eq 0 ]; then
  echo "  SKIP: unreadable temporary file (running as root)"
else
  real_git="$(command -v git)"; real_mktemp="$(command -v mktemp)"
  stub="$tmp/stubread"; mkdir -p "$stub"
  printf '#!/bin/sh\nf="$("%s")" || exit 1\necho "$f" >"%s/path"\necho "$f"\n' "$real_mktemp" "$stub" >"$stub/mktemp"
  printf '#!/bin/sh\n"%s" "$@"; rc=$?\ncase "$1" in diff) chmod 000 "$(cat "%s/path")" ;; esac\nexit $rc\n' "$real_git" "$stub" >"$stub/git"
  chmod +x "$stub/mktemp" "$stub/git"
  repo
  edit notify/x
  verdict "an unreadable temporary file -> true" true env -C "$REPO" PATH="$stub:$PATH" bash "$SCRIPT" HEAD~1
fi

# Outside a git repository.
REPO="$tmp/notgit"; mkdir -p "$REPO"
check "not a git repository -> true" true HEAD~1

echo
echo "docs-tooling-changed: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
