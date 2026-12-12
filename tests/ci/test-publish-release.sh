#!/usr/bin/env bash
# test-publish-release.sh — .github/scripts/publish-release.sh: which versions still need a tag or a
# Release, which Release would be Latest, the notes, and what --publish makes of it all. Each case is a
# scratch repo with two plugins, aa 1.2.0 and bb 2.0.0 in that order, and a local bare repo as `origin`.
# `gh` is a stub that comes first on PATH, so the real one is never called.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/.github/scripts/publish-release.sh"
PASS=0; FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# The machine's git config and the CI run's own repo name must not reach a case.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
unset GITHUB_REPOSITORY NOTES_DIR

# Both stubs log calls to $STUB_LOG, one a line. An argument with a space in it is logged in single quotes.
#
# gh keeps its Releases in $GH_STATE: a create adds one, and later lists show it. Like the real one, it
# refuses a tag that origin lacks, a second Release for a tag, and Latest for a prerelease, and it prints a
# link on stdout. $GH_STUB_PRERELEASE is the tag of the one prerelease. A notes file is logged by its name alone, and kept. Call number $GH_STUB_FAIL_AT fails; a
# list that fails still prints an empty one, so only its exit code tells. $GH_STUB_ANSWER, when set, is what
# a list prints.
#
# git logs ls-remote, tag and push, without the -c and -C options before them, and runs the real git. When
# $GIT_STUB_TAGS is set, it is the answer to `ls-remote --tags`.
mkdir -p "$tmp/bin"
export STUB_LOG="$tmp/calls.log"
cat >"$tmp/bin/log-call" <<'STUB'
#!/usr/bin/env bash
line="$1"; shift
for arg in "$@"; do
  case "$arg" in *' '*) arg="'$arg'" ;; esac
  line="$line $arg"
done
echo "$line" >>"$STUB_LOG"
STUB
cat >"$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
args=(); notes=""; before=""
for arg in "$@"; do
  if [ "$before" = --notes-file ]; then notes="$arg"; arg="${arg##*/}"; fi
  args+=("$arg"); before="$arg"
done
log-call gh "${args[@]}"
no() { echo "gh stub: $1" >&2; exit 1; }
if [ "$(grep -c '^gh ' "$STUB_LOG")" = "${GH_STUB_FAIL_AT:-}" ]; then
  if [ "$2" = list ]; then echo '[]'; fi
  no "HTTP 502"
fi
case "$1 $2" in
  "release list")
    if [ -n "${GH_STUB_ANSWER+set}" ]; then printf '%s' "$GH_STUB_ANSWER"; else jq -Rnc --arg pre "${GH_STUB_PRERELEASE:-}" '[inputs | {tagName: ., isPrerelease: (. == $pre)}]' "$GH_STATE/releases"; fi ;;
  "release create")
    git --git-dir="$ORIGIN" show-ref --verify --quiet "refs/tags/$3" || no "tag $3 doesn't exist in the repo"
    if grep -Fx -- "$3" "$GH_STATE/releases" >/dev/null; then no "a release with the same tag name already exists: $3"; fi
    echo "$3" >>"$GH_STATE/releases"; cp "$notes" "$GH_STATE/$3.md"
    echo "https://github.com/releases/tag/$3" ;;
  "release edit")
    grep -Fx -- "$3" "$GH_STATE/releases" >/dev/null || no "release not found"
    if [ "$3" = "${GH_STUB_PRERELEASE:-}" ]; then no "HTTP 422: Validation Failed"; fi
    echo "$3" >"$GH_STATE/latest"
    echo "https://github.com/releases/tag/$3" ;;
  *) no "unexpected call" ;;
esac
STUB
cat >"$tmp/bin/git" <<STUB
#!/usr/bin/env bash
args=("\$@")
while [ "\$#" -gt 0 ]; do case "\$1" in -c|-C) shift 2 ;; -*) shift ;; *) break ;; esac; done
case "\${1:-}" in
  ls-remote|tag|push) log-call git "\$@" ;;
esac
if [ "\${1:-} \${2:-}" = "ls-remote --tags" ] && [ -n "\${GIT_STUB_TAGS:-}" ]; then printf '%s\n' "\$GIT_STUB_TAGS"; exit 0; fi
exec "$(command -v git)" "\${args[@]}"
STUB
chmod +x "$tmp/bin/gh" "$tmp/bin/git" "$tmp/bin/log-call"
PATH="$tmp/bin:$PATH"

# --- fixtures ---

n=0
# fixture — a repo in $DIR with an older commit, $OLD, pushed to `origin`. The two changelogs are in the
# working tree, uncommitted, for the case to change before it calls `commit`. No tags, no Releases.
fixture() {
  n=$((n + 1)); DIR="$tmp/r$n"; NOTES="$tmp/notes$n"
  export ORIGIN="$tmp/origin$n" GH_STATE="$tmp/gh$n"
  mkdir -p "$DIR/.claude-plugin" "$DIR/aa" "$DIR/bb" "$GH_STATE"
  git init -q --bare "$ORIGIN"
  git -C "$DIR" init -q
  git -C "$DIR" remote add origin "$ORIGIN"
  commit "older work"; OLD="$HEAD_SHA"
  marketplace 1.2.0 2.0.0
  printf '# Changelog\n\n## 1.2.0 — 2026-01-02\n\n### Added\n- The aa news.\n' >"$DIR/aa/CHANGELOG.md"
  printf '# Changelog\n\n## 2.0.0 — 2026-01-02\n\n### Added\n- The bb news.\n' >"$DIR/bb/CHANGELOG.md"
  releases
}
marketplace() { # <aa version> <bb version>
  printf '{"plugins":[{"name":"aa","source":"./aa","version":"%s"},{"name":"bb","source":"./bb","version":"%s"}]}\n' \
    "$1" "$2" >"$DIR/.claude-plugin/marketplace.json"
}
commit() { # [message] — commit everything, with the message as it is, and push it
  git -C "$DIR" add -A
  git -C "$DIR" commit -q --allow-empty --cleanup=verbatim -m "${1:-work}"
  git -C "$DIR" push -q origin HEAD:refs/heads/main 2>/dev/null
  HEAD_SHA="$(git -C "$DIR" rev-parse HEAD)"
}
# origin_tag <tag> <commit> — an annotated tag that only `origin` has. light_tag makes a lightweight one.
origin_tag() { git -C "$DIR" tag -a -m "$1" "$1" "$2"; push_tag "$1"; }
light_tag() { git -C "$DIR" tag "$1" "$2"; push_tag "$1"; }
push_tag() { git -C "$DIR" push -q origin "refs/tags/$1" 2>/dev/null; git -C "$DIR" tag -d "$1" >/dev/null; }
releases() { # <tag...> — the Releases that exist
  if [ "$#" -gt 0 ]; then printf '%s\n' "$@"; fi >"$GH_STATE/releases"
}

# --- running and judging ---

run() { # <args...> — sets OUT (stdout), ERR (stderr) and RC
  : >"$STUB_LOG"
  OUT="$(cd "$DIR" && bash "$SCRIPT" "$@" 2>"$tmp/err")"; RC=$?
  ERR="$(cat "$tmp/err")"
}
report() { echo "rc=$RC, stdout=[$OUT], stderr=[$ERR]"; }
# prints <label> <line...> — the last run ended 0, printed exactly these lines and nothing on stderr
prints() {
  local label="$1"; shift
  if [ "$RC" -eq 0 ] && [ "$OUT" = "$(printf '%s\n' "$@")" ] && [ -z "$ERR" ]; then pass "$label"; else fail "$label ($(report))"; fi
}
# latest_is <label> <tag> — the last run ended 0 and its last line names this tag
latest_is() {
  if [ "$RC" -eq 0 ] && [ "$(printf '%s\n' "$OUT" | tail -n 1)" = "latest $2" ]; then pass "$1"; else fail "$1 (want latest $2; $(report))"; fi
}
# refuses <label> <text...> — the last run ended 1 with nothing on stdout, and stderr has every text
refuses() {
  local label="$1" text; shift
  if [ "$RC" -ne 1 ] || [ -n "$OUT" ]; then fail "$label ($(report))"; return; fi
  for text in "$@"; do
    case "$ERR" in *"$text"*) ;; *) fail "$label: stderr lacks '$text' ($(report))"; return ;; esac
  done
  pass "$label"
}
# footer <plugin> — what every notes file ends with, as on the handoff-v1.1.2 Release
footer() {
  cat <<EOF

---

**Install**

\`\`\`
claude plugin marketplace add ApurvBazari/claude-plugins
claude plugin install $1@apurvbazari-plugins
\`\`\`

**Already installed:** run \`claude plugin marketplace update apurvbazari-plugins\`, then \`claude plugin update $1@apurvbazari-plugins\`, and restart Claude Code.

Full history: [\`$1/CHANGELOG.md\`](https://github.com/ApurvBazari/claude-plugins/blob/main/$1/CHANGELOG.md) · Docs: [apurvbazari.github.io/claude-plugins/$1](https://apurvbazari.github.io/claude-plugins/$1/)
EOF
}
# notes_are <label> <plugin> <tag> — plans with NOTES_DIR set; the tag's notes are stdin and the footer
notes_are() {
  { cat; footer "$2"; } >"$tmp/want"
  NOTES_DIR="$NOTES" run --plan
  if [ "$RC" -ne 0 ] || [ ! -f "$NOTES/$3.md" ]; then fail "$1: no notes ($(report))"; return; fi
  if cmp -s "$tmp/want" "$NOTES/$3.md"; then pass "$1"; else fail "$1
$(diff "$tmp/want" "$NOTES/$3.md")"; fi
}

# --- usage ---

fixture; commit
for args in "" "--publish" "--publish --title x" "--publish --commit" "--publish --check" "--check --plan" "--check --commit HEAD" "--check --title x" "--plan --commit" "--plan --title" "--plan extra" "--bogus"; do
  # shellcheck disable=SC2086  # each entry is several arguments
  run $args
  if [ "$RC" -eq 2 ] && [ -z "$OUT" ] && [ ! -s "$STUB_LOG" ]; then pass "bad usage '$args' -> 2"; else fail "bad usage '$args' ($(report))"; fi
done
run --plan --commit ""
if [ "$RC" -eq 2 ] && [ -z "$OUT" ]; then pass "an empty --commit -> 2, never HEAD"; else fail "an empty --commit ($(report))"; fi
run --publish --commit ""
if [ "$RC" -eq 2 ] && [ -z "$OUT" ] && [ ! -s "$STUB_LOG" ]; then pass "publish: an empty --commit -> 2"; else fail "publish: an empty --commit ($(report))"; fi

# --- --check ---

fixture
run --check
if [ "$RC" -eq 0 ] && [ ! -s "$STUB_LOG" ]; then pass "check: a section with text for each plugin -> 0, with no lookup"; else fail "check: clean fixture ($(report))"; fi

# From a folder that is no git repository, so it needs neither git nor gh.
mkdir -p "$tmp/plain"; cp -R "$DIR/.claude-plugin" "$DIR/aa" "$DIR/bb" "$tmp/plain/"; DIR="$tmp/plain"
run --check
[ "$RC" -eq 0 ] && pass "check: works outside a git repository" || fail "check: outside a git repository ($(report))"

fixture; marketplace 1.2.0 2.1.0
run --check
refuses "check: no section for the current version -> 1" "bb 2.1.0"
case "$ERR" in *"aa 1.2.0"*) fail "check: names a plugin that is fine ($ERR)" ;; *) pass "check: names only the plugin at fault" ;; esac

fixture; marketplace 1.3.0 2.1.0
run --check
refuses "check: two plugins at fault are both named" "aa 1.3.0" "bb 2.1.0"

fixture; printf '# Changelog\n\n## 1.2.0 — 2026-01-02\n\n  \t\n\n## 1.1.0 — 2026-01-01\n- Old news.\n' >"$DIR/aa/CHANGELOG.md"
run --check; refuses "check: a section of blank lines -> 1" "aa 1.2.0"

fixture; printf '## 1.2.0 — 2026-01-02\n\n### Added\n\n### Fixed\n' >"$DIR/aa/CHANGELOG.md"
run --check; refuses "check: a section of bare subheadings -> 1" "aa 1.2.0"

fixture; printf '## 1.2.0\n- News.\n' >"$DIR/aa/CHANGELOG.md"
run --check; refuses "check: a heading without a date -> 1" "aa 1.2.0"

fixture; printf '## 1.2.01 — 2026-01-02\n- News.\n\n## 1.2 — 2026-01-01\n- Old news.\n' >"$DIR/aa/CHANGELOG.md"
run --check; refuses "check: 1.2.01 and 1.2 are not 1.2.0" "aa 1.2.0"

fixture; marketplace 1.10 2.0.0; printf '## 1.1 — 2026-01-02\n- News.\n' >"$DIR/aa/CHANGELOG.md"
run --check; refuses "check: 1.1 is not 1.10" "aa 1.10"

# A second heading for the current version would end its section early, and the rest would go unannounced.
for second in '## 1.2.0 — 2026-01-02' '## 1.2.0 migration notes' '## [1.2.0](https://example.com)' '## 1.2.0'; do
  fixture; printf '# Changelog\n\n## 1.2.0 — 2026-01-02\n- News.\n\n%s\n- More news.\n' "$second" >"$DIR/aa/CHANGELOG.md"; commit
  run --check; refuses "check: a second heading '$second' -> 1" "aa 1.2.0" "lines 3, 6"
  origin_tag aa-v1.2.0 "$OLD"; run --plan; refuses "plan: a second heading '$second' -> 1" "aa 1.2.0" "lines 3, 6"
done
fixture; printf '## 1.2.0 — 2026-01-02\n\n## 1.2.0 — 2026-01-02\n- News.\n' >"$DIR/aa/CHANGELOG.md"
run --check; refuses "check: a second heading counts when the first section is empty" "aa 1.2.0" "lines 1, 3"

fixture; printf '# Changelog\n\n```\n## 1.2.0\n- An example.\n```\n' >"$DIR/aa/CHANGELOG.md"
run --check; refuses "check: a heading inside a code block is not a section" "aa 1.2.0" "no section"

fixture; printf '## 1.2.0 — 2026-01-02\n- News.\n\n```\nnever closed\n' >"$DIR/aa/CHANGELOG.md"
run --check; refuses "check: a code block that never closes -> 1" "aa/CHANGELOG.md" "line 4"

# The older section's own code block would close this one, so it would look closed.
fixture; printf '## 1.2.0 — 2026-01-02\n- News.\n\n```\nnever closed\n\n## 1.1.0 — 2026-01-01\n```\nold\n```\n```\nold\n' >"$DIR/aa/CHANGELOG.md"
run --check; refuses "check: a release heading inside a code block -> 1" "aa/CHANGELOG.md" "line 7" "line 4"

# The notes of a Release hold 120000 characters at most. An em dash is one character and three bytes.
limit=120000
fill() { printf '%*s' "$1" '' | sed 's/ /—/g'; } # <count>
room=$((limit - $(footer aa | jq -Rs length) - 1)) # what is left beside the footer and a line end
fixture; printf '## 1.2.0 — 2026-01-02\n%s\n' "$(fill "$room")" >"$DIR/aa/CHANGELOG.md"; commit
run --check; [ "$RC" -eq 0 ] && pass "check: notes of $limit characters fit" || fail "check: notes of $limit characters (rc=$RC, stderr=[$ERR])"
run --plan; latest_is "plan: notes of $limit characters fit" aa-v1.2.0
printf '## 1.2.0 — 2026-01-02\n%s\n' "$(fill $((room + 1)))" >"$DIR/aa/CHANGELOG.md"; commit
run --check; refuses "check: one character more -> 1" "aa 1.2.0" "$((limit + 1))" "$limit"
NOTES_DIR="$NOTES" run --plan; refuses "plan: one character more -> 1" "aa 1.2.0" "$((limit + 1))" "$limit"
[ ! -e "$NOTES" ] && pass "plan: notes that are too long are not written" || fail "plan: wrote $(ls "$NOTES")"
fixture; origin_tag aa-v1.1.0 "$OLD"
printf '## 1.2.0 — 2026-01-03\n%s\n\n## 1.1.1 — 2026-01-02\n%s\n\n## 1.1.0 — 2026-01-01\n- Old.\n' "$(fill 70000)" "$(fill 70000)" >"$DIR/aa/CHANGELOG.md"; commit
run --check; [ "$RC" -eq 0 ] && pass "check: judges the current section alone" || fail "check: two long sections (rc=$RC, stderr=[$ERR])"
run --plan; refuses "plan: two sections that are too long together -> 1" "aa 1.2.0" "$limit"

fixture; rm "$DIR/aa/CHANGELOG.md"
run --check; refuses "check: no changelog at all -> 1" "aa 1.2.0"

fixture; echo '{"plugins":[]}' >"$DIR/.claude-plugin/marketplace.json"
run --check; refuses "check: an empty marketplace -> 1" "marketplace.json"
: >"$DIR/.claude-plugin/marketplace.json"
run --check; refuses "check: a marketplace file with nothing in it -> 1" "marketplace.json"
echo '{"plugins":[{"name":"aa","source":"./aa"}]}' >"$DIR/.claude-plugin/marketplace.json"
run --check; refuses "check: a plugin without a version -> 1" "marketplace.json"
echo '{"plugins":[{"name":"../aa","source":"./aa","version":"1.2.0"}]}' >"$DIR/.claude-plugin/marketplace.json"
run --check; refuses "check: a plugin name that can't go in a tag -> 1" "../aa"

# --- --plan: the lines ---

fixture; commit; run --plan
prints "plan: no tag, no Release -> create" "create aa-v1.2.0" "create bb-v2.0.0" "latest aa-v1.2.0"
if [ "$(sort "$STUB_LOG")" = "gh release list --repo ApurvBazari/claude-plugins --exclude-drafts --limit 1000 --json tagName,isPrerelease
git ls-remote --tags origin" ]; then pass "plan: one gh call and one ls-remote"; else fail "plan: calls were: $(cat "$STUB_LOG")"; fi
GITHUB_REPOSITORY=someone/fork run --plan
grep -F -- '--repo someone/fork ' "$STUB_LOG" >/dev/null && pass "plan: GITHUB_REPOSITORY names the repo" || fail "plan: GITHUB_REPOSITORY ignored ($(cat "$STUB_LOG"))"

fixture; commit; origin_tag aa-v1.2.0 "$OLD"; run --plan
prints "plan: a tag without a Release -> release-only" "release-only aa-v1.2.0" "create bb-v2.0.0" "latest aa-v1.2.0"

fixture; commit; origin_tag aa-v1.2.0 "$OLD"; releases aa-v1.2.0; run --plan
prints "plan: a tag and a Release -> exists, and not a candidate on another commit" "exists aa-v1.2.0" "create bb-v2.0.0" "latest bb-v2.0.0"

fixture; commit; origin_tag aa-v1.2.01 "$OLD"; origin_tag xaa-v1.2.0 "$OLD"; releases aa-v1.2.01 xaa-v1.2.0; run --plan
prints "plan: a longer tag name is another tag" "create aa-v1.2.0" "create bb-v2.0.0" "latest aa-v1.2.0"

fixture; commit; releases aa-v1.2.0; run --plan
refuses "plan: a Release whose tag is missing -> 1" "aa-v1.2.0"

fixture; commit; git -C "$DIR" tag aa-v1.2.0; run --plan
prints "plan: a tag that only this clone has doesn't count" "create aa-v1.2.0" "create bb-v2.0.0" "latest aa-v1.2.0"

fixture; commit; origin_tag aa-v1.2.0 "$OLD"; releases aa-v1.2.0
git clone -q --depth 1 "file://$ORIGIN" --branch main "$tmp/shallow" 2>/dev/null; DIR="$tmp/shallow"; run --plan
prints "plan: works in a shallow clone" "exists aa-v1.2.0" "create bb-v2.0.0" "latest bb-v2.0.0"

# The plan describes the commit, not the working tree or HEAD.
fixture; commit; first="$HEAD_SHA"
marketplace 1.3.0 2.0.0; printf '## 1.3.0 — 2026-01-03\n- Newer.\n' >"$DIR/aa/CHANGELOG.md"; commit
run --plan --commit "$first"
prints "plan: --commit reads that commit's versions" "create aa-v1.2.0" "create bb-v2.0.0" "latest aa-v1.2.0"
marketplace 9.9.9 9.9.9; run --plan
prints "plan: uncommitted changes don't count" "create aa-v1.3.0" "create bb-v2.0.0" "latest aa-v1.3.0"
run --plan --commit no-such-commit
refuses "plan: an unknown commit -> 1" "no-such-commit"

# --- --plan: Latest ---

fixture; commit
latest() { run --plan --title "$2"; latest_is "latest: $1" "$3"; } # <label> <title> <want>
latest "the first plugin the title names" "Release: bb 2.0.0, aa 1.2.0" bb-v2.0.0
latest "marketplace order when the title names none" "Release: fixes" aa-v1.2.0
latest "not inside a longer word" "Release: aardvark notes, bb 2.0.0" bb-v2.0.0
latest "not at the end of a longer word" "Release: baa, bb 2.0.0" bb-v2.0.0
latest "not in a hyphenated word" "Release: aa-tools and pre-aa, bb 2.0.0" bb-v2.0.0
latest "a name before a comma" "Release: bb, aa" bb-v2.0.0
latest "a name before a colon" "bb: fixes for aa" bb-v2.0.0
latest "a name at the very end" "Release: bb" bb-v2.0.0
latest "a name in brackets" "Release (bb 2.0.0), aa" bb-v2.0.0
latest "a name with another case is a different word" "AA notes, bb 2.0.0" bb-v2.0.0

# The title is data, from the flag and from the commit message alike. Read as a printf format, the first
# one here would name aa.
latest "a title is no printf format" 'Release: \x61\x61 %s, bb 2.0.0' bb-v2.0.0
# shellcheck disable=SC2016  # the title holds shell code on purpose
hostile='Release: $(touch pwned) "bb" `touch pwned` %s%n \n * ; touch pwned'
run --plan --title "$hostile"
latest_is "latest: shell code in --title is only text" bb-v2.0.0
commit "Merge pull request #1 from x/develop

$hostile"
run --plan
latest_is "latest: shell code in the commit message is only text" bb-v2.0.0
[ -z "$(find "$tmp" -name 'pwned*')" ] && pass "latest: the title ran nothing" || fail "latest: the title ran as code"

fixture; commit; origin_tag aa-v1.2.0 "$OLD"; origin_tag bb-v2.0.0 "$OLD"; releases aa-v1.2.0 bb-v2.0.0
run --plan --title "Release: bb 2.0.0"
prints "latest: none when every version is out on another commit" "exists aa-v1.2.0" "exists bb-v2.0.0" "latest none"

fixture; commit; origin_tag bb-v2.0.0 "$HEAD_SHA"; releases bb-v2.0.0
run --plan --title "Release: bb 2.0.0, aa 1.2.0"
prints "latest: a half-done release picks the same plugin again" "create aa-v1.2.0" "exists bb-v2.0.0" "latest bb-v2.0.0"
run --plan --commit "$(git -C "$DIR" rev-parse --short HEAD)" --title "Release: bb 2.0.0, aa 1.2.0"
latest_is "latest: a short --commit is the same commit" bb-v2.0.0

fixture; commit; light_tag bb-v2.0.0 "$HEAD_SHA"; releases bb-v2.0.0
run --plan --title "Release: bb 2.0.0, aa 1.2.0"
latest_is "latest: a lightweight tag on this commit counts" bb-v2.0.0

fixture; commit; origin_tag bb-v2.0.0 "$OLD"
run --plan --title "Release: bb 2.0.0, aa 1.2.0"
prints "latest: a missing Release counts wherever its tag points" "create aa-v1.2.0" "release-only bb-v2.0.0" "latest bb-v2.0.0"

fixture; commit; origin_tag aa-v1.2.0 "$OLD"; releases aa-v1.2.0
run --plan --title "Release: aa 1.2.0, bb 2.0.0"
latest_is "latest: a plugin this release doesn't ship is passed over" bb-v2.0.0

# Without --title, the title comes from the commit.
fixture; commit "$(printf 'Merge pull request #7 from x/aa\n\n  \n\nRelease: bb 2.0.0')"
run --plan; latest_is "title: a merge commit's first body line with text" bb-v2.0.0
run --plan --title "Release: aa"; latest_is "title: --title wins over the commit" aa-v1.2.0
fixture; commit "Release bb 2.0.0 (#8)

Also aa 1.2.0."
run --plan; latest_is "title: any other commit's subject" bb-v2.0.0
run --plan --title ""; latest_is "title: an empty --title names none, whatever the commit says" aa-v1.2.0
fixture; commit "Merge pull request #8 from x/develop

Release: fixes
bb 2.0.0 is one of them."
run --plan; latest_is "title: the rest of a merge commit's body doesn't count" aa-v1.2.0

# GitHub signs its merge commits, and a clone can be set to show signatures in the log. The gpg here is a stub.
cat >"$tmp/bin/gpg-stub" <<'STUB'
#!/bin/sh
case "$*" in
  *--verify*) echo "gpg: Signature made by aa" >&2; echo "[GNUPG:] GOODSIG 1 aa" ;;
  *) cat >/dev/null; echo "[GNUPG:] SIG_CREATED " >&2; printf -- '-----BEGIN PGP SIGNATURE-----\n\nx\n-----END PGP SIGNATURE-----\n' ;;
esac
STUB
chmod +x "$tmp/bin/gpg-stub"
fixture; git -C "$DIR" config gpg.program "$tmp/bin/gpg-stub"; git -C "$DIR" config commit.gpgSign true; git -C "$DIR" config log.showSignature true
commit "Merge pull request #9 from x/develop

Release: bb 2.0.0"
case "$(git -C "$DIR" log -1 --format=%s)" in "gpg: Signature made by aa"*) ;; *) fail "title: the fixture's commit shows no signature" ;; esac
run --plan; latest_is "title: a signature isn't part of it" bb-v2.0.0

fixture; commit "Merge pull request #9 from x/bb"
run --plan; latest_is "title: a merge commit without a body names none" aa-v1.2.0

# --- --plan: a lookup that fails is never "doesn't exist" ---

fixture; commit
GH_STUB_FAIL_AT=1 NOTES_DIR="$NOTES" run --plan; refuses "lookup: gh fails -> 1" "Releases"
[ ! -e "$NOTES" ] && pass "lookup: a failed plan writes no notes" || fail "lookup: a failed plan wrote $(ls "$NOTES")"
for answer in '' 'not json' '{"message":"Not Found"}' '[{"name":"aa"}]' '["aa-v1.2.0"]' '[{"tagName":null,"isPrerelease":false}]' '[{"tagName":"aa-v1.2.0"}]' '[{"tagName":"aa-v1.2.0","isPrerelease":"no"}]' '[][]'; do
  GH_STUB_ANSWER="$answer" run --plan; refuses "lookup: gh answers '$answer' -> 1" "Releases"
done
many() { jq -nc --argjson n "$1" '[range($n) | {tagName: "xx-v\(.)", isPrerelease: false}]'; } # <count>
GH_STUB_ANSWER="$(many 1000)" run --plan; refuses "lookup: gh lists 1000 Releases, so maybe not all -> 1" "Releases" "1000"
GH_STUB_ANSWER="$(many 999)" run --plan; latest_is "lookup: gh lists 999 Releases" aa-v1.2.0
git -C "$DIR" remote set-url origin "$tmp/gone"
run --plan; refuses "lookup: origin can't be reached -> 1" "tags"
fixture; commit
for answer in 'warning: redirected' 'abc123	refs/tags/aa-v1.2.0' "$OLD	refs/heads/aa-v1.2.0"; do
  GIT_STUB_TAGS="$answer" run --plan; refuses "lookup: ls-remote answers '$answer' -> 1" "tags"
done
rm "$DIR/bb/CHANGELOG.md"; commit
run --plan; refuses "plan: a version to publish without a section -> 1" "bb 2.0.0"
origin_tag bb-v2.0.0 "$OLD"; releases bb-v2.0.0; run --plan
prints "plan: a version that is already out needs no section" "create aa-v1.2.0" "exists bb-v2.0.0" "latest aa-v1.2.0"

# --- the notes ---

history='# Changelog

## 1.2.0 — 2026-01-03

### Added
- The aa news.

### Fixed
- A fix.


## 1.1.1 — 2026-01-02

- The skipped fix.

## 1.1.0 — 2026-01-01

- Old news.

## 1.0.0 — 2025-01-01

- Ancient news.
'
current='### Added
- The aa news.

### Fixed
- A fix.'

fixture; printf '%s' "$history" >"$DIR/aa/CHANGELOG.md"; commit; origin_tag aa-v1.1.1 "$OLD"
notes_are "notes: the last version is tagged -> this section, without its heading" aa aa-v1.2.0 <<EOF
$current
EOF
[ "$(ls "$NOTES")" = "aa-v1.2.0.md
bb-v2.0.0.md" ] && pass "notes: one file for each version to publish" || fail "notes: files are $(ls "$NOTES")"

fixture; printf '%s' "$history" >"$DIR/aa/CHANGELOG.md"; commit; origin_tag aa-v1.1.0 "$OLD"; origin_tag aa-v1.1.10 "$OLD"; origin_tag bb-v1.1.1 "$OLD"
notes_are "notes: a version that was never tagged -> both sections with their headings" aa aa-v1.2.0 <<EOF
## 1.2.0 — 2026-01-03

$current


## 1.1.1 — 2026-01-02

- The skipped fix.
EOF

fixture; printf '%s' "$history" >"$DIR/aa/CHANGELOG.md"; commit
notes_are "notes: no earlier tag -> this section only" aa aa-v1.2.0 <<EOF
$current
EOF

fixture; printf '%s' "$history" >"$DIR/aa/CHANGELOG.md"; commit; origin_tag aa-v1.2.0 "$OLD"; origin_tag aa-v1.1.1 "$OLD"
notes_are "notes: the version's own tag doesn't cut them" aa aa-v1.2.0 <<EOF
$current
EOF

fixture; commit; origin_tag aa-v1.2.0 "$OLD"; releases aa-v1.2.0
NOTES_DIR="$NOTES" run --plan
[ "$(ls "$NOTES")" = "bb-v2.0.0.md" ] && pass "notes: none for a version that is already out" || fail "notes: files are $(ls "$NOTES")"

# What can be left in NOTES_DIR: files that were there before, and after a failed write the ones already written.
fixture; commit; mkdir -p "$NOTES/bb-v2.0.0.md"; echo old >"$NOTES/aa-v1.1.0.md"
NOTES_DIR="$NOTES" run --plan; refuses "notes: a file that can't be written -> 1" "$NOTES"
if [ -f "$NOTES/aa-v1.2.0.md" ] && [ "$(cat "$NOTES/aa-v1.1.0.md")" = old ]; then pass "notes: files already there or already written stay"; else fail "notes: files are $(ls "$NOTES")"; fi

# The two older heading styles in the real changelogs end a section, and their tags count.
for old in '## 1.1.0' '## [1.1.0](https://example.com/compare/a...b) (2025-01-01)'; do
  fixture; printf '## 1.2.0 — 2026-01-03\n- News.\n\n%s\n- Old news.\n' "$old" >"$DIR/aa/CHANGELOG.md"; commit; origin_tag aa-v1.1.0 "$OLD"
  notes_are "notes: '$old' ends the section above" aa aa-v1.2.0 <<EOF
- News.
EOF
  printf '## 1.2.0 — 2026-01-03\n- News.\n\n## 1.1.1 — 2026-01-02\n- Skipped.\n\n%s\n- Old news.\n' "$old" >"$DIR/aa/CHANGELOG.md"; commit
  notes_are "notes: the tag of '$old' is found" aa aa-v1.2.0 <<EOF
## 1.2.0 — 2026-01-03
- News.

## 1.1.1 — 2026-01-02
- Skipped.
EOF
done

# Headings inside a code block are text, whatever the fence looks like. 1.1.0 is tagged, so a heading
# that was read would cut the notes there. They are in the older style, because a release heading in the
# current style is refused there.
fenced() { # <label>, the section's text on stdin
  local body; body="$(cat)"
  fixture
  printf '## 1.2.0 — 2026-01-03\n\n%s\n\n## 1.1.1 — 2026-01-01\n\n- Old news.\n' "$body" >"$DIR/aa/CHANGELOG.md"
  commit; origin_tag aa-v1.1.0 "$OLD"; origin_tag aa-v1.1.1 "$OLD"
  notes_are "notes: $1" aa aa-v1.2.0 <<EOF
$body
EOF
}
fenced "a plain backtick fence" <<'EOF'
```
## not a heading

## 1.2.0
## 1.1.0
```
- After it.
EOF
fenced "a backtick fence with an info string" <<'EOF'
```markdown title="x"
## 1.1.0
```
- After it.
EOF
fenced "a tilde fence, plain and with an info string" <<'EOF'
~~~
```
## 1.1.0
~~~

~~~ md `x`
## 1.1.0
~~~
- After it.
EOF
fenced "a long fence around a short one" <<'EOF'
````md
```
## 1.1.0
```
## 1.1.0
````
- After it.
EOF
fenced "a closing fence has no info string and is barely indented" <<'EOF'
```
```bash
## 1.1.0
    ```
## 1.1.0
   ```
- After it.
EOF
fenced "fences inside a list, one of them on the bullet's line" <<'EOF'
- An example:
  ```bash
  ## a comment
  ```
- ```
  ## a comment
  ```
- After it.
EOF
fenced "inline code that starts a line is no fence" <<'EOF'
```inline``` code
- After it.
EOF

# --- --publish ---

# state — everything a publish could change: origin's refs, the Releases, Latest, and this clone's own tags
state() {
  git --git-dir="$ORIGIN" for-each-ref
  cat "$GH_STATE/releases" "$GH_STATE/latest" 2>/dev/null
  git -C "$DIR" for-each-ref refs/tags
}
publish() { # [args...] — publishes $HEAD_SHA, or the --commit given last
  BEFORE="$(state)"
  run --publish --commit "$HEAD_SHA" "$@"
}
# published <label> <exit code> [tag...] — how the last run ended, and that stdout names just these tags
published() {
  local label="$1" rc="$2" want=""; shift 2
  if [ "$#" -gt 0 ]; then want="$(printf 'published %s\n' "$@")"; fi
  if [ "$RC" -eq "$rc" ] && [ "$OUT" = "$want" ]; then pass "$label"; else fail "$label ($(report))"; fi
}
says() { # <label> <text...> — the last run's stderr has every text
  local label="$1" text; shift
  for text in "$@"; do
    case "$ERR" in *"$text"*) ;; *) fail "$label: stderr lacks '$text' ($(report))"; return ;; esac
  done
  pass "$label"
}
# unpublished <label> <text...> — the last run refused, for that reason, and changed nothing at all
unpublished() {
  refuses "$@"
  if [ "$(state)" = "$BEFORE" ] && ! grep -E '^(git (tag|push)|gh release (create|edit))' "$STUB_LOG" >/dev/null; then
    pass "$1: nothing written"
  else
    fail "$1: wrote something: $(cat "$STUB_LOG")"
  fi
}
# calls_are <label> — every call of the last run, in order, is on stdin. The functions below print them.
calls_are() {
  local want; want="$(cat)"
  if [ "$(cat "$STUB_LOG")" = "$want" ]; then pass "$1"; else fail "$1
$(diff <(printf '%s\n' "$want") "$STUB_LOG")"; fi
}
slug=ApurvBazari/claude-plugins
lookups() {
  echo "git ls-remote origin refs/heads/main"
  echo "git ls-remote --tags origin"
  echo "gh release list --repo $slug --exclude-drafts --limit 1000 --json tagName,isPrerelease"
}
tags() { echo "git tag -a $1-v$2 -m '$1 $2' $HEAD_SHA"; } # <plugin> <version>
pushes() { echo "git push --no-follow-tags origin refs/tags/$1-v$2:refs/tags/$1-v$2"; }
creates() { echo "gh release create $1-v$2 --repo $slug --verify-tag --title '$1 $2' --notes-file $1-v$2.md --latest=false"; }
marks() { echo "gh release edit $1 --repo $slug --latest"; } # <tag>
origin_has() { # <tag> — what the tag is on origin: its type, the commit, its message and who made it
  git --git-dir="$ORIGIN" for-each-ref --format='%(objecttype) %(*objectname) %(contents:subject) %(taggername)' "refs/tags/$1"
}

fixture; commit "Merge pull request #1 from x/develop

Release: bb 2.0.0, aa 1.2.0"
NOTES_DIR="$NOTES" run --plan
publish
published "publish: two new versions" 0 aa-v1.2.0 bb-v2.0.0
calls_are "publish: each tag, then its Release, and Latest last" <<EOF
$(lookups)
$(tags aa 1.2.0)
$(pushes aa 1.2.0)
$(creates aa 1.2.0)
$(tags bb 2.0.0)
$(pushes bb 2.0.0)
$(creates bb 2.0.0)
$(marks bb-v2.0.0)
EOF
if [ "$(origin_has aa-v1.2.0)" = "tag $HEAD_SHA aa 1.2.0 t" ] && [ "$(origin_has bb-v2.0.0)" = "tag $HEAD_SHA bb 2.0.0 t" ]; then
  pass "publish: origin has an annotated tag on the commit for each"
else fail "publish: origin has [$(origin_has aa-v1.2.0)] and [$(origin_has bb-v2.0.0)]"; fi
if cmp -s "$NOTES/aa-v1.2.0.md" "$GH_STATE/aa-v1.2.0.md" && cmp -s "$NOTES/bb-v2.0.0.md" "$GH_STATE/bb-v2.0.0.md"; then
  pass "publish: gh gets the notes that --plan writes"
else fail "publish: the notes differ from the plan's"; fi

publish
published "publish: again, with everything there" 0
calls_are "publish: a second run only marks Latest" <<EOF
$(lookups)
$(marks bb-v2.0.0)
EOF

fixture; commit; origin_tag aa-v1.2.0 "$OLD"; origin_tag bb-v2.0.0 "$OLD"; releases aa-v1.2.0 bb-v2.0.0
publish --title "Release: bb 2.0.0"
published "publish: nothing new in this release" 0
calls_are "publish: then Latest isn't touched either" <<EOF
$(lookups)
EOF

# A run that stops halfway says what it made, and the next one finishes the rest.
fixture; commit "Release bb 2.0.0, aa 1.2.0"
GH_STUB_FAIL_AT=3 publish
published "publish: the second Release fails -> 1, and stdout has the first" 1 aa-v1.2.0
says "publish: stderr names the Release that failed" "bb-v2.0.0"
calls_are "publish: it stops there, and marks nothing Latest" <<EOF
$(lookups)
$(tags aa 1.2.0)
$(pushes aa 1.2.0)
$(creates aa 1.2.0)
$(tags bb 2.0.0)
$(pushes bb 2.0.0)
$(creates bb 2.0.0)
EOF
publish
published "publish: the next run makes only the missing Release" 0 bb-v2.0.0
calls_are "publish: on the tag that is there, and marks the same Latest" <<EOF
$(lookups)
$(creates bb 2.0.0)
$(marks bb-v2.0.0)
EOF

fixture; commit
GH_STUB_FAIL_AT=2 publish
published "publish: the first Release fails -> 1, with nothing on stdout" 1
[ -z "$(origin_has bb-v2.0.0)" ] && pass "publish: the next plugin isn't started" || fail "publish: went on to bb after a failure"

# An existing tag stays where it is, and a Release goes on it.
fixture; commit; origin_tag aa-v1.2.0 "$OLD"; git -C "$DIR" tag aa-v1.2.0 "$HEAD_SHA"
there="$(git --git-dir="$ORIGIN" rev-parse refs/tags/aa-v1.2.0)"
publish
published "publish: a tag on another commit, without a Release" 0 aa-v1.2.0 bb-v2.0.0
says "publish: stderr says where the tag points" "aa-v1.2.0" "$OLD"
calls_are "publish: only the Release is made for it" <<EOF
$(lookups)
$(creates aa 1.2.0)
$(tags bb 2.0.0)
$(pushes bb 2.0.0)
$(creates bb 2.0.0)
$(marks aa-v1.2.0)
EOF
if [ "$(git --git-dir="$ORIGIN" rev-parse refs/tags/aa-v1.2.0)" = "$there" ] && [ "$(git -C "$DIR" rev-parse refs/tags/aa-v1.2.0)" = "$HEAD_SHA" ]; then
  pass "publish: the tag isn't moved, on origin or here"
else fail "publish: a tag moved"; fi

# A plan that fails writes nothing, whatever the reason.
fixture; rm "$DIR/bb/CHANGELOG.md"; commit
publish; unpublished "publish: no section for bb" "bb 2.0.0"
fixture; commit
GH_STUB_FAIL_AT=1 publish; unpublished "publish: gh can't list the Releases" "Releases"
GIT_STUB_TAGS=garbage publish; unpublished "publish: origin's tags can't be read" "tags"
releases bb-v2.0.0; publish; unpublished "publish: a Release without its tag" "bb-v2.0.0"

# Only the tip of main on origin, as origin says it.
fixture; commit; tip="$HEAD_SHA"
publish --commit "$OLD"; unpublished "tip: an older commit of main" "$OLD" "$tip"
git -C "$DIR" commit -q --allow-empty -m unmerged; HEAD_SHA="$(git -C "$DIR" rev-parse HEAD)"
git -C "$DIR" branch -f local-main; git -C "$DIR" update-ref refs/heads/main HEAD; git -C "$DIR" update-ref refs/remotes/origin/main HEAD
publish; unpublished "tip: a commit that only this clone calls main" "$HEAD_SHA" "$tip"
git -C "$DIR" remote set-url origin "$tmp/gone"
publish; unpublished "tip: origin can't be reached" "cannot look up main on origin"
git -C "$DIR" remote set-url origin "$ORIGIN"
git --git-dir="$ORIGIN" update-ref refs/heads/other "$tip"; git --git-dir="$ORIGIN" update-ref -d refs/heads/main
publish --commit "$tip"; unpublished "tip: origin has no main" "origin has no branch main"
fixture; commit; publish --commit "$(git -C "$DIR" rev-parse --short HEAD)"
published "tip: a short SHA of the tip" 0 aa-v1.2.0 bb-v2.0.0

# A tag that this clone has and origin doesn't.
fixture; commit; git -C "$DIR" tag -a -m "made by hand" bb-v2.0.0 "$HEAD_SHA"
publish; published "local tag: annotated and on the commit" 0 aa-v1.2.0 bb-v2.0.0
calls_are "local tag: it is pushed as it is" <<EOF
$(lookups)
$(tags aa 1.2.0)
$(pushes aa 1.2.0)
$(creates aa 1.2.0)
$(pushes bb 2.0.0)
$(creates bb 2.0.0)
$(marks aa-v1.2.0)
EOF
[ "$(origin_has bb-v2.0.0)" = "tag $HEAD_SHA made by hand t" ] && pass "local tag: origin has the same one" || fail "local tag: origin has [$(origin_has bb-v2.0.0)]"
fixture; commit; git -C "$DIR" tag bb-v2.0.0 "$HEAD_SHA"
publish; unpublished "local tag: a lightweight one" "git show refs/tags/bb-v2.0.0" "git tag -d bb-v2.0.0"
fixture; commit; git -C "$DIR" tag -a -m x bb-v2.0.0 "$OLD"
publish; unpublished "local tag: one on another commit" "bb-v2.0.0" "git show refs/tags/bb-v2.0.0"

# Only the tags of this release reach origin, even when the clone is set to push others along.
fixture; commit; git -C "$DIR" config push.followTags true; git -C "$DIR" tag -a -m x zz-v1.0.0 "$HEAD_SHA"
publish
published "push: one tag at a time" 0 aa-v1.2.0 bb-v2.0.0
[ -z "$(origin_has zz-v1.0.0)" ] && pass "push: no other tag goes along" || fail "push: zz-v1.0.0 was pushed"

# Someone makes the tag after the plan looked. The stub hides it from the first run. A clone can be set to
# force every tag it pushes, and that must not move theirs.
for forced in '' '+refs/tags/*:refs/tags/*'; do
  fixture; commit; origin_tag aa-v1.2.0 "$OLD"; there="$(git --git-dir="$ORIGIN" rev-parse refs/tags/aa-v1.2.0)"
  label="race${forced:+ with remote.origin.push = $forced}"
  if [ -n "$forced" ]; then git -C "$DIR" config remote.origin.push "$forced"; fi
  GIT_STUB_TAGS="$OLD	refs/tags/zz-v1.0.0" publish
  published "$label: origin refuses the tag -> 1" 1
  says "$label: stderr names the tag" "aa-v1.2.0"
  calls_are "$label: no Release is made, and the run stops" <<EOF
$(lookups)
$(tags aa 1.2.0)
$(pushes aa 1.2.0)
EOF
  [ "$(git --git-dir="$ORIGIN" rev-parse refs/tags/aa-v1.2.0)" = "$there" ] && pass "$label: the other tag stays" || fail "$label: the other tag was overwritten"
  publish; published "$label: the next run finishes" 0 aa-v1.2.0 bb-v2.0.0
done

# A clone that mirrors everything, by force. git refuses to push one tag from it, so nothing reaches origin.
fixture; commit; git -C "$DIR" config remote.origin.mirror true; git -C "$DIR" branch only-here
before="$(git --git-dir="$ORIGIN" for-each-ref)"
publish; published "mirror: refused" 1
[ "$(git --git-dir="$ORIGIN" for-each-ref)" = "$before" ] && [ ! -s "$GH_STATE/releases" ] && pass "mirror: origin is unchanged" || fail "mirror: origin changed"
# That run left its tag in the clone. Once main has moved on, the tag is in the way, and the message says how
# to clear it.
git -C "$DIR" config --unset remote.origin.mirror; commit "Release bb 2.0.0"
publish; unpublished "leftover tag: refused" "git show refs/tags/aa-v1.2.0" "git tag -d aa-v1.2.0"
git -C "$DIR" tag -d aa-v1.2.0 >/dev/null
publish; published "leftover tag: cleared as the message says" 0 aa-v1.2.0 bb-v2.0.0

# Tags go somewhere else: gh finds none in the repo, so no Release is made, and the message doesn't say the
# tag is there.
fixture; commit; git init -q --bare "$tmp/elsewhere"; git -C "$DIR" config remote.origin.pushurl "$tmp/elsewhere"
publish; published "no tag on origin: no Release" 1
says "no tag on origin: stderr names the Release" "cannot create the Release aa-v1.2.0"
case "$ERR" in *"is on origin"*) fail "no tag on origin: says it is there ($ERR)" ;; *) pass "no tag on origin: doesn't say it is there" ;; esac

# main moves on while a release is half done. The old commit is refused, and the new tip finishes it.
fixture; commit "Release bb 2.0.0"; first="$HEAD_SHA"
GH_STUB_FAIL_AT=3 publish; says "main moved: the failed run says what to do then" "Run this again" "If main has moved on"
commit "Release bb 2.0.0"
publish --commit "$first"; unpublished "main moved: the old commit" "$HEAD_SHA"
publish; published "main moved: the new tip finishes" 0 bb-v2.0.0
[ "$(origin_has bb-v2.0.0)" = "tag $first bb 2.0.0 t" ] && pass "main moved: the tag stays on the old commit" || fail "main moved: origin has [$(origin_has bb-v2.0.0)]"

# A checkout as actions/checkout makes it: one commit, detached, no tags.
fixture; printf '## 1.2.0 — 2026-01-03\n- News.\n\n## 1.1.1 — 2026-01-02\n- Skipped.\n\n## 1.1.0 — 2026-01-01\n- Old.\n' >"$DIR/aa/CHANGELOG.md"
commit "Merge pull request #1 from x/develop

Release: bb 2.0.0"
origin_tag aa-v1.1.0 "$OLD"
git clone -q --depth 1 --no-tags --branch main "file://$ORIGIN" "$tmp/checkout" 2>/dev/null; DIR="$tmp/checkout"; git -C "$DIR" checkout -q --detach
publish; published "shallow: publishes" 0 aa-v1.2.0 bb-v2.0.0
if [ "$(git -C "$DIR" rev-parse --is-shallow-repository)" = true ] && [ "$(origin_has aa-v1.2.0)" = "tag $HEAD_SHA aa 1.2.0 t" ] \
  && grep -F 'Skipped.' "$GH_STATE/aa-v1.2.0.md" >/dev/null && [ "$(cat "$GH_STATE/latest")" = bb-v2.0.0 ]; then
  pass "shallow: the tag, the notes and Latest are right"
else fail "shallow: origin has [$(origin_has aa-v1.2.0)], Latest is $(cat "$GH_STATE/latest")"; fi

# Latest is the last step, so when it fails every Release is out. A re-run may no longer be allowed then, so
# the message has the command.
fixture; commit
GH_STUB_FAIL_AT=4 publish --title "bb"
published "latest fails: -> 1, with every Release on stdout" 1 aa-v1.2.0 bb-v2.0.0
says "latest fails: stderr has the command that sets it" "gh release edit bb-v2.0.0 --repo $slug --latest"

# GitHub doesn't accept a prerelease as Latest. One made by hand on this commit stops the plan, if it is the pick.
fixture; commit; origin_tag bb-v2.0.0 "$HEAD_SHA"; releases bb-v2.0.0; export GH_STUB_PRERELEASE=bb-v2.0.0
run --plan --title "bb"; refuses "prerelease: the plan refuses it as Latest" "bb-v2.0.0 is a prerelease" "gh release edit bb-v2.0.0 --repo $slug --prerelease=false"
publish --title "bb"; unpublished "prerelease: nothing is published either" "bb-v2.0.0 is a prerelease"
run --plan --title "aa"; prints "prerelease: fine when another is Latest" "create aa-v1.2.0" "exists bb-v2.0.0" "latest aa-v1.2.0"
fixture; commit; origin_tag bb-v2.0.0 "$OLD"; releases bb-v2.0.0
run --plan --title "bb"; prints "prerelease: fine on another commit" "create aa-v1.2.0" "exists bb-v2.0.0" "latest aa-v1.2.0"
unset GH_STUB_PRERELEASE

# The tags carry the caller's name. git would make one up from the machine's, so a missing one is refused.
fixture; commit
unset GIT_COMMITTER_EMAIL
EMAIL='' publish; unpublished "identity: no email" "user.email"
export GIT_COMMITTER_EMAIL=t@example.com; unset GIT_COMMITTER_NAME
EMAIL='' publish; unpublished "identity: no name" "user.name"
export GIT_COMMITTER_NAME=t
origin_tag aa-v1.2.0 "$HEAD_SHA"; origin_tag bb-v2.0.0 "$HEAD_SHA"
unset GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
EMAIL='' publish; published "identity: not needed when no tag is made" 0 aa-v1.2.0 bb-v2.0.0
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

fixture; commit
GITHUB_REPOSITORY=someone/fork publish
if [ "$(grep -c '^gh ' "$STUB_LOG")" = 4 ] && ! grep '^gh ' "$STUB_LOG" | grep -vF -- ' --repo someone/fork ' >/dev/null; then
  pass "publish: every gh call names the repo"
else fail "publish: calls were $(cat "$STUB_LOG")"; fi

# The title picks Latest and nothing else.
fixture; commit "Merge pull request #1 from x/develop

$hostile"
publish
calls_are "title: shell code in the commit message stays text" <<EOF
$(lookups)
$(tags aa 1.2.0)
$(pushes aa 1.2.0)
$(creates aa 1.2.0)
$(tags bb 2.0.0)
$(pushes bb 2.0.0)
$(creates bb 2.0.0)
$(marks bb-v2.0.0)
EOF
publish --title "$hostile"
calls_are "title: and so does shell code in --title" <<EOF
$(lookups)
$(marks bb-v2.0.0)
EOF
[ -z "$(find "$tmp" -name 'pwned*')" ] && pass "title: it ran nothing" || fail "title: it ran as code"

echo
echo "publish-release: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
