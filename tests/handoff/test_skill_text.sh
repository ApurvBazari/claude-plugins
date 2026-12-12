#!/usr/bin/env bash
# Pins wording in handoff/skills/ that no block can prove: what pickup must always tell the user, that
# save, pickup and discard look at the file again before they change it, what save does about a linked
# .gitignore, and what no skill may mention or run.
# shellcheck disable=SC2016  # the needles below are literal text, `$` and backticks included
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib.sh"

SKILLS="$(cd "$(dirname "$0")/../.." && pwd)/handoff/skills"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
pickup="$(cat "$SKILLS/pickup/SKILL.md")"
# Print the part of <skill>'s SKILL.md under the heading that starts with <heading>, up to the next
# heading of any level. A `# …` line in a fenced block is not a heading. Usage: section <skill> <heading>
section() {
  awk -v want="$2" '
    /^```/ { fenced = !fenced }
    !fenced && /^#+ / { on = index($0, want) == 1; next }
    on
  ' "$SKILLS/$1/SKILL.md"
}
# Print what <regex> matches in the text on stdin, each match once, in the order they first appear.
# Usage: in_order <regex>
in_order() { grep -oE -- "$1" | awk '!seen[$0]++'; }
files=()
while IFS= read -r f; do files+=("$f"); done < <(find "$SKILLS" -type f -name '*.md' | sort)
for skill in check discard pickup save; do
  assert_contains "$SKILLS/$skill/SKILL.md" "${files[*]}" "reads $skill/SKILL.md"
done

# An earlier command can leave the shell in a subfolder. A handoff saved there is one the next session doesn't
# find, and the block would look for links in one folder while the Write tool writes in another. So every skill
# says, before its first block, which folder it works in.
for pair in 'save:## Step 5' 'pickup:## Guard' 'check:## Step 1' 'discard:## Step 1'; do
  skill="${pair%%:*}"
  assert_eq $'The current folder is the one this session was started in, or the worktree it moved to. If an earlier command left the shell somewhere else, `cd` back first. Use that folder for every path in this skill, also with the Read\n```bash' "$(section "$skill" "${pair#*:}" | in_order 'The current folder is the one this session was started in, or the worktree it moved to\. If an earlier command left the shell somewhere else, `cd` back first\. Use that folder for every path in this skill, also with the Read|^```bash')" "$skill: works in the folder the session was started in"
done
assert_eq $'This handoff is in `<saved-from-cwd>`. Start the next session in that folder.\nSaved to `.claude/handoff/active.md`.' "$(section save '## Step 9' | in_order 'This handoff is in `<saved-from-cwd>`\. Start the next session in that folder\.|Saved to `\.claude/handoff/active\.md`\.')" "save: names that folder before its last line"

# The warning stands in the same quoted message as the notes, which pickup shows every time, and no
# line that holds it starts a condition.
shown="$(printf '%s\n' "$pickup" | awk '/^> \*\*Saved handoff\*\*/ { on = 1 } on && !/^>/ { exit } on')"
assert_contains "**Saved notes:**" "$shown" "pickup: one message shows the notes"
assert_contains "someone else may have written" "$shown" "pickup: that message carries the warning"
assert_eq "" "$(printf '%s\n' "$pickup" | grep -F 'someone else may have written' | grep -iE '(^|[^a-z])(if|when|unless|only)([^a-z]|$)')" "pickup: the warning has no condition"
assert_contains "one more backtick than the longest run" "$pickup" "pickup: the fence rule"
for name in Execute Edit Discard "Keep for later"; do
  assert_contains "- **$name" "$pickup" "pickup: offers $name"
done
assert_contains 'No saved handoff in `<current folder>`' "$pickup" "pickup: the nothing-saved message names the folder"

# A wrong folder or an old handoff has to be noticed before the user picks Execute.
assert_eq $'Resume here anyway?\nsingle-select, 4 options' "$(printf '%s\n' "$pickup" | in_order 'Resume here anyway\?|single-select, 4 options')" "pickup: the folder question comes before the four options"
assert_contains 'If `days_old` is 90 or more, add this line above "Saved notes": "This is `<days_old>` days old."' "$(section pickup '## Step 2')" "pickup: an old handoff: says how old it is"
assert_contains 'If `days_old` is 90 or more, or the block printed `folder=different`, name the first option **Execute**, without "(Recommended)".' "$(section pickup '## Step 4')" "pickup: an old handoff or another folder: recommends nothing"

description="$(printf '%s\n' "$pickup" | sed -n 's/^description: //p' | head -1)"
assert_contains "continue where we left off" "$description" "pickup: the description carries the resume phrase"
assert_not_contains "SessionStart" "$description" "pickup: the description names no session-start notice"

# Execute takes the handoff before it starts the work, so no other session picks up the same notes.
# Right before a file is archived it is read again, so nobody's unseen notes go to the archive.
execute="$(section pickup '### Execute')"
step6="$(section pickup '## Step 6')"
assert_eq $'Step 6\nAct on the notes' "$(printf '%s\n' "$execute" | in_order 'Step 6|Act on the notes')" "pickup: Execute archives before it acts on the notes"
assert_contains "I'll move the handoff to the archive, then act on the notes" "$(section pickup '## Step 4')" "pickup: the Execute option says so"
assert_contains 'move it back to `.claude/handoff/active.md`, and pickup will offer it again. Check first that no newer handoff is saved there.' "$execute" "pickup: Execute says how to get the notes back, with a warning"
assert_contains 'Do none of the work' "$execute" "pickup: Execute stops when another session took the handoff"
assert_eq $'read `.claude/handoff/active.md` again\n# handoff:archive' "$(printf '%s\n' "$step6" | in_order 'read `\.claude/handoff/active\.md` again|^# handoff:archive')" "pickup: Step 6 reads the file again before the block"
assert_contains 'The notes or the frontmatter changed' "$step6" "pickup: Step 6 says what to do when the file changed"

# A session that was cut off after Execute left its notes in the archive, and "continue where we left off" is
# what the user says next. So both ways in name the archive, and neither acts on a file there.
guard="$(section pickup '## Guard')"
assert_contains '- When `archived_files` is not 0, add to that line: "Handoffs already picked up or discarded are in `.claude/handoff/archive/`." Do not open those files on your own.' "$guard" "pickup: nothing saved: names the archive, and does not open it"
assert_eq $'When `archived_files` is not 0\nIf the user typed `/handoff:pickup`\nIf you started this skill from a phrase' "$(printf '%s\n' "$guard" | in_order 'When `archived_files` is not 0|If the user typed `/handoff:pickup`|If you started this skill from a phrase')" "pickup: nothing saved: that holds for the command and for a phrase"
assert_contains 'If you started this skill from a phrase, add nothing else. Leave this skill and carry on with what the user asked for.' "$guard" "pickup: nothing saved: a phrase goes on with the request"

# Edit waits for the user's typed answer, so another session has time to save new notes. They must not be
# overwritten, and they need their own age, commit count and folder answer. After Claude's own edit the
# Guard block's lines still hold, and running it again would only repeat the folder question.
edit="$(section pickup '### Edit')"
assert_eq $'read `.claude/handoff/active.md` again\nwith the Edit tool' "$(printf '%s\n' "$edit" | in_order 'read `\.claude/handoff/active\.md` again|with the Edit tool')" "pickup: Edit reads the file again before it changes it"
assert_eq 1 "$(printf '%s\n' "$edit" | grep -cE '\*\*The notes or the frontmatter changed\.\*\* Make no edit\..*run the block from the Guard again.*Step 1')" "pickup: Edit: notes from another session go back to the Guard, unedited"
assert_eq 1 "$(printf '%s\n' "$edit" | grep -cE '^3\. Only after your own edit.*go back to Step 2.*Do not run the block from the Guard again')" "pickup: Edit: its own edit goes back to Step 2, without the Guard block"
assert_contains 'If Edit or Step 6 sent you back to the Guard' "$(section pickup '## Step 3')" "pickup: a yes to the folder question is not carried over to new notes"

# discard asks about the file it read, so it reads it again before that file goes to the archive.
step4="$(section discard '## Step 4')"
assert_eq $'read `.claude/handoff/active.md` again\n# handoff:archive' "$(printf '%s\n' "$step4" | in_order 'read `\.claude/handoff/active\.md` again|^# handoff:archive')" "discard: Step 4 reads the file again before the block"
assert_contains 'go back to Step 2' "$step4" "discard: a changed file is asked about again"
assert_contains '**It is gone.** Tell the user another session already took it, and stop.' "$step4" "discard: a file that is gone stops it"

# save's questions leave another session time to save as well. Its notes must not be replaced unseen.
step8="$(section save '## Step 8')"
assert_eq $'look at `.claude/handoff/active.md` again\nWrite `.claude/handoff/active.md`' "$(printf '%s\n' "$step8" | in_order '(look at|Write) `\.claude/handoff/active\.md`( again)?')" "save: Step 8 looks at the file again before it writes"
assert_eq $'**It is now a link.** Do not open it.\nRead it again' "$(printf '%s\n' "$step8" | in_order '\*\*It is now a link\.\*\* Do not open it\.|Read it again')" "save: a file that became a link is not opened"
assert_contains 'Tell the user that it is now a link and that nothing was saved, and stop.' "$step8" "save: and stops the save"
assert_contains 'If it appeared or changed since Step 6, do not write: say so, go back to Step 6' "$step8" "save: newer notes are asked about, not replaced"
assert_contains 'Otherwise write it now, without asking again.' "$step8" "save: an unchanged file is written without another question"
# Append keeps the old notes. When another session took them in the meantime, they would be offered twice.
assert_contains '**It is gone, and the user picked Append.** Say that another session took the old handoff, and write only the new notes.' "$step8" "save: old notes that another session took are not saved again"
assert_contains '**It is not there.** Write the handoff now, without asking again.' "$step8" "save: no file in the way: it is written without another question"

# A write can fail, or the user can refuse the permission for it. A way around it would put the notes where
# nobody looks or change what a link stands for, and a silent failure would lose them.
assert_contains 'If creating the folder or writing the file fails, or the user refuses the permission for it, do not work around it: do not create the folder a link leads to, do not change a link, and do not save anywhere else.' "$step8" "save: a failed write is not worked around"
assert_contains 'Tell the user that nothing was saved, with the error, and show the new notes so they are not lost. If Step 7 changed `.gitignore`, say that too. Then stop.' "$step8" "save: and the user is told, and keeps the notes"
assert_contains 'If `.gitignore` can'"'"'t be changed, or the user refuses the permission for it, say so and go on to Step 8.' "$(section save '## Step 7')" "save: a .gitignore that can't be changed does not stop the save"

# While a question waits, active.md can become a link, and the Read tool would follow it. So each place that
# reads it again looks with `ls -l` first. The target that prints is raw text from the disk: never shown.
for pair in 'pickup:### Edit' 'pickup:## Step 6' 'discard:## Step 4'; do
  again="$(section "${pair%%:*}" "${pair#*:}")"
  assert_eq $'`ls -l .claude/handoff/active.md`\nIf it is now a link\nread `.claude/handoff/active.md` again' "$(printf '%s\n' "$again" | in_order '`ls -l \.claude/handoff/active\.md`|If it is now a link|read `\.claude/handoff/active\.md` again')" "$pair: looks for a link before it reads the file again"
  assert_eq 1 "$(printf '%s\n' "$again" | grep -cE 'If it is now a link, do not open( or move)? it, and change nothing\. Tell the user that it is now a link, and stop\.')" "$pair: a file that became a link is not opened, and stops the skill"
done
assert_contains 'that it is now a link, and stop. Do none of the work.' "$step6" "pickup: Execute does none of the work then"
for pair in 'pickup:### Edit' 'pickup:## Step 6' 'discard:## Step 4' 'save:## Step 8'; do
  assert_contains 'Never show the target that `ls -l` prints.' "$(section "${pair%%:*}" "${pair#*:}")" "$pair: the link's raw target is not shown"
done

# Moving an archived file back replaces whatever is saved there by then. Both ways to discard say it alike.
for pair in 'pickup:### Discard' 'discard:## Step 4'; do
  assert_contains '"Handoff discarded. It is kept at `<path>`. To get it back, move it to `.claude/handoff/active.md`. Check first that no newer handoff is saved there."' "$(section "${pair%%:*}" "${pair#*:}")" "$pair: the discard message"
done

# An archive block that printed nothing did not run, so the file has not moved. Said once per file.
for skill in pickup discard; do
  assert_eq 1 "$(grep -cF '**Neither line**: the block did not run. Treat it as `not_archived=` with the file still there' "$SKILLS/$skill/SKILL.md")" "$skill: an archive block that did not run moved nothing"
done

# A cloned project can ship .gitignore as a link, and adding a line would change the file behind it.
step7="$(section save '## Step 7')"
assert_contains 'a `link=` line names `.gitignore`' "$step7" "save: Step 7 looks for a linked .gitignore"
assert_contains '`.gitignore` is a link to `<where it leads>`, so I did not change it.' "$step7" "save: and tells the user it was not changed"
assert_contains 'Current versions of git do not read a linked `.gitignore`.' "$step7" "save: and claims no more about git than was tested"
assert_contains 'no `link=` line names `.gitignore`' "$(cat "$SKILLS/save/references/prompts/gitignore.md")" "save: the question's own page says the same"

# Links can arrive with a cloned project. No skill opens a linked active.md.
for skill in check discard pickup save; do
  assert_eq 1 "$(grep -cE 'names `\.claude/handoff/active\.md`.*[Dd]o not open .*[Ss]top' "$SKILLS/$skill/SKILL.md")" "$skill: a linked active.md: do not open it, and stop"
done
# A linked folder is where the change would land, so the user has to read where it finally leads. A
# backtick in that text could end the quoting, and there is no text at all when the place can't be found
# or on an older Mac. Then it can't be shown, and the skills that change files stop there, before they
# offer anything.
unshown="and I can't show safely where it leads"
for pair in 'pickup:## Guard' 'discard:## Step 1' 'save:## Step 5'; do
  skill="${pair%%:*}"; links="$(section "$skill" "${pair#*:}")"
  assert_eq 1 "$(printf '%s\n' "$links" | grep -cE 'the text after `->` is empty or holds a backtick.*[Ss]top')" "$skill: a linked folder whose destination is empty or holds a backtick: stop"
  assert_contains "$unshown" "$links" "$skill: and the user is told why"
done
for pair in 'pickup:## Guard' 'discard:## Step 1' 'save:## Step 5' 'check:## Step 1'; do
  skill="${pair%%:*}"; links="$(section "$skill" "${pair#*:}")"
  assert_contains "the place the link finally leads to, or nothing when that place can't be found." "$links" "$skill: says that the text is the final place, and when there is none"
  assert_contains 'When that text is empty or holds a backtick, show `unknown` instead.' "$links" "$skill: otherwise such a destination is shown as unknown"
done
assert_eq "$unshown"$'\nSave there' "$(section save '## Step 5' | in_order "$unshown|Save there")" "save: that stop comes before the Save there question"

# What 2.0.0 dropped, and what the plugin directory refuses.
for gone in 'snooze' 'settings\.md' 'SessionStart' 'CLAUDE_PLUGIN_ROOT' '(^|[^a-z])eval([^a-z]|$)' '\.sh([^a-z]|$)'; do
  assert_eq "" "$(grep -niE -- "$gone" "${files[@]}" | sed "s|$SKILLS/||")" "no skill file mentions $gone"
done

# Print each line that runs git without the guard: in a fenced block, or as an inline `git …` span.
unguarded() { # <file…>
  awk '
    FNR == 1 { fenced = 0 }
    /^[ \t>]*```/ { fenced = !fenced; next }
    {
      line = $0
      gsub(/GIT_NO_LAZY_FETCH=1 git -C "\$d" (rev-parse --short HEAD|branch --show-current|rev-list --count) /, "", line)
      if (fenced ? line ~ /(^|[^A-Za-z0-9_.\/-])git([ \t]|$)/ : line ~ /`git[ \t]/) print FILENAME ":" FNR ": " $0
    }
  ' "$@"
}
fence='```'
printf '%s\n' "${fence}bash" 'git status' 'x="$(git branch --show-current)"' 'cd y && git log' \
  'GIT_NO_LAZY_FETCH=1 git -C "$d" status ' 'git -C "$d" rev-parse --short HEAD ' \
  'GIT_NO_LAZY_FETCH=1 git rev-list --count "a..HEAD"' "$fence" 'Run `git ls-files` first.' > "$TMP/bad.md"
printf '%s\n' "${fence}bash" 'b="$(GIT_NO_LAZY_FETCH=1 git -C "$d" branch --show-current 2>/dev/null)"' \
  'while [ ! -e "$d/.git" ]; do :; done' 'grep x .gitignore' "$fence" 'A git repository, and its `.gitignore`.' > "$TMP/good.md"
assert_eq 7 "$(unguarded "$TMP/bad.md" | grep -c .)" "control: the git check catches 7 unguarded shapes"
assert_eq "" "$(unguarded "$TMP/good.md")" "control: the git check passes guarded and harmless lines"
assert_eq "" "$(unguarded "${files[@]}" | sed "s|$SKILLS/||")" "every git call in the skills is guarded"
for skill in save pickup check; do
  assert_eq 2 "$(grep -cF 'GIT_NO_LAZY_FETCH=1 git -C "$d"' "$SKILLS/$skill/SKILL.md")" "$skill runs git twice, guarded"
done
summary
