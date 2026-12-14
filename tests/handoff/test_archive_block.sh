#!/usr/bin/env bash
# Runs the `handoff:archive` block shipped in pickup/SKILL.md and discard/SKILL.md, in every shell.
# The block moves active.md into the archive. It must never overwrite a file, never move a link, never
# move anything into a linked archive folder, and must say so when nothing was moved.
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib.sh"

TOP="$(mktemp -d)" || exit 1
trap 'chmod -R u+w "$TOP"; rm -rf "$TOP"' EXIT
TOP="$(cd "$TOP" && pwd -P)" || exit 1

# A project folder with an empty state folder.
empty_project() { local d; d="$(mktemp -d "$TOP/d.XXXXXX")" && mkdir -p "$d/.claude/handoff" && echo "$d"; }
# Write a handoff whose bytes are easy to get wrong: a CR, and no final newline.
handoff_file() { printf -- '---\nsaved-at: 2026-12-01T00:00:00Z\n---\r\nnotes %s' "$RANDOM$RANDOM" > "$1"; }
project() { local d; d="$(empty_project)" && handoff_file "$d/.claude/handoff/active.md" && echo "$d"; }
# Run <skill>'s block in <dir>; sets OUT.
archive() { OUT="$(run_block "$sh" "$1" archive "$2")"; }
# Fill the archive names that this second and the next nine would use, so the run that follows always
# meets a taken name. Usage: take_names <archive folder> <kind> <file|link> [<suffix>]
take_names() {
  local now i t
  now="$(date +%s)"
  for ((i = 0; i < 10; i++)); do
    t="$(date -d "@$((now + i))" +%Y%m%dT%H%M%S 2>/dev/null || date -r "$((now + i))" +%Y%m%dT%H%M%S)"
    if [[ "$3" == link ]]; then ln -s "$TOP/nowhere" "$1/$2-$t${4:-}.md"; else echo taken > "$1/$2-$t${4:-}.md"; fi
  done
}

pickup_block="$(skill_block pickup archive)"
discard_block="$(skill_block discard archive)"
assert_eq "k=consumed" "$(printf '%s\n' "$pickup_block" | sed -n 2p)" "pickup's second line is k=consumed"
assert_eq "k=discarded" "$(printf '%s\n' "$discard_block" | sed -n 2p)" "discard's second line is k=discarded"
# shellcheck disable=SC2016
assert_contains 'mv "$f" "$n"' "$pickup_block" "pickup ships the archive block"
assert_eq "$(printf '%s\n' "$pickup_block" | sed 2d)" "$(printf '%s\n' "$discard_block" | sed 2d)" "the two copies differ only in that line"

for sh in $(block_shells); do
  for pair in pickup:consumed discard:discarded; do
    skill="${pair%%:*}"; kind="${pair#*:}"
    echo "== $sh, $skill =="

    d="$(project)" || exit 1; h="$d/.claude/handoff"
    want="$(cksum < "$h/active.md")"
    archive "$skill" "$d"
    shape="$(printf '%s\n' "$OUT" | sed -E 's/[0-9]{8}T[0-9]{6}/<ts>/')"
    assert_eq "archived=.claude/handoff/archive/$kind-<ts>.md" "$shape" "$sh $skill: prints the new path"
    assert_eq "$want" "$(cksum < "$d/${OUT#archived=}" 2>/dev/null)" "$sh $skill: the archived file has the same bytes"
    assert_file_absent "$h/active.md"

    # Another session got there first.
    before="$(tree_state "$d")"
    archive "$skill" "$d"
    assert_eq 'not_archived=active.md is missing or is a link' "$OUT" "$sh $skill: a second run finds nothing to move"
    assert_eq "$before" "$(tree_state "$d")" "$sh $skill: and changes nothing"

    # The name is taken, by a file and then by a link that leads nowhere.
    for how in file link; do
      d="$(project)" || exit 1; h="$d/.claude/handoff"; mkdir "$h/archive"
      want="$(cksum < "$h/active.md")"
      take_names "$h/archive" "$kind" "$how"
      before="$(tree_state "$h/archive")"
      archive "$skill" "$d"
      assert_contains "-1.md" "$OUT" "$sh $skill: name taken by a $how: ends in -1.md"
      assert_eq "$want" "$(cksum < "$d/${OUT#archived=}" 2>/dev/null)" "$sh $skill: name taken by a $how: the bytes are the handoff's"
      assert_eq "$before" "$(tree_state "$h/archive" | grep -v -- '-1\.md')" "$sh $skill: name taken by a $how: what was there is unchanged"
    done
    assert_file_absent "$TOP/nowhere"
    d="$(project)" || exit 1; h="$d/.claude/handoff"; mkdir "$h/archive"
    take_names "$h/archive" "$kind" file; take_names "$h/archive" "$kind" file -1
    archive "$skill" "$d"
    assert_contains "-2.md" "$OUT" "$sh $skill: -1 taken as well: ends in -2.md"

    # Nothing saved: not even the archive folder is created.
    d="$(empty_project)" || exit 1
    before="$(tree_state "$d")"
    archive "$skill" "$d"
    assert_eq 'not_archived=active.md is missing or is a link' "$OUT" "$sh $skill: nothing saved"
    assert_eq "$before" "$(tree_state "$d")" "$sh $skill: nothing saved: no change on disk"

    # For Discard in pickup, Claude changes the second line to k=discarded. A wrong value would name the record
    # wrongly, and a slash or a space could put it somewhere else. So the block takes only the two kinds. A missed
    # edit leaves k=consumed, which the block accepts: pickup's Discard then reads the printed path, whose shape the
    # rows above pin, and says that the name is wrong.
    for bad in discard consumed/x 'consumed x' ''; do
      d="$(project)" || exit 1
      before="$(tree_state "$d")"
      code="$(skill_block "$skill" archive | sed "2s|.*|k='$bad'|")"
      OUT="$(cd "$d" && "$sh" -c "$code" 2>&1)"
      assert_eq 'not_archived=the second line is neither k=consumed nor k=discarded' "$OUT" "$sh $skill: k='$bad' is refused"
      assert_eq "$before" "$(tree_state "$d")" "$sh $skill: k='$bad': nothing moved, and no archive folder"
    done

    # active.md is a link: neither the link nor the file behind it moves.
    d="$(empty_project)" || exit 1; h="$d/.claude/handoff"
    handoff_file "$d/elsewhere.md"; ln -s ../../elsewhere.md "$h/active.md"
    before="$(tree_state "$d")"
    archive "$skill" "$d"
    assert_eq 'not_archived=active.md is missing or is a link' "$OUT" "$sh $skill: a linked active.md"
    assert_eq "$before" "$(tree_state "$d")" "$sh $skill: a linked active.md: no change on disk"

    # A file sits where the archive folder goes.
    d="$(project)" || exit 1; echo in-the-way > "$d/.claude/handoff/archive"
    before="$(tree_state "$d")"
    archive "$skill" "$d"
    assert_contains "not_archived=the archive folder could not be created" "$OUT" "$sh $skill: no archive folder possible"
    assert_eq "$before" "$(tree_state "$d")" "$sh $skill: no archive folder possible: the handoff is still there"

    # The archive folder is a link. A cloned project can point it at a folder that Claude Code loads, such as
    # ~/.claude/agents, so nothing moves there, and nothing is created where it leads, also when that place is
    # missing.
    for to in 'an existing' 'a missing'; do
      d="$(project)" || exit 1; o="$(mktemp -d "$TOP/o.XXXXXX")" || exit 1
      if [[ "$to" == "an existing" ]]; then ln -s "$o" "$d/.claude/handoff/archive"; else ln -s "$o/none" "$d/.claude/handoff/archive"; fi
      before="$(tree_state "$d")"; outside="$(tree_state "$o")"
      archive "$skill" "$d"
      assert_eq 'not_archived=the archive folder is a link' "$OUT" "$sh $skill: an archive folder linked to $to place"
      assert_eq "$before" "$(tree_state "$d")" "$sh $skill: an archive folder linked to $to place: the handoff is still there"
      assert_eq "$outside" "$(tree_state "$o")" "$sh $skill: an archive folder linked to $to place: nothing changed where it leads"
    done

    # The state folder is a link, which the user is told about before choosing. The file then moves only inside
    # the folder it already lives in, so that still works, unless the archive folder in there is a link too.
    d="$(empty_project)" || exit 1; x="$(mktemp -d "$TOP/x.XXXXXX")" || exit 1
    rmdir "$d/.claude/handoff"; ln -s "$x" "$d/.claude/handoff"; handoff_file "$x/active.md"
    want="$(cksum < "$x/active.md")"
    archive "$skill" "$d"
    shape="$(printf '%s\n' "$OUT" | sed -E 's/[0-9]{8}T[0-9]{6}/<ts>/')"
    assert_eq "archived=.claude/handoff/archive/$kind-<ts>.md" "$shape" "$sh $skill: a linked state folder: archived inside it"
    assert_eq "$want" "$(cksum < "$x/archive/${OUT##*/}" 2>/dev/null)" "$sh $skill: a linked state folder: the archived file has the same bytes"
    d="$(empty_project)" || exit 1; x="$(mktemp -d "$TOP/x.XXXXXX")" || exit 1; o="$(mktemp -d "$TOP/o.XXXXXX")" || exit 1
    rmdir "$d/.claude/handoff"; ln -s "$x" "$d/.claude/handoff"; handoff_file "$x/active.md"; ln -s "$o" "$x/archive"
    before="$(tree_state "$x")"; outside="$(tree_state "$o")"
    archive "$skill" "$d"
    assert_eq 'not_archived=the archive folder is a link' "$OUT" "$sh $skill: a linked state folder whose archive folder is a link"
    assert_eq "$before" "$(tree_state "$x")" "$sh $skill: a linked state folder whose archive folder is a link: the handoff is still there"
    assert_eq "$outside" "$(tree_state "$o")" "$sh $skill: a linked state folder whose archive folder is a link: nothing changed where it leads"

    if [[ "$(id -u)" -eq 0 ]]; then
      echo "  skip: $sh $skill: read-only state folder (root can write to it anyway)"
    else
      d="$(project)" || exit 1; h="$d/.claude/handoff"; mkdir "$h/archive"
      chmod 555 "$h"
      before="$(tree_state "$d")"
      archive "$skill" "$d"
      assert_eq "not_archived=the move failed" "$(printf '%s\n' "$OUT" | grep 'archived=')" "$sh $skill: a read-only state folder"
      assert_eq "$before" "$(tree_state "$d")" "$sh $skill: a read-only state folder: the handoff is still there"
      chmod 755 "$h"
    fi
  done
done
summary
