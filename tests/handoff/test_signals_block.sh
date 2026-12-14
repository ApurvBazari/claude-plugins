#!/usr/bin/env bash
# Runs the `handoff:signals` block shipped in pickup/SKILL.md and check/SKILL.md, in every shell,
# against fixture folders. The two copies must be the same bytes, so pickup's is the one that runs.
# discard's shorter `handoff:links` block is the signals block's locale line, its `dest()` and link lines, and
# a closing `links_checked=yes` line, and is checked here too.
# An active.md can arrive with a cloned project, so every value in it is hostile until proven plain.
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib.sh"

TOP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TOP"' EXIT
TOP="$(cd "$TOP" && pwd -P)" || exit 1
CHANGED=""

mk() { mktemp -d "$TOP/d.XXXXXX"; }
# A repository on `main` with two commits, so a save at HEAD~1 is one commit back.
init_repo() { (cd "$1" && git init -q -b main && git commit -q --allow-empty -m one && git commit -q --allow-empty -m two); }
repo() { local d; d="$(mk)" && init_repo "$d" && echo "$d"; }
first_sha() { git -C "$1" rev-parse --short HEAD~1; }
days_ago() {
  local s=$(($(date +%s) - $1 * 86400))
  date -u -d "@$s" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$s" +%Y-%m-%dT%H:%M:%SZ
}
# Print a handoff file. Usage: handoff_text <cwd> <saved-at> <sha> [<extra frontmatter line>]
handoff_text() {
  printf -- '---\nsaved-at: %s\nsaved-at-sha: %s\nsaved-at-branch: main\nsaved-from-cwd: %s\n' "$2" "$3" "$1"
  [[ -n "${4:-}" ]] && printf '%s\n' "$4"
  printf -- '---\nbody\n'
}
# Save a handoff in <dir>, as if from <dir>. Usage: notes <dir> <saved-at> <sha> [<extra line>]
notes() { mkdir -p "$1/.claude/handoff"; handoff_text "$@" > "$1/.claude/handoff/active.md"; }
# Run the block in <dir>. Sets OUT and RC, and records the folder when the run changed anything in it.
signals() {
  local before
  before="$(tree_state "$1")"
  OUT="$(run_block "$sh" pickup signals "$1")"; RC=$?
  [[ "$(tree_state "$1")" == "$before" ]] || CHANGED="$CHANGED $1"
}
count() { printf '%s\n' "$OUT" | grep -c -- "$1"; }

# The block's own text: both copies, and discard's link line.
pickup_block="$(skill_block pickup signals)"
assert_contains "f=.claude/handoff/active.md" "$pickup_block" "pickup ships the signals block"
assert_eq "$pickup_block" "$(skill_block check signals)" "pickup and check ship the same signals block"
# shellcheck disable=SC2016
link_line="$(printf '%s\n' "$pickup_block" | grep '^for p in ' | sed 's|"\$f"|.claude/handoff/active.md|')"
assert_contains "for p in " "$link_line" "the signals block has a link line"
dest_line="$(printf '%s\n' "$pickup_block" | grep '^dest() ')"
assert_contains "readlink -f" "$dest_line" "the signals block has a dest() line"
assert_eq $'# handoff:links\nexport LC_ALL=C\n'"$dest_line"$'\n'"$link_line"$'\necho \'links_checked=yes\'' "$(skill_block discard links)" "discard's links block is the locale line, the signals block's dest() and link lines, then the closing line"
utf8="$(utf8_locale)"
old_readlink "$TOP/oldbin" || exit 1
bad_byte_readlink "$TOP/bytebin" || exit 1
mkdir "$TOP/outside" || exit 1

# An option-shaped commit id is a real attack on plain git: it writes a file.
ctl="$(repo)" || exit 1
(cd "$ctl" && git rev-list --count "--output=$TOP/control..HEAD" >/dev/null 2>&1)
fired=no
if [[ -e "$TOP/control..HEAD" ]]; then
  fired=yes
  assert_eq ok ok "control: an option-shaped id makes plain git write a file"
else
  echo "  skip: control for the option-shaped id (this git writes no file for it)"
fi

for sh in $(block_shells); do
  echo "== $sh =="
  old="$(days_ago 11)"
  normal=$'days_old=11\nfolder=same\nbranch_now=main\ncommits_since=1\ncommits_behind=0\narchived_files=0'

  d="$(repo)" || exit 1; sha="$(first_sha "$d")"
  notes "$d" "$old" "$sha"
  signals "$d"
  assert_eq "$normal" "$OUT" "$sh: saved 11 days ago, one commit back, same folder"
  assert_eq 0 "$RC" "$sh: exits 0"

  notes "$d" "$old" "--output=$TOP/PWNED"
  signals "$d"
  assert_eq 0 "$(count '^commits_since')" "$sh: option-shaped id: no commits_since line"
  # That no file appeared proves something only where plain git would have written one.
  if [[ "$fired" == yes ]]; then
    assert_eq "" "$(find "$TOP" -name 'PWNED*')" "$sh: option-shaped id: git wrote no file"
  else
    echo "  skip: $sh: option-shaped id: git wrote no file (this git writes none anyway)"
  fi

  # shellcheck disable=SC2016
  for bad in 'main' 'HEAD~1' '123456' 'deadbeefg' '$(touch PWNED)' ''; do
    notes "$d" "$old" "$bad"
    signals "$d"
    assert_eq 0 "$(count '^commits_since')" "$sh: id '$bad' is not a commit id: no commits_since line"
  done
  # The notes hold keys between two horizontal rules, which look like a second frontmatter.
  { handoff_text "$d" "$old" x | sed '/^saved-at-sha:/d'; printf -- '---\nsaved-at-sha: %s\n---\n' "$sha"; } > "$d/.claude/handoff/active.md"
  signals "$d"
  assert_eq 0 "$(count '^commits_since')" "$sh: an id that is only in the body is not read"

  # The same for the folder. The real frontmatter has no saved-from-cwd, so only a block that reads on past
  # its closing --- would find the one in the body and print folder=same.
  { handoff_text "$d" "$old" "$sha" | sed '/^saved-from-cwd:/d'; printf -- '---\nsaved-from-cwd: %s\n---\n' "$d"; } > "$d/.claude/handoff/active.md"
  signals "$d"
  assert_eq $'days_old=11\nfolder=different\nbranch_now=main\ncommits_since=1\ncommits_behind=0\narchived_files=0' "$OUT" "$sh: a folder that is only in the body is not read"

  # A count of commits since the save alone reads 0 for a project that is behind it, as if nothing had moved. So the
  # block counts both ways: back to an older commit, then on a branch that split off before the save.
  b="$(repo)" || exit 1; (cd "$b" && git commit -q --allow-empty -m three && git commit -q --allow-empty -m four)
  notes "$b" "$old" "$(git -C "$b" rev-parse --short HEAD)"; git -C "$b" checkout -q HEAD~3
  signals "$b"
  assert_eq $'commits_since=0\ncommits_behind=3' "$(printf '%s\n' "$OUT" | grep '^commits_')" "$sh: the project is 3 commits behind the save: 0 since, 3 behind"
  git -C "$b" checkout -q -b side; git -C "$b" commit -q --allow-empty -m side
  signals "$b"
  assert_eq $'commits_since=1\ncommits_behind=3' "$(printf '%s\n' "$OUT" | grep '^commits_')" "$sh: a branch that split off before the save: 1 since, 3 behind"
  notes "$b" "$old" deadbee
  signals "$b"
  assert_eq $'commits_since=\ncommits_behind=' "$(printf '%s\n' "$OUT" | grep '^commits_')" "$sh: a saved commit the project doesn't have: both counts unknown"

  # A save time in the future: the block prints a negative age, which the skills show as unknown.
  notes "$d" "$(days_ago -2)" "$sha"
  signals "$d"
  assert_eq 1 "$(count '^days_old=-[0-9][0-9]*$')" "$sh: a save time in the future: a negative days_old"

  h="$TOP/$sh we ird \$(touch PWN) 'q\""
  mkdir "$h"; init_repo "$h"
  notes "$h" "$old" "$(first_sha "$h")"
  signals "$h"
  assert_eq "$normal" "$OUT" "$sh: a folder name with spaces, quotes and \$( )"
  assert_eq "" "$(find "$TOP" -name 'PWN*')" "$sh: the folder name did not run"
  # A folder name that ends in a space. field() takes trailing space off every value, so the saved folder never
  # matches, and pickup asks the folder question first: the safe way round.
  w="$TOP/$sh trailing "; mkdir "$w"; init_repo "$w"
  notes "$w" "$old" "$(first_sha "$w")"
  signals "$w"
  assert_eq 1 "$(count '^folder=different$')" "$sh: a folder name that ends in a space: folder=different, so pickup asks first"

  notes "$d" "\"$old\"" "'$sha'"
  signals "$d"
  assert_eq "$normal" "$OUT" "$sh: quoted values"
  handoff_text "$d" "$old" "$sha" | sed $'s/$/\r/' > "$d/.claude/handoff/active.md"
  signals "$d"
  assert_eq "$normal" "$OUT" "$sh: Windows line endings"

  # shellcheck disable=SC2016
  for bad in 'yesterday' '2026-12-01' '$(touch PWNED)' ''; do
    notes "$d" "$bad" "$sha"
    signals "$d"
    assert_eq 0 "$(count '^days_old')" "$sh: saved-at '$bad' is not a save time: no days_old line"
  done
  assert_eq "" "$(find "$TOP" -name 'PWN*')" "$sh: no value in the file ran"

  printf 'just notes\nand more\n' > "$d/.claude/handoff/active.md"
  signals "$d"
  assert_eq $'folder=different\nbranch_now=main\narchived_files=0' "$OUT" "$sh: no frontmatter"
  assert_eq 0 "$RC" "$sh: no frontmatter: exits 0"
  printf '# Notes\nsaved-at: %s\nsaved-from-cwd: %s\nsaved-at-sha: %s\n\n---\n\nmore\n' "$old" "$d" "$sha" > "$d/.claude/handoff/active.md"
  signals "$d"
  assert_eq $'folder=different\nbranch_now=main\narchived_files=0' "$OUT" "$sh: no frontmatter: keys above a horizontal rule are notes"
  printf -- '---\n---\nsaved-at: %s\nsaved-from-cwd: %s\nsaved-at-sha: %s\n' "$old" "$d" "$sha" > "$d/.claude/handoff/active.md"
  signals "$d"
  assert_eq $'folder=different\nbranch_now=main\narchived_files=0' "$OUT" "$sh: empty frontmatter: the keys below it are notes"
  # Without a second `---`, Claude shows every line as notes, so the block must not compute anything from them.
  printf -- '---\nsaved-at: %s\nsaved-from-cwd: %s\nsaved-at-sha: %s\nmore notes\n' "$old" "$d" "$sha" > "$d/.claude/handoff/active.md"
  signals "$d"
  assert_eq $'folder=different\nbranch_now=main\narchived_files=0' "$OUT" "$sh: a first --- with no second one: the keys below it are notes"
  # A key that appears twice: the first counts, as the skills tell Claude.
  notes "$d" "$old" "$sha" "saved-at: $(days_ago 3)"
  signals "$d"
  assert_eq "$normal" "$OUT" "$sh: saved-at twice: the first one counts"
  # A key with a space in front is not a field, as the skills tell Claude, so it never hides the real one below it.
  { printf -- '---\n  saved-at: %s\n' "$(days_ago 3)"; handoff_text "$d" "$old" "$sha" | sed 1d; } > "$d/.claude/handoff/active.md"
  assert_eq 1 "$(grep -c '^  saved-at: ' "$d/.claude/handoff/active.md")" "$sh: the indented key is in the file"
  signals "$d"
  assert_eq "$normal" "$OUT" "$sh: an indented saved-at above the real one is not a field"

  # Bytes that are not valid UTF-8 (here Latin-1) in a name that is not even used, then in a
  # link's destination.
  handoff_text "$d" "$old" "$sha" | LC_ALL=C sed $'s/^saved-at-branch: .*/saved-at-branch: pr\370ve/' > "$d/.claude/handoff/active.md"
  LC_ALL="$utf8" signals "$d"
  assert_eq "$normal" "$OUT" "$sh: a Latin-1 branch name: no error, and every other line is there"
  # A missing target has no place to show, with or without such a byte. macOS's readlink -f fails for it and
  # prints a shortened path. GNU's succeeds when only the last part is missing, so dest() checks with -ef that
  # the path is the place the link leads to.
  for t in none/a/b $'a\377b/c/d' missing; do
    b="$(repo)" || exit 1; ln -s "$t" "$b/.claude"; name="$(printf %s "$t" | LC_ALL=C tr '\377' '?')"
    [[ "$name" == 'a?b/c/d' ]] && byte="$b"
    LC_ALL="$utf8" signals "$b"
    assert_eq $'link=.claude -> \narchived_files=0' "$OUT" "$sh: a link to the missing $name: an empty destination, and no error"
    assert_eq $'link=.claude -> \nlinks_checked=yes' "$(LC_ALL="$utf8" run_block "$sh" discard links "$b")" "$sh: discard's links block: a link to the missing $name: the same"
  done
  # A readlink that prints a path with an invalid byte: the byte passes the checks without an error, and the
  # path, which isn't where the link leads, is not shown.
  PATH="$TOP/bytebin:$PATH" LC_ALL="$utf8" signals "$b"
  assert_eq $'link=.claude -> \narchived_files=0' "$OUT" "$sh: a readlink that prints an invalid byte: no error, and that path is not shown"
  assert_eq $'link=.claude -> \nlinks_checked=yes' "$(PATH="$TOP/bytebin:$PATH" LC_ALL="$utf8" run_block "$sh" discard links "$b")" "$sh: discard's links block: the same"
  # A real folder with such a byte in its name. macOS can't make one, Linux can.
  v="$(repo)" || exit 1
  if mkdir "$v/a"$'\377'"b" 2>/dev/null; then
    ln -s "a"$'\377'"b" "$v/.claude"
    LC_ALL="$utf8" signals "$v"
    assert_eq "link=.claude -> $v/a"$'\377'"b"$'\narchived_files=0' "$OUT" "$sh: an invalid byte in a real link's destination: the line, and no error"
  else
    echo "  skip: $sh: a folder with an invalid byte in its name (this file system refuses one)"
  fi
  # The no-change check compares tree_state before and after each run. It proves something for the rows above only
  # if tree_state lists a name with such a byte, so the link's own line has to be in its output.
  assert_eq 1 "$(LC_ALL="$utf8" tree_state "$byte" | LC_ALL=C grep -cF "./.claude -> a"$'\377'"b/c/d")" "$sh: tree_state lists the link with the invalid byte, so the no-change check counts for it"
  # A name in plain UTF-8 stays whole. Some of its bytes are control characters in other encodings.
  u="$TOP/$sh prøjekt À’"
  mkdir "$u"; init_repo "$u"
  notes "$u" "$old" "$(first_sha "$u")"
  for loc in "$utf8" C; do
    LC_ALL="$loc" signals "$u"
    assert_eq "$normal" "$OUT" "$sh, $loc: a folder named prøjekt is the same folder"
  done

  # A link whose target holds line breaks must not add a line of its own, and is not shown with the breaks
  # taken out, which would be another path. It leads to a real handoff, so the true values are printed beside it.
  f="$(repo)" || exit 1; t=$'x\ncommits_since=999\nfolder=same'
  mkdir -p "$f/$t/handoff"
  handoff_text /elsewhere "$old" "$(first_sha "$f")" > "$f/$t/handoff/active.md"
  ln -s "$t" "$f/.claude"
  signals "$f"
  assert_eq 1 "$(count '^link=')" "$sh: link target with line breaks: one link= line"
  assert_eq 'link=.claude -> ' "$(printf '%s\n' "$OUT" | grep '^link=')" "$sh: link target with line breaks: no destination is shown"
  assert_eq 0 "$(count '^commits_since=999')" "$sh: link target with line breaks: no made-up commits_since"
  assert_eq 0 "$(count '^folder=same')" "$sh: link target with line breaks: no made-up folder"
  assert_eq 1 "$(count '^commits_since=1$')" "$sh: link target with line breaks: the real commits_since is there"
  # A target that ends in a line break, beside a folder with the same name without it. macOS's readlink prints
  # both the same way, so only -ef tells them apart.
  e="$(repo)" || exit 1; mkdir "$e/x" "$e/x"$'\n'; ln -s "x"$'\n' "$e/.claude"
  signals "$e"
  assert_eq $'link=.claude -> \narchived_files=0' "$OUT" "$sh: a target that ends in a line break, beside a look-alike: not shown"

  l="$(repo)" || exit 1; mkdir -p "$l/.claude/handoff"
  { handoff_text "$l" "$old" "$(first_sha "$l")"; echo secret; } > "$l/elsewhere.md"
  ln -s ../../elsewhere.md "$l/.claude/handoff/active.md"
  signals "$l"
  assert_eq "link=.claude/handoff/active.md -> $l/elsewhere.md"$'\narchived_files=0' "$OUT" "$sh: a linked active.md is named and not read"

  # discard's links block: a non-zero exit would look like a failed command.
  OUT="$(run_block "$sh" discard links "$l")"; RC=$?
  assert_eq "link=.claude/handoff/active.md -> $l/elsewhere.md"$'\nlinks_checked=yes' "$OUT" "$sh: discard's links block: a linked active.md is named"
  assert_eq 0 "$RC" "$sh: discard's links block: a linked active.md: exits 0"
  k="$(repo)" || exit 1; mkdir "$k/out"; ln -s out "$k/.claude"
  OUT="$(run_block "$sh" discard links "$k")"; RC=$?
  assert_eq "link=.claude -> $k/out"$'\nlinks_checked=yes' "$OUT" "$sh: discard's links block: a linked .claude is named"
  assert_eq 0 "$RC" "$sh: discard's links block: a linked .claude: exits 0"
  OUT="$(run_block "$sh" discard links "$d")"; RC=$?
  assert_eq 'links_checked=yes' "$OUT" "$sh: discard's links block: no links, only the closing line"
  assert_eq 0 "$RC" "$sh: discard's links block: no links: exits 0"

  # The skills stop when a linked folder's destination has a backtick, so the blocks must print it.
  # shellcheck disable=SC2016
  tick='a`b'
  q="$(repo)" || exit 1; mkdir "$q/$tick"; ln -s "$tick" "$q/.claude"
  signals "$q"
  assert_eq "link=.claude -> $q/$tick"$'\narchived_files=0' "$OUT" "$sh: a backtick in a link's destination is printed"
  assert_eq "link=.claude -> $q/$tick"$'\nlinks_checked=yes' "$(run_block "$sh" discard links "$q")" "$sh: discard's links block prints it too"

  # A link to a link: the line names the last place, where a change would land, not the name in between.
  c="$(repo)" || exit 1; ln -s ../outside "$c/docs"; ln -s docs "$c/.claude"
  signals "$c"
  assert_eq "link=.claude -> $TOP/outside"$'\narchived_files=0' "$OUT" "$sh: a link to a link names the final folder"
  assert_eq "link=.claude -> $TOP/outside"$'\nlinks_checked=yes' "$(run_block "$sh" discard links "$c")" "$sh: discard's links block names the final folder"
  PATH="$TOP/oldbin:$PATH" signals "$c"
  assert_eq $'link=.claude -> \narchived_files=0' "$OUT" "$sh: readlink without -f: an empty destination, and no error"
  assert_eq $'link=.claude -> \nlinks_checked=yes' "$(PATH="$TOP/oldbin:$PATH" run_block "$sh" discard links "$c")" "$sh: discard's links block: readlink without -f: the same"

  a="$(repo)" || exit 1; mkdir -p "$a/.claude/handoff" "$a/out"; ln -s ../../out "$a/.claude/handoff/archive"
  touch "$a/out/consumed-1.md" "$a/out/discarded-2.md"
  signals "$a"
  assert_eq "link=.claude/handoff/archive -> $a/out"$'\narchived_files=2' "$OUT" "$sh: a linked archive folder is named, and its files are counted"
  assert_eq "link=.claude/handoff/archive -> $a/out"$'\nlinks_checked=yes' "$(run_block "$sh" discard links "$a")" "$sh: discard's links block names a linked archive folder, which stops discard"

  # Files and fields that 1.x left behind change nothing.
  o="$(repo)" || exit 1; sha="$(first_sha "$o")"
  notes "$o" "$old" "$sha"
  signals "$o"; plain="$OUT"
  notes "$o" "$old" "$sha" "deferred-at: $(days_ago 0)"
  printf -- '---\nstale-day-threshold: 1\narchive-retention: 0\n---\n' > "$o/.claude/handoff/settings.md"
  touch "$o/.claude/handoff/snooze-until"
  signals "$o"
  assert_eq "$normal" "$plain" "$sh: before the 1.x leftovers"
  assert_eq "$plain" "$OUT" "$sh: 1.x leftovers give the same output"

  # No `folder=` line is how pickup and check know that nothing is saved.
  n="$(repo)" || exit 1
  signals "$n"
  assert_eq 'archived_files=0' "$OUT" "$sh: nothing saved, no state folder: only the archive count"
  mkdir -p "$n/.claude/handoff/archive"
  touch "$n/.claude/handoff/archive/consumed-1.md" "$n/.claude/handoff/archive/discarded-2.md" "$n/.claude/handoff/archive/x.txt"
  signals "$n"
  assert_eq 'archived_files=2' "$OUT" "$sh: nothing saved, two archived handoffs"
  # An archive that is there but can't be read is not empty: the count is unknown, so pickup still names the
  # archive, which is where a handoff from a cut-off session is.
  if [[ "$(id -u)" -eq 0 ]]; then
    echo "  skip: $sh: an unreadable archive folder (root can read it anyway)"
  else
    chmod 000 "$n/.claude/handoff/archive"
    OUT="$(run_block "$sh" pickup signals "$n")"
    chmod 755 "$n/.claude/handoff/archive"
    assert_eq 'archived_files=' "$OUT" "$sh: an archive folder that can't be read: no count"
  fi
  rm -r "$n/.claude/handoff/archive"; echo in-the-way > "$n/.claude/handoff/archive"
  signals "$n"
  assert_eq 'archived_files=' "$OUT" "$sh: a file where the archive folder goes: no count"
  rm "$n/.claude/handoff/archive"; ln -s none/a/b "$n/.claude/handoff/archive"
  signals "$n"
  assert_eq $'link=.claude/handoff/archive -> \narchived_files=' "$OUT" "$sh: an archive folder linked to a missing place: no count"
  # A state folder that can't be opened hides whether a handoff is saved. Without a line that says so, pickup would
  # report that nothing is saved, and check that nothing is archived.
  if [[ "$(id -u)" -eq 0 ]]; then
    echo "  skip: $sh: a state folder that can't be opened (root can open it anyway)"
  else
    p="$(repo)" || exit 1; notes "$p" "$old" "$(first_sha "$p")"
    for m in 000 600 644; do
      chmod "$m" "$p/.claude/handoff"; OUT="$(run_block "$sh" pickup signals "$p")"; chmod 755 "$p/.claude/handoff"
      assert_eq $'unreadable=.claude/handoff\narchived_files=' "$OUT" "$sh: a state folder at mode $m: named, and no count"
    done
    chmod 600 "$p/.claude"; OUT="$(run_block "$sh" pickup signals "$p")"; chmod 755 "$p/.claude"
    assert_eq $'unreadable=.claude\narchived_files=' "$OUT" "$sh: a .claude folder at mode 600: named, and no count"
    # Searching a folder is all it takes to read a file in it, so one that can't be listed is no reason to stop.
    chmod 100 "$p/.claude/handoff"; OUT="$(run_block "$sh" pickup signals "$p")"; chmod 755 "$p/.claude/handoff"
    assert_eq "$normal" "$OUT" "$sh: a state folder at mode 100: the handoff is read as usual"
  fi

  g="$(mk)" || exit 1
  notes "$g" "$old" abcdef1
  signals "$g"
  assert_eq $'days_old=11\nfolder=same\narchived_files=0' "$OUT" "$sh: outside git: no branch_now or commits_since line"
done
assert_eq "" "$CHANGED" "no run added, changed or removed a file"
summary
