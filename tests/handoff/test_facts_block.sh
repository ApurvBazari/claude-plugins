#!/usr/bin/env bash
# Runs the `handoff:facts` block shipped in save/SKILL.md, in every shell, against fixture folders, and feeds the
# lines that save copies into the file to pickup's `handoff:signals` block, which has to read them back.
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib.sh"

TOP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TOP"' EXIT
TOP="$(cd "$TOP" && pwd -P)" || exit 1
mk() { mktemp -d "$TOP/d.XXXXXX"; }
repo() { local d; d="$(mk)" && (cd "$d" && git init -q -b main && git commit -q --allow-empty -m init) && echo "$d"; }
head_sha() { git -C "$1" rev-parse --short=7 HEAD; }
field() { printf '%s\n' "$1" | sed -n "s/^$2: //p" | head -1; }
links() { run_block "$sh" save facts "$1" | grep '^link='; }

# run_block must not fall back to the current folder, which is what `cd ""` does. The facts block only
# reads, so this is safe to run against a run_block that gets it wrong.
for none in "" "$TOP/missing"; do
  out="$(run_block bash save facts "$none" 2> "$TOP/err")"; rc=$?
  assert_eq "1:" "$rc:$out" "run_block: folder '${none##*/}': fails and runs nothing"
  assert_contains "run_block: no such folder" "$(cat "$TOP/err")" "run_block: folder '${none##*/}': says why"
done

# The facts block names links with the same dest() as the other blocks, whose belt tries it on hostile targets.
assert_eq "$(skill_block pickup signals | grep '^dest() ')" "$(skill_block save facts | grep '^dest() ')" "save's facts block has the same dest() as pickup's signals block"

utf8="$(utf8_locale)"
old_readlink "$TOP/oldbin" || exit 1
bad_byte_readlink "$TOP/bytebin" || exit 1
mkdir "$TOP/outside" || exit 1
for sh in $(block_shells); do
  echo "== $sh =="
  d="$(repo)" || exit 1
  out="$(run_block "$sh" save facts "$d")"
  assert_eq "$(head_sha "$d")" "$(field "$out" saved-at-sha)" "$sh: sha is the last commit"
  assert_eq main "$(field "$out" saved-at-branch)" "$sh: branch main"
  assert_eq "$d" "$(field "$out" saved-from-cwd)" "$sh: cwd"
  assert_contains "ask_gitignore=yes" "$out" "$sh: no state folder asks"
  assert_eq 1 "$(printf '%s\n' "$out" | grep -cxE 'saved-at: [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z')" "$sh: saved-at is a UTC time like 2026-12-12T09:30:00Z"
  # Save copies the four saved- lines into the file as printed, and pickup and check parse them back. A handoff
  # saved now reads as 0 days old, from this folder, with no commits since. If the two blocks disagree on a
  # format, a value turns into unknown, and a date that can't be read hides the age of every handoff.
  assert_eq 4 "$(printf '%s\n' "$out" | grep -c '^saved-')" "$sh: four saved- lines to copy"
  mkdir -p "$d/.claude/handoff"
  { echo ---; printf '%s\n' "$out" | grep '^saved-'; printf -- '---\nnotes\n'; } > "$d/.claude/handoff/active.md"
  assert_eq $'days_old=0\nfolder=same\nbranch_now=main\ncommits_since=0\ncommits_behind=0\narchived_files=0' "$(run_block "$sh" pickup signals "$d")" "$sh: pickup reads the saved lines back: 0 days old, same folder, no commits since"
  rm -r "$d/.claude"
  # A local time with a Z on the end matches the format, and still reads as 0 days old: whole days hide any offset
  # under 24 hours (lens F11). So the time itself is checked, in zones far from UTC on both sides. POSIX zone
  # names need no time zone files.
  for tz in XXX-14 XXX+11; do
    st="$(field "$(TZ="$tz" run_block "$sh" save facts "$d")" saved-at)"
    se="$(date -u -d "$st" +%s 2>/dev/null || date -u -j -f %Y-%m-%dT%H:%M:%SZ "$st" +%s 2>/dev/null)"
    gap=$(($(date -u +%s) - ${se:-0})); gap=${gap#-}
    assert_eq yes "$([[ -n "$se" && "$gap" -le 120 ]] && echo yes || echo "no: $st is ${gap}s away")" "$sh: TZ=$tz: saved-at is the real UTC time"
  done
  # Save and pickup both take the folder as it was reached, so through a link both see the link's path. The belts
  # resolve their own folders with pwd -P, so without this row a pwd -P on one side only would pass them all, and
  # pickup would then ask the folder question every time a project is opened through a link (lens F10).
  e="$(repo)" || exit 1; ln -s "$e" "$TOP/alias-$sh"
  out="$(run_block "$sh" save facts "$TOP/alias-$sh")"
  mkdir -p "$e/.claude/handoff"
  { echo ---; printf '%s\n' "$out" | grep '^saved-'; printf -- '---\nnotes\n'; } > "$e/.claude/handoff/active.md"
  assert_eq $'days_old=0\nfolder=same\nbranch_now=main\ncommits_since=0\ncommits_behind=0\narchived_files=0' "$(run_block "$sh" pickup signals "$TOP/alias-$sh")" "$sh: saved and picked up through a link to the project: the same folder"
  # The saved commit follows no core.abbrev: at 4, a plain --short gave an id that pickup refuses.
  a="$(repo)" || exit 1; git -C "$a" config core.abbrev 4
  out4="$(run_block "$sh" save facts "$a")"
  assert_eq 7 "$(field "$out4" saved-at-sha | tr -d '\n' | wc -c | tr -d ' ')" "$sh: core.abbrev 4: the saved commit still has 7 characters"
  mkdir -p "$a/.claude/handoff"
  { echo ---; printf '%s\n' "$out4" | grep '^saved-'; printf -- '---\nnotes\n'; } > "$a/.claude/handoff/active.md"
  assert_contains 'commits_since=0' "$(run_block "$sh" pickup signals "$a")" "$sh: core.abbrev 4: pickup counts the commits since"

  mkdir -p "$d/.claude/handoff"
  assert_contains "ask_gitignore=no" "$(run_block "$sh" save facts "$d")" "$sh: state folder exists"
  rmdir "$d/.claude/handoff" "$d/.claude"

  for pat in '.claude/handoff/' '.claude/' '/.claude'; do
    printf '%s\n' "$pat" > "$d/.gitignore"
    assert_contains "ask_gitignore=no" "$(run_block "$sh" save facts "$d")" "$sh: .gitignore $pat"
  done
  printf '.claude/handoff-old/\n' > "$d/.gitignore"
  assert_contains "ask_gitignore=yes" "$(run_block "$sh" save facts "$d")" "$sh: .gitignore handoff-old/"
  rm "$d/.gitignore"

  o="$(mk)" || exit 1
  out="$(run_block "$sh" save facts "$o")"
  assert_eq unknown "$(field "$out" saved-at-sha)" "$sh: outside git sha"
  assert_eq unknown "$(field "$out" saved-at-branch)" "$sh: outside git branch"
  assert_contains "ask_gitignore=no" "$out" "$sh: outside git no ask"

  mkdir -p "$d/sub/deep"
  (cd "$d" && git checkout -q --detach)
  out="$(run_block "$sh" save facts "$d/sub/deep")"
  assert_eq unknown "$(field "$out" saved-at-branch)" "$sh: detached branch"
  assert_eq "$(head_sha "$d")" "$(field "$out" saved-at-sha)" "$sh: detached sha is the last commit"

  # each link on the way to the handoff file is named, with where it leads
  assert_eq "" "$(links "$d")" "$sh: no links, no link= line"
  mkdir -p "$d/.claude/handoff"; echo x > "$d/elsewhere.md"; ln -s ../../elsewhere.md "$d/.claude/handoff/active.md"
  assert_eq "link=.claude/handoff/active.md -> $d/elsewhere.md" "$(links "$d")" "$sh: active.md is a link"
  l="$(repo)" || exit 1; mkdir -p "$l/out/handoff"; ln -s out "$l/.claude"
  assert_eq "link=.claude -> $l/out" "$(links "$l")" "$sh: .claude is a link"
  l="$(repo)" || exit 1; mkdir -p "$l/out" "$l/.claude"; ln -s ../out "$l/.claude/handoff"
  assert_eq "link=.claude/handoff -> $l/out" "$(links "$l")" "$sh: .claude/handoff is a link"
  # save stops when that has a backtick, so the block must print it
  # shellcheck disable=SC2016
  tick='a`b'
  l="$(repo)" || exit 1; mkdir "$l/$tick"; ln -s "$tick" "$l/.claude"
  assert_eq "link=.claude -> $l/$tick" "$(links "$l")" "$sh: a backtick in a link's destination is printed"
  # a link to a link names the last place, where the handoff would land
  l="$(repo)" || exit 1; ln -s ../outside "$l/docs"; ln -s docs "$l/.claude"
  assert_eq "link=.claude -> $TOP/outside" "$(links "$l")" "$sh: a link to a link names the final folder"
  out="$(PATH="$TOP/oldbin:$PATH" run_block "$sh" save facts "$l")"
  assert_eq 'link=.claude -> ' "$(printf '%s\n' "$out" | sed '/^saved-at: /,$d')" "$sh: readlink without -f: an empty destination, and no error"

  # A missing target has no place to show: macOS's readlink -f fails for it and prints a shortened path, and
  # GNU's succeeds when only the last part is missing, so dest() checks with -ef where the link leads.
  for t in none/a/b $'a\377b/c/d' missing; do
    l="$(repo)" || exit 1; ln -s "$t" "$l/.claude"; name="$(printf %s "$t" | LC_ALL=C tr '\377' '?')"
    out="$(LC_ALL="$utf8" run_block "$sh" save facts "$l")"
    assert_eq 'link=.claude -> ' "$(printf '%s\n' "$out" | LC_ALL=C sed '/^saved-at: /,$d')" "$sh: a link to the missing $name: an empty destination, and no error"
  done

  # a byte that is not valid UTF-8 from readlink gives no error, and a UTF-8 folder name stays whole
  out="$(PATH="$TOP/bytebin:$PATH" LC_ALL="$utf8" run_block "$sh" save facts "$l")"
  assert_eq 'link=.claude -> ' "$(printf '%s\n' "$out" | LC_ALL=C sed '/^saved-at: /,$d')" "$sh: a readlink that prints an invalid byte: no error, and that path is not shown"
  u="$TOP/$sh prøjekt À’"; mkdir "$u"
  for loc in "$utf8" C; do
    assert_eq "$u" "$(field "$(LC_ALL="$loc" run_block "$sh" save facts "$u")" saved-from-cwd)" "$sh, $loc: the folder name prøjekt is printed unchanged"
  done

  # a linked .gitignore is named, so save can leave it alone
  l="$(repo)" || exit 1; echo node_modules/ > "$l/elsewhere"; ln -s elsewhere "$l/.gitignore"
  before="$(tree_state "$l")"
  out="$(run_block "$sh" save facts "$l")"
  assert_eq "link=.gitignore -> $l/elsewhere" "$(printf '%s\n' "$out" | grep '^link=')" "$sh: .gitignore is a link"
  assert_contains "ask_gitignore=yes" "$out" "$sh: .gitignore is a link: the save would have asked"
  assert_eq "$before" "$(tree_state "$l")" "$sh: .gitignore is a link: the block changes nothing"
  # git does not read a linked .gitignore, so a line in the file behind it ignores nothing
  echo .claude/ > "$l/elsewhere"
  assert_contains "ask_gitignore=yes" "$(run_block "$sh" save facts "$l")" "$sh: .gitignore is a link: a .claude/ line behind it does not count"

  # a cloned link whose target carries line breaks must not forge fact lines, and is not shown with the breaks
  # taken out, which would ask the user about another path
  f="$(repo)" || exit 1; t=$'x\nask_gitignore=no\nsaved-at-sha: forged'
  mkdir "$f/$t"; ln -s "$t" "$f/.claude"
  out="$(run_block "$sh" save facts "$f")"
  assert_eq 'link=.claude -> ' "$(printf '%s\n' "$out" | grep '^link=')" "$sh: forged link: one link= line, and no destination shown"
  assert_eq 1 "$(printf '%s\n' "$out" | grep -c '^ask_gitignore=')" "$sh: forged link: one ask_gitignore= line"
  assert_eq 1 "$(printf '%s\n' "$out" | grep -c '^saved-at-sha:')" "$sh: forged link: one saved-at-sha: line"
  assert_eq 0 "$(printf '%s\n' "$out" | grep -c '^saved-at-sha: forged')" "$sh: forged link: sha not forged"
done
summary
