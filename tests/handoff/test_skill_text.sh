#!/usr/bin/env bash
# Pins wording in handoff/skills/ that no block can prove: what pickup must always tell the user, and
# what no skill may mention or run.
# shellcheck disable=SC2016  # the needles below are literal text, `$` and backticks included
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib.sh"

SKILLS="$(cd "$(dirname "$0")/../.." && pwd)/handoff/skills"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
pickup="$(cat "$SKILLS/pickup/SKILL.md")"
files=()
while IFS= read -r f; do files+=("$f"); done < <(find "$SKILLS" -type f -name '*.md' | sort)
for skill in check discard pickup save; do
  assert_contains "$SKILLS/$skill/SKILL.md" "${files[*]}" "reads $skill/SKILL.md"
done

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

description="$(printf '%s\n' "$pickup" | sed -n 's/^description: //p' | head -1)"
assert_contains "continue where we left off" "$description" "pickup: the description carries the resume phrase"
assert_not_contains "SessionStart" "$description" "pickup: the description names no session-start notice"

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
