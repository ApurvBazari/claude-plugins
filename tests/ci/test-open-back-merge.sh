#!/usr/bin/env bash
# test-open-back-merge.sh — .github/scripts/open-back-merge.sh: when it opens the PR that merges main back
# into develop, when it doesn't, and what the PR says. Each case is a scratch repo whose `origin` is a local
# bare repo with a develop branch. `gh` is a stub that comes first on PATH, so the real one is never called.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/.github/scripts/open-back-merge.sh"
PASS=0; FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# The machine's git config and the CI run's own repo name must not reach a case.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
unset GITHUB_REPOSITORY

# gh logs each call to $STUB_LOG, one a line, with each argument quoted as bash would need it. A body file
# is logged by its name alone, and its text is kept in $tmp/body. `pr list` prints $GH_STUB_LIST (default an
# empty list); call number $GH_STUB_FAIL_AT fails, and a list that fails prints a list anyway, so only its
# exit code tells. `pr create` prints a link.
mkdir -p "$tmp/bin"
export STUB_LOG="$tmp/calls.log"
cat >"$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
line=gh; before=""
for arg in "$@"; do
  if [ "$before" = --body-file ]; then cp "$arg" "$STUB_BODY"; arg="${arg##*/}"; fi
  line="$line $(printf '%q' "$arg")"; before="$arg"
done
echo "$line" >>"$STUB_LOG"
if [ "$(grep -c '^gh ' "$STUB_LOG")" = "${GH_STUB_FAIL_AT:-}" ]; then
  if [ "$2" = list ]; then echo '[]'; fi
  echo "gh stub: HTTP 502" >&2; exit 1
fi
case "$1 $2" in
  "pr list") printf '%s' "${GH_STUB_LIST-[]}" ;;
  "pr create") echo "https://github.com/ApurvBazari/claude-plugins/pull/999" ;;
  *) echo "gh stub: unexpected call" >&2; exit 1 ;;
esac
STUB
chmod +x "$tmp/bin/gh"
export STUB_BODY="$tmp/body"
PATH="$tmp/bin:$PATH"

# --- fixtures ---

n=0
# fixture — $DIR has main one commit ahead of develop; origin has both branches. MAIN is main's tip.
fixture() {
  n=$((n + 1)); DIR="$tmp/r$n"; ORIGIN="$tmp/origin$n"
  git init -q --bare "$ORIGIN"
  git init -q "$DIR"
  git -C "$DIR" remote add origin "$ORIGIN"
  git -C "$DIR" commit -q --allow-empty -m base
  git -C "$DIR" push -q origin HEAD:refs/heads/develop 2>/dev/null
  git -C "$DIR" commit -q --allow-empty -m release
  git -C "$DIR" push -q origin HEAD:refs/heads/main 2>/dev/null
  MAIN="$(git -C "$DIR" rev-parse HEAD)"
  unset GH_STUB_LIST GH_STUB_FAIL_AT
}
# develop_has_main — develop on origin takes main's tip, as after the back-merge
develop_has_main() { git -C "$DIR" push -q origin "$MAIN:refs/heads/develop" 2>/dev/null; }

run() { # <args...> — sets OUT (stdout), ERR (stderr) and RC
  : >"$STUB_LOG"; rm -f "$STUB_BODY"
  OUT="$(cd "$DIR" && bash "$SCRIPT" "$@" 2>"$tmp/err")"; RC=$?
  ERR="$(cat "$tmp/err")"
}
report() { echo "rc=$RC, stdout=[$OUT], stderr=[$ERR], calls=[$(tr '\n' '|' <"$STUB_LOG")]"; }
creates() { grep -c '^gh pr create' "$STUB_LOG" || true; }
# said <label> <text> — the last run ended 0, made no create, and its stderr says the text
said() {
  if [ "$RC" -eq 0 ] && [ "$(creates)" = 0 ] && [[ "$ERR" == *"$2"* ]]; then pass "$1"; else fail "$1 ($(report))"; fi
}
# refused <label> <text> — the last run ended 1, made no create, and its stderr says the text
refused() {
  if [ "$RC" -eq 1 ] && [ "$(creates)" = 0 ] && [[ "$ERR" == *"$2"* ]]; then pass "$1"; else fail "$1 ($(report))"; fi
}
body_has() { # <label> <text...>
  local label="$1" text; shift
  for text in "$@"; do
    if ! grep -qF -- "$text" "$STUB_BODY" 2>/dev/null; then fail "$label: body lacks '$text' ($(cat "$STUB_BODY" 2>/dev/null))"; return; fi
  done
  pass "$label"
}

# --- usage ---

fixture
run
if [ "$RC" -eq 2 ] && [ ! -s "$STUB_LOG" ]; then pass "no arguments -> 2"; else fail "no arguments ($(report))"; fi
run "$MAIN" "$tmp/x" extra
if [ "$RC" -eq 2 ] && [ ! -s "$STUB_LOG" ]; then pass "three arguments -> 2"; else fail "three arguments ($(report))"; fi

fixture
run "-x"
if [ "$RC" -eq 2 ] && [ ! -s "$STUB_LOG" ]; then pass "a sha that starts with - -> 2"; else fail "dash sha ($(report))"; fi

# --- develop already has it ---

fixture; develop_has_main
run "$MAIN"
said "develop contains the commit -> none needed, no create" "not needed"
if ! grep -q '^gh' "$STUB_LOG"; then pass "develop contains the commit -> gh not called"; else fail "gh was called ($(report))"; fi

# The clone still remembers develop at main's tip; origin has moved it back. Only a fresh, forced fetch sees that.
fixture; develop_has_main
git -C "$ORIGIN" update-ref refs/heads/develop "$(git -C "$DIR" rev-parse HEAD~1)"
run "$MAIN"
if [ "$RC" -eq 0 ] && [ "$(creates)" = 1 ]; then pass "develop moved back on origin -> judged from the fresh fetch"; else fail "stale develop ($(report))"; fi

# --- it doesn't ---

fixture
printf 'published aa-v1.2.0\npublished bb-v2.0.0\n' >"$tmp/pub$n"
run "$MAIN" "$tmp/pub$n"
want="gh pr create --repo ApurvBazari/claude-plugins --base develop --head main --title Merge\\ main\\ into\\ develop\\ after\\ the\\ release --body-file body.md"
if [ "$RC" -eq 0 ] && [[ "$ERR" == *"opened: https://github.com/ApurvBazari/claude-plugins/pull/999"* ]]; then pass "opens the PR and says so"; else fail "opens ($(report))"; fi
if [ "$(creates)" = 1 ] && grep -qxF "$want" "$STUB_LOG"; then pass "one create, base develop, head main, title starts Merge main into develop"; else fail "create call ($(report))"; fi
if [ "$(sed -n 1p "$STUB_LOG")" = "gh pr list --repo ApurvBazari/claude-plugins --state open --base develop --head main --limit 1000 --json number\\,isCrossRepository" ]; then pass "lists open PRs from main to develop, with a limit"; else fail "list call ($(report))"; fi
body_has "body: tags, Approve, merge commit, never squash" "aa-v1.2.0" "bb-v2.0.0" "Approve" "merge commit" "never squash"
step1="$(grep -n '^1\. Approve the checks\. ' "$STUB_BODY" | cut -d: -f1)"
step2="$(grep -nxF '2. Merge it with a merge commit, never squash. A squash makes main and develop lose their shared history, and the next release opens another pull request like this one.' "$STUB_BODY" | cut -d: -f1)"
if [ -n "$step1" ] && [ -n "$step2" ] && [ "$step1" -lt "$step2" ] && grep -qF '"Approve workflows to run"' "$STUB_BODY"; then pass "body: step 1 approves (with the button's label), then step 2 merges"; else fail "body steps ($(cat "$STUB_BODY"))"; fi
if [ "$(tail -n 1 "$STUB_BODY")" != "" ] && ! grep -qiE 'generated with|co-authored' "$STUB_BODY"; then pass "body: ends without a signature line"; else fail "body ends with a signature"; fi

fixture
run "$MAIN"
body_has "no published file: the body says no versions were published" "This run published no versions" "Approve"
fixture; : >"$tmp/empty$n"
run "$MAIN" "$tmp/empty$n"
if [ "$RC" -eq 0 ] && [ "$(creates)" = 1 ]; then body_has "empty published file: the body says no versions were published" "This run published no versions"; else fail "empty file ($(report))"; fi

GITHUB_REPOSITORY=o/r run "$MAIN"
if grep -q -- '--repo o/r' "$STUB_LOG" && ! grep -q 'ApurvBazari' "$STUB_LOG"; then pass "GITHUB_REPOSITORY picks the repo"; else fail "repo ($(report))"; fi

# --- a PR is open already ---

fixture; export GH_STUB_LIST='[{"number":41,"isCrossRepository":false}]'
run "$MAIN"
said "an open PR from this repo -> already open, no create" "already open: #41"

fixture; export GH_STUB_LIST='[{"number":7,"isCrossRepository":true}]'
run "$MAIN"
if [ "$RC" -eq 0 ] && [ "$(creates)" = 1 ]; then pass "only a fork's PR from a branch called main -> create"; else fail "fork PR ($(report))"; fi

fixture; export GH_STUB_LIST='[{"number":7,"isCrossRepository":true},{"number":8,"isCrossRepository":false}]'
run "$MAIN"
said "a fork's PR and ours -> already open, ours" "already open: #8"

# --- looking failed ---

fixture; export GH_STUB_FAIL_AT=1
run "$MAIN"
refused "gh pr list fails -> 1, no create" "cannot list"
fixture; export GH_STUB_LIST=''
run "$MAIN"
refused "gh pr list prints nothing -> 1, no create" "empty"
for bad in 'not json' '{"number":1}' '[{"number":1}]' '[{"number":1,"isCrossRepository":"no"}]' '[1]'; do
  fixture; export GH_STUB_LIST="$bad"
  run "$MAIN"
  refused "gh pr list prints '$bad' -> 1, no create" "cannot read"
done
fixture; export GH_STUB_FAIL_AT=2
run "$MAIN"
if [ "$RC" -eq 1 ] && [[ "$ERR" == *"cannot open"* ]]; then pass "gh pr create fails -> 1"; else fail "create fails ($(report))"; fi

fixture; git -C "$DIR" remote set-url origin "$tmp/nowhere"
run "$MAIN"
refused "the fetch fails -> 1, no create" "cannot fetch"
fixture; git -C "$DIR" push -q origin --delete develop 2>/dev/null
run "$MAIN"
refused "origin has no develop -> 1, no create" "cannot fetch"
fixture
run 0000000000000000000000000000000000000000
refused "a commit git can't find -> 1, no create" "can't find"

# git exits other than 0 or 1 from merge-base are errors, never "not contained"
fixture
mkdir -p "$tmp/gitbin"
cat >"$tmp/gitbin/git" <<STUB
#!/usr/bin/env bash
if [ "\${1:-}" = merge-base ]; then exit 128; fi
exec "$(command -v git)" "\$@"
STUB
chmod +x "$tmp/gitbin/git"
PATH="$tmp/gitbin:$PATH" run "$MAIN"
refused "merge-base fails with 128 -> 1, no create" "cannot tell"

# --- the published file ---

fixture
run "$MAIN" "$tmp/missing"
refused "a named file that doesn't exist -> 1, no create" "doesn't exist"
for bad in 'published' 'published a b' 'Published aa-v1' 'aa-v1.2.0' 'published aa-v1;rm' '' ; do
  fixture; printf 'published aa-v1.2.0\n%s\npublished bb-v2.0.0\n' "$bad" >"$tmp/pub$n"
  run "$MAIN" "$tmp/pub$n"
  refused "a line '$bad' -> 1 before anything is created" "isn't 'published <tag>'"
done
fixture; printf 'published aa-v1.2.0' >"$tmp/pub$n"
run "$MAIN" "$tmp/pub$n"
if [ "$RC" -eq 0 ] && [ "$(creates)" = 1 ]; then body_has "a last line without a newline is read" "aa-v1.2.0"; else fail "no trailing newline ($(report))"; fi

echo
echo "open-back-merge: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
