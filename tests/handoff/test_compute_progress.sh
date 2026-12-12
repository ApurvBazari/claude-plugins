#!/usr/bin/env bash
# Regression tests for handoff/scripts/compute-progress.sh.
#
# Anchors the progress-file contract (DIR-9): the script writes raw `key=value`
# lines to <project>/.claude/handoff/progress.txt, and the check and pickup skills
# show that file with `cat` and remove it in the same command. When the script can't or
# won't use the file, it prints the same lines itself and exits 1 (P8, P9). Nothing runs the
# values as code, so a hostile value (from settings.md, a handoff file that came
# with a clone, a branch name or a folder name) must read back byte-identical and
# never execute. The retention field is read straight from settings.md frontmatter
# and is the most exposed surface.

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/../.." && pwd)"
SCRIPT="$REPO_ROOT/handoff/scripts/compute-progress.sh"
# shellcheck disable=SC1091
. "$HERE/lib.sh"

# The exact line both skills run. It is matched as a fixed string in P7 and run as-is
# in P2/P3, so the skills' own command is what the hostile cases exercise.
# shellcheck disable=SC2016
SKILL_LINE='bash "${CLAUDE_PLUGIN_ROOT}/scripts/compute-progress.sh" "$(pwd)" && { cat .claude/handoff/progress.txt; rm -f .claude/handoff/progress.txt; }'

START_CWD="$(pwd)"
canary_dir="$(mktemp -d)"
sandbox="$(mktemp -d)"
p5_dir=""
finish() {
  [[ -n "$p5_dir" && -d "$p5_dir" ]] && chmod 755 "$p5_dir"
  rm -rf "$canary_dir" "$sandbox"
  cleanup
}
trap finish EXIT
setup_fake_project >/dev/null

write_settings() {
  mkdir -p "$FIXTURE_ROOT/.claude/handoff"
  cat > "$FIXTURE_ROOT/.claude/handoff/settings.md" <<EOF
---
archive-retention: $1
---
EOF
}

# One signal from the fixture project, read back from the file the script writes.
pv() { progress_value "$FIXTURE_ROOT" "$1"; }

# Write an active.md carrying a saved-at, so iso_to_epoch runs (days_old is derived from it).
write_active_saved_at() {
  mkdir -p "$FIXTURE_ROOT/.claude/handoff"
  cat > "$FIXTURE_ROOT/.claude/handoff/active.md" <<EOF
---
saved-at: $1
---
EOF
}

# Fail when any file named <name>* exists anywhere under the sandbox or in the test's own cwd.
assert_no_canary() { # <name> <label>
  local hits
  hits="$(find "$sandbox" "$canary_dir" -name "$1*" 2>/dev/null; ls -d "$START_CWD/$1"* 2>/dev/null)"
  if [[ -z "$hits" ]]; then
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: $2"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: $2"; echo "       found: $hits"
  fi
}

# Case 1: $(...) substitution must not execute
write_settings "\$(touch $canary_dir/pwned-dollar && echo 99)"
got="$(pv retention_value)"
assert_eq "10" "$got" "command substitution defaults to 10"
if [[ ! -e "$canary_dir/pwned-dollar" ]]; then
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: command substitution did not execute"
else
  FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: command substitution executed"
fi

# Case 2: backtick substitution must not execute
write_settings "\`touch $canary_dir/pwned-backtick\`"
got="$(pv retention_value)"
assert_eq "10" "$got" "backtick substitution defaults to 10"
if [[ ! -e "$canary_dir/pwned-backtick" ]]; then
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: backticks did not execute"
else
  FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: backticks executed"
fi

# Case 3: happy path — integer 5
write_settings "5"
assert_eq "5" "$(pv retention_value)" "happy path: integer 5"

# Case 4: happy path — 0 (every-write-prunes mode per CLAUDE.md)
write_settings "0"
assert_eq "0" "$(pv retention_value)" "happy path: 0 preserved"

# Case 5: happy path — unlimited
write_settings "unlimited"
assert_eq "unlimited" "$(pv retention_value)" "happy path: unlimited preserved"

# Case 6: -1 normalizes to unlimited (H6 — display/prune agreement via hf_normalize_retention)
write_settings "-1"
assert_eq "unlimited" "$(pv retention_value)" "happy path: -1 normalizes to unlimited"

# Case 7: garbage value collapses to default
write_settings "bogus"
assert_eq "10" "$(pv retention_value)" "garbage value defaults to 10"

# Case 8: empty value collapses to default
write_settings ""
assert_eq "10" "$(pv retention_value)" "empty value defaults to 10"

# Case 9: no settings file at all defaults to 10
rm -f "$FIXTURE_ROOT/.claude/handoff/settings.md"
assert_eq "10" "$(pv retention_value)" "absent settings.md defaults to 10"

# Case 10: a tz-offset ISO saved-at parses through iso_to_epoch — exercises the BSD
# `date -j -f "...%z"` fallback (macOS) added for hand-edited offset timestamps. The only
# previously-covered surface was retention parsing; iso_to_epoch was never run by any case.
write_active_saved_at "2020-06-01T12:00:00-0500"
days_got="$(pv days_old)"
if [[ "$days_got" =~ ^[0-9]+$ ]] && [[ "$days_got" -gt 0 ]]; then
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: tz-offset saved-at parsed via iso_to_epoch (days_old=$days_got)"
else
  FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: tz-offset saved-at did not parse (days_old=$days_got)"
fi

# Case 11: hostile frontmatter values never execute, and the 1.1.0 fields come back
# as plain tokens.
cat > "$FIXTURE_ROOT/.claude/handoff/active.md" <<FM
---
saved-at: 2026-10-01T00:00:00Z
saved-at-sha: \$(touch $canary_dir/pwned-sha)
saved-at-branch: \$(touch $canary_dir/pwned-branch)
---
body
FM
fields="$(pv branch_changed)|$(pv commits_past)|$(pv stale)|$(pv tracked_in_git)"
if [[ ! -e "$canary_dir/pwned-sha" && ! -e "$canary_dir/pwned-branch" ]]; then
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: hostile frontmatter values did not execute"
else
  FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: hostile frontmatter value executed"
fi
assert_eq "yes|unknown|no|no" "$fields" "branch_changed/commits_past/stale/tracked_in_git are plain tokens"

# Case 12: a saved-at-sha that looks like a git option never reaches git as one.
# Before the hex check, `git rev-list --count "--output=<path>..HEAD"` created <path>..HEAD,
# so a handoff committed to a repo could make /handoff:pickup write a file.
cat > "$FIXTURE_ROOT/.claude/handoff/active.md" <<FM
---
saved-at: 2026-10-01T00:00:00Z
saved-at-sha: --output=$canary_dir/pwned-option
saved-at-branch: main
---
body
FM
commits_got="$(pv commits_past)"
if ! compgen -G "$canary_dir/pwned-option*" >/dev/null; then
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: an option-shaped saved-at-sha wrote no file"
else
  FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: an option-shaped saved-at-sha reached git as an option"
fi
assert_eq "unknown" "$commits_got" "a non-hex saved-at-sha counts as unknown"

# A real short sha still counts commits.
real_sha="$(cd "$FIXTURE_ROOT" && git rev-parse --short HEAD)"
(cd "$FIXTURE_ROOT" && git commit -q --allow-empty -m one && git commit -q --allow-empty -m two)
sed -i.bak "s|^saved-at-sha: .*|saved-at-sha: $real_sha|" "$FIXTURE_ROOT/.claude/handoff/active.md" && rm -f "$FIXTURE_ROOT/.claude/handoff/active.md.bak"
commits_got="$(pv commits_past)"
assert_eq "2" "$commits_got" "a valid hex saved-at-sha still counts commits past it"

# P1: file shape. One run writes progress.txt with exactly 13 lines, its keys in the
# documented order, prints nothing on stdout, exits 0 and leaves no temp file.
progress_file="$FIXTURE_ROOT/.claude/handoff/progress.txt"
rm -f "$progress_file"
p1_out="$(bash "$SCRIPT" "$FIXTURE_ROOT")"; p1_rc=$?
assert_eq "0" "$p1_rc" "P1: the script exits 0"
assert_eq "" "$p1_out" "P1: the script prints nothing on stdout"
assert_file_exists "$progress_file"
assert_eq "13" "$(wc -l < "$progress_file" 2>/dev/null | tr -d ' ')" "P1: progress.txt has exactly 13 lines"
assert_eq "days_old,stale,stale_day_threshold,stale_commit_threshold,current_branch,branch_changed,commits_past,progress_tags,cwd_match,tracked_in_git,snooze_remaining,archive_count,retention_value" \
  "$(cut -d= -f1 < "$progress_file" 2>/dev/null | paste -sd, -)" "P1: keys in the documented order"
assert_eq "" "$(find "$FIXTURE_ROOT/.claude/handoff" -name '.progress.*' 2>/dev/null)" "P1: no temp file is left behind"

# P2: a hostile branch name. git allows quotes, $( ) and backticks in a branch name
# (it refuses spaces). The value must read back byte-identical, and neither the read
# nor the skills' own command may run it.
root2="$sandbox/p2"
mkdir -p "$root2/.claude/handoff" "$sandbox/cwd"
(cd "$root2" && git init -q && git commit -q --allow-empty -m init)
# shellcheck disable=SC2016
hostile_branch='it'\''s-"q"-$(touch${IFS}pwned)-`id`'
(cd "$root2" && git checkout -q -b "$hostile_branch")
assert_eq "$hostile_branch" "$(cd "$sandbox/cwd" && progress_value "$root2" current_branch)" \
  "P2: a hostile branch name reads back byte-identical"
p2_out="$(cd "$root2" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/handoff" bash -c "$SKILL_LINE")"
assert_contains "current_branch=$hostile_branch" "$p2_out" "P2: the skills' command shows the hostile branch as text"
assert_file_absent "$root2/.claude/handoff/progress.txt"
assert_no_canary pwned "P2: no pwned file in the project, beside it, or in the test's cwd"

# The apostrophe above leaves a quote open, so a shell that ran the file as code would stop
# at a syntax error before reaching $(touch …), and that canary could never appear. This
# branch has balanced quotes: if the skills' command ever runs the file, its canary appears.
# shellcheck disable=SC2016
live_branch='its-"q"-$(touch${IFS}livecanary)-`id`'
(cd "$root2" && git checkout -q -b "$live_branch")
p2_live="$(cd "$root2" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/handoff" bash -c "$SKILL_LINE")"
assert_contains "current_branch=$live_branch" "$p2_live" "P2: the skills' command shows a branch with balanced quotes as text"
assert_no_canary livecanary "P2: the skills' command never runs that branch name"

# P3: a hostile project root. The file lands inside it, nothing new appears beside it,
# and the name never runs.
root3="$sandbox/my proj it's \"x\" \$(touch\${IFS}pwned2)"
mkdir -p "$root3/.claude/handoff"
(cd "$root3" && git init -q && git commit -q --allow-empty -m init)
beside_before="$(ls -A "$sandbox")"
p3_out="$(cd "$sandbox/cwd" && bash "$SCRIPT" "$root3")"; p3_rc=$?
assert_eq "0" "$p3_rc" "P3: the script exits 0 for a hostile root"
assert_eq "" "$p3_out" "P3: the script prints nothing on stdout"
assert_file_exists "$root3/.claude/handoff/progress.txt"
p3_skill="$(cd "$root3" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/handoff" bash -c "$SKILL_LINE")"
assert_contains "retention_value=10" "$p3_skill" "P3: the skills' command reads the file inside the hostile root"
assert_file_absent "$root3/.claude/handoff/progress.txt"
assert_eq "$beside_before" "$(ls -A "$sandbox")" "P3: nothing new appears beside the project"
assert_no_canary pwned2 "P3: no pwned2 file anywhere"

# P4: the em dash survives as raw UTF-8 text.
set_snooze_marker "$FIXTURE_ROOT" -3600
assert_eq "snooze expired — will surface at next SessionStart" "$(pv snooze_remaining)" \
  "P4: an expired snooze reads back with its em dash intact"
rm -f "$FIXTURE_ROOT/.claude/handoff/snooze-until"

# P5: when the file can't be written, the script says so on stderr and exits non-zero,
# so the skills' `&& cat` shows nothing stale. P9 checks the values it prints then.
root5="$sandbox/p5"
mkdir -p "$root5/.claude/handoff"
p5_dir="$root5/.claude/handoff"
if [[ "$(id -u)" -eq 0 ]]; then
  echo "  skip: P5 (running as root, so chmod 555 cannot make the folder unwritable)"
else
  chmod 555 "$p5_dir"
  p5_err="$(bash "$SCRIPT" "$root5" 2>&1 >/dev/null)"; p5_rc=$?
  chmod 755 "$p5_dir"
  if [[ "$p5_rc" -ne 0 ]]; then
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P5: an unwritable folder makes the script exit non-zero ($p5_rc)"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: P5: the script exited 0 though it could not write progress.txt"
  fi
  assert_contains "cannot write" "$p5_err" "P5: stderr says the file cannot be written"
  assert_file_absent "$p5_dir/progress.txt"
fi

# P6: quote edges (ruling 14). A saved branch or folder that ends in a quote is not a
# quoted value, so it must compare equal to the real one.
(cd "$FIXTURE_ROOT" && git checkout -q -b 'fix-"q"')
dir6="$sandbox/dir-\"x\""
mkdir -p "$dir6"
write_active_handoff "2026-10-01T00:00:00Z" deadbee 'fix-"q"' "$dir6"
assert_eq "no" "$(cd "$dir6" && pv branch_changed)" "P6: saved-at-branch fix-\"q\" on that branch → branch_changed=no"
assert_eq "match" "$(cd "$dir6" && pv cwd_match)" "P6: saved-from-cwd ending in \"x\", run from there → cwd_match=match"

# P7: no eval anywhere in handoff's shipped .md/.sh (DIR-9 pin; the CHANGELOG may
# describe history). Both skills run the same fixed line.
p7_hits="$(cd "$REPO_ROOT" && grep -rniw eval handoff --include='*.md' --include='*.sh' | grep -v '/CHANGELOG.md:')"
assert_eq "" "$p7_hits" "P7: no eval in handoff's .md/.sh outside the CHANGELOG"
for skill in check pickup; do
  if grep -F -- "$SKILL_LINE" "$REPO_ROOT/handoff/skills/$skill/SKILL.md" >/dev/null; then
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P7: $skill/SKILL.md runs the progress-file line"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: P7: $skill/SKILL.md does not contain the progress-file line"
  fi
done

# P8: a symlinked state folder. A cloned repo can ship `.claude` or `.claude/handoff` as a
# link to a folder elsewhere, and mkdir, mktemp and mv would all follow it. The script must
# refuse and write nothing there, and the skills' own line (read from check/SKILL.md, not
# retyped) must show the script's own 13 lines, and neither show nor remove anything there.
# shellcheck disable=SC2016
CHECK_LINE="$(grep -m1 '^bash "${CLAUDE_PLUGIN_ROOT}/scripts/compute-progress.sh"' "$REPO_ROOT/handoff/skills/check/SKILL.md")"
if [[ -n "$CHECK_LINE" ]]; then
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P8: read the progress line from check/SKILL.md"
else
  FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: P8: no progress line found in check/SKILL.md"
fi
sentinel="$sandbox/sentinel.txt"
printf 'sentinel: a file outside the project that handoff must not touch\n' > "$sentinel"

p8_case() { # <label> <hostile-root> <sentinel copy outside the project>
  local label="$1" root="$2" target="$3" err rc out
  err="$(cd "$sandbox/cwd" && bash "$SCRIPT" "$root" 2>&1 >/dev/null)"; rc=$?
  if [[ "$rc" -ne 0 ]]; then
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P8: $label: the script exits non-zero ($rc)"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: P8: $label: the script exited 0 through a symlinked folder"
  fi
  assert_contains "refusing" "$err" "P8: $label: stderr says it refuses"
  if cmp -s "$sentinel" "$target"; then
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P8: $label: the outside progress.txt is byte-identical after the script"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: P8: $label: the script changed or removed the outside progress.txt"
  fi
  assert_eq "" "$(find "$(dirname "$target")" -name '.progress.*' 2>/dev/null)" "P8: $label: no temp file outside the project"
  out="$(cd "$root" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/handoff" bash -c "$CHECK_LINE" 2>/dev/null)"
  assert_not_contains "sentinel" "$out" "P8: $label: check's line doesn't show the outside folder's file"
  assert_eq "13" "$(printf '%s\n' "$out" | grep -c '=')" "P8: $label: check's line shows the script's 13 values"
  if cmp -s "$sentinel" "$target"; then
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P8: $label: the outside progress.txt survives check's line"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: P8: $label: check's line read through or removed the outside progress.txt"
  fi
}

outside_a="$sandbox/outside-a"
mkdir -p "$outside_a" "$sandbox/p8a/.claude"
cp "$sentinel" "$outside_a/progress.txt"
ln -s "$outside_a" "$sandbox/p8a/.claude/handoff"
p8_case ".claude/handoff is a link" "$sandbox/p8a" "$outside_a/progress.txt"

outside_b="$sandbox/outside-b"
mkdir -p "$outside_b/handoff" "$sandbox/p8b"
cp "$sentinel" "$outside_b/handoff/progress.txt"
ln -s "$outside_b" "$sandbox/p8b/.claude"
p8_case ".claude is a link" "$sandbox/p8b" "$outside_b/handoff/progress.txt"

# `.claude` linked to an empty folder. The case above can't tell a script that creates
# `handoff` through the link from one that refuses first, because that folder is already
# there. Here nothing at all may appear in the outside folder.
outside_f="$sandbox/outside-f"
mkdir -p "$outside_f" "$sandbox/p8f"
ln -s "$outside_f" "$sandbox/p8f/.claude"
assert_contains "refusing" "$(bash "$SCRIPT" "$sandbox/p8f" 2>&1 >/dev/null)" "P8: .claude linked to an empty folder is refused"
assert_eq "" "$(ls -A "$outside_f")" "P8: .claude linked to an empty folder: nothing is created in it"

# A dangling link is refused as a link, not just failed by mkdir, and nothing is created where it points.
mkdir -p "$sandbox/p8c/.claude"
ln -s "$sandbox/nowhere" "$sandbox/p8c/.claude/handoff"
assert_contains "refusing" "$(bash "$SCRIPT" "$sandbox/p8c" 2>&1 >/dev/null)" "P8: a dangling .claude/handoff link is refused"
assert_file_absent "$sandbox/nowhere"

# The check after mkdir: a fake mkdir (sandbox bin, this one run only) swaps .claude/handoff
# for a link the moment it creates it, standing in for a race between the link test and
# mkdir. The resolved-folder check must still refuse, and the outside file must survive.
outside_d="$sandbox/outside-d"
mkdir -p "$outside_d" "$sandbox/fakebin" "$sandbox/p8d"
cp "$sentinel" "$outside_d/progress.txt"
cat > "$sandbox/fakebin/mkdir" <<'EOF'
#!/usr/bin/env bash
/bin/mkdir "$@" || exit
target="${!#}"
/bin/rm -rf "$target" && /bin/ln -s "$P8_OUTSIDE" "$target"
EOF
chmod +x "$sandbox/fakebin/mkdir"
p8d_err="$(PATH="$sandbox/fakebin:$PATH" P8_OUTSIDE="$outside_d" bash "$SCRIPT" "$sandbox/p8d" 2>&1 >/dev/null)"
assert_contains "refusing" "$p8d_err" "P8: a link swapped in after the link test is refused by the resolved-folder check"
if cmp -s "$sentinel" "$outside_d/progress.txt"; then
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P8: the outside progress.txt survives the swapped-in link"
else
  FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: P8: the script wrote through a link swapped in after the link test"
fi

# The `rm -f` before the move: the state folder is real, but a planted progress.txt is a link
# to a folder elsewhere. `mv -f` onto a link to a folder moves the temp file into that folder,
# so the script must remove the old progress.txt first. The run exits 0, nothing lands outside,
# and the new progress.txt is a regular file that check's own line then shows and removes.
outside_e="$sandbox/outside-e"
root8e="$sandbox/p8e"
mkdir -p "$outside_e" "$root8e/.claude/handoff"
(cd "$root8e" && git init -q && git commit -q --allow-empty -m init)
ln -s "$outside_e" "$root8e/.claude/handoff/progress.txt"
(cd "$sandbox/cwd" && bash "$SCRIPT" "$root8e" >/dev/null 2>&1); p8e_rc=$?
assert_eq "0" "$p8e_rc" "P8: progress.txt is a link to an outside folder: the script exits 0"
assert_eq "" "$(ls -A "$outside_e")" "P8: progress.txt link: nothing lands in the outside folder"
if [[ -f "$root8e/.claude/handoff/progress.txt" && ! -L "$root8e/.claude/handoff/progress.txt" ]]; then
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P8: progress.txt link: the script leaves a regular progress.txt in its place"
else
  FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: P8: progress.txt link: progress.txt is not a regular file after the script"
fi
p8e_out="$(cd "$root8e" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/handoff" bash -c "$CHECK_LINE" 2>/dev/null)"
assert_contains "retention_value=10" "$p8e_out" "P8: progress.txt link: check's line shows the new file"
assert_file_absent "$root8e/.claude/handoff/progress.txt"
assert_eq "" "$(ls -A "$outside_e")" "P8: progress.txt link: the outside folder is still empty after check's line"

# P9: the values survive a run that can't or won't use the file. Pickup's wrong-folder question,
# its stale archive and its committed-to-git warning, and check's snooze line, all need them, so
# the script prints the same 13 lines on stdout before it exits 1.
p9_case() { # <label> <root> <folder that must not change> <cwd_match> <stale> <snooze_remaining> <tracked_in_git>
  local label="$1" root="$2" watched="$3" before out rc key
  before="$(find "$watched" -exec ls -ld {} + ; find "$watched" -type f -exec cksum {} +)"
  out="$(cd "$root" && bash "$SCRIPT" "$(pwd)" 2>/dev/null)"; rc=$?
  assert_eq "1" "$rc" "P9: $label: the script exits 1"
  assert_eq "days_old,stale,stale_day_threshold,stale_commit_threshold,current_branch,branch_changed,commits_past,progress_tags,cwd_match,tracked_in_git,snooze_remaining,archive_count,retention_value" \
    "$(printf '%s\n' "$out" | cut -d= -f1 | paste -sd, -)" "P9: $label: the 13 lines are printed, in the documented order"
  shift 3
  for key in cwd_match stale snooze_remaining tracked_in_git; do
    assert_eq "$1" "$(printf '%s\n' "$out" | sed -n "s/^$key=//p")" "P9: $label: $key"
    shift
  done
  assert_eq "$before" "$(find "$watched" -exec ls -ld {} + ; find "$watched" -type f -exec cksum {} +)" "P9: $label: nothing is written or changed in the state folder"
}

p9_handoff() { # <state folder> <days ago> <saved-from-cwd> <snooze marker offset in seconds>
  local at
  at="$(date -u -d "@$(( $(date +%s) - $2 * 86400 ))" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
        || date -u -r "$(( $(date +%s) - $2 * 86400 ))" +%Y-%m-%dT%H:%M:%SZ)"
  mkdir -p "$1"
  printf -- '---\nsaved-at: %s\nsaved-from-cwd: %s\n---\nbody\n' "$at" "$3" > "$1/active.md"
  # set_snooze_marker takes a project root, so touch the marker here by the same rule.
  touch -d "$(date -u -d "@$(( $(date +%s) + $4 ))" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
              || date -u -r "$(( $(date +%s) + $4 ))" +%Y-%m-%dT%H:%M:%SZ)" "$1/snooze-until"
}

# The user's own `.claude` is a link to a folder elsewhere, with an old, snoozed handoff saved
# from another folder.
root9a="$sandbox/p9a"
mkdir -p "$root9a"
(cd "$root9a" && git init -q && git commit -q --allow-empty -m init)
p9_handoff "$sandbox/outside-9a/handoff" 194 /somewhere/else 21600
ln -s "$sandbox/outside-9a" "$root9a/.claude"
p9_case "symlinked .claude" "$root9a" "$sandbox/outside-9a" mismatch yes "snoozed (6h remaining)" unknown

# A folder the script can't write in, with a recent handoff saved here and committed to git.
root9b="$sandbox/p9b"
mkdir -p "$root9b"
p9_handoff "$root9b/.claude/handoff" 2 "$root9b" -3600
(cd "$root9b" && git init -q && git add -f .claude/handoff/active.md && git commit -q -m handoff)
if [[ "$(id -u)" -eq 0 ]]; then
  echo "  skip: P9 unwritable folder (running as root, so chmod 555 cannot make it unwritable)"
else
  chmod 555 "$root9b/.claude/handoff"
  p9_case "unwritable folder" "$root9b" "$root9b/.claude" match no "snooze expired — will surface at next SessionStart" yes
  chmod 755 "$root9b/.claude/handoff"
fi

# P10: a folder whose name ends in a newline. The skills pass "$(pwd)", which loses that
# newline, so the script gets a path that doesn't exist. It must not create that folder.
root10="$sandbox/p10/tn"$'\n'
mkdir -p "$root10/.claude/handoff"
p10_out="$(cd "$root10" && CLAUDE_PLUGIN_ROOT="$REPO_ROOT/handoff" bash -c "$CHECK_LINE" 2>/dev/null)"
assert_file_absent "$sandbox/p10/tn"
assert_eq "13" "$(printf '%s\n' "$p10_out" | grep -c '=')" "P10: the values are printed when the project root doesn't exist"
assert_contains "cannot write" "$(bash "$SCRIPT" "$sandbox/p10/tn" 2>&1 >/dev/null)" "P10: stderr says the file cannot be written"

# P11: what the skills do with those lines. Both use the script's own output like the file's,
# and neither guesses when nothing at all was printed.
pin() { # <skill> <fixed text> <label>
  assert_contains "$2" "$(cat "$REPO_ROOT/handoff/skills/$1/SKILL.md")" "P11: $1/SKILL.md $3"
}
for skill in check pickup; do
  pin "$skill" "it prints the same lines itself and says why on stderr: use them the same way, and tell the user what stderr said" "uses the lines the script prints itself"
done
pin pickup 'compare `saved-from-cwd` with the current folder yourself, and ask the Step 4 question unless they match' "asks about the folder when nothing printed"
# archive-active.sh would move the file inside the folder the link points to, so a stale handoff
# behind a link is never archived without asking.
pin pickup "If the script refused a symlink, don't archive here" "never archives through a link without asking"
pin pickup 'go on to Step 3: the user can still choose Discard in Step 5' "goes on to the normal question instead"
pin pickup 'If `tracked_in_git` is `yes`, add one line before the question:' "warns when the handoff is committed"
pin pickup "this handoff file is committed to the repository, so someone other than you may have written it. Read it before choosing Execute." "says it is committed"
pin pickup 'If it is `unknown`, add this line instead:' "warns when it can't tell"
pin pickup "I couldn't tell whether this handoff file came with the repository, so someone other than you may have written it. Read it before choosing Execute." "says it couldn't tell"
pin check '- **Unknown** if the progress command printed no lines' "answers Unknown, not Yes, when nothing printed"

# P12: tracked_in_git. git never matches a path behind a link, so asking it for
# `.claude/handoff/active.md` from the root answered "no" for a repo that commits
# `.claude -> conf` with the handoff in it, and pickup then left out its "someone other than
# you may have written it" line. The script looks for the file it reads among the tracked ones,
# and behind a link it never answers "no": when it isn't there, "unknown" is all it can say.
p12_repo() { # <name> <folder that holds active.md> ; sets R12
  R12="$sandbox/$1"
  mkdir -p "$R12/$2"
  printf -- '---\nsaved-at: 2026-12-01T00:00:00Z\n---\nbody\n' > "$R12/$2/active.md"
  (cd "$R12" && git init -q && git commit -q --allow-empty -m init)
}
p12_tracked() { (cd "$R12" && bash "$SCRIPT" "$(pwd)" 2>/dev/null; cat .claude/handoff/progress.txt 2>/dev/null) | sed -n 's/^tracked_in_git=//p'; }

p12_repo p12a conf/handoff
ln -s conf "$R12/.claude"
(cd "$R12" && git add -f .claude conf && git commit -q -m handoff)
assert_eq "yes" "$(p12_tracked)" "P12: .claude links to a folder committed in the repo → yes"

p12_repo p12b conf
mkdir -p "$R12/.claude"
ln -s ../conf "$R12/.claude/handoff"
(cd "$R12" && git add -f .claude conf && git commit -q -m handoff)
assert_eq "yes" "$(p12_tracked)" "P12: .claude/handoff links to a folder committed in the repo → yes"

p12_repo p12c conf/handoff
ln -s conf "$R12/.claude"
assert_eq "unknown" "$(p12_tracked)" "P12: .claude links to an untracked folder in the repo → unknown"

p12_repo p12g conf
mkdir -p "$R12/.claude"
ln -s ../conf "$R12/.claude/handoff"
assert_eq "unknown" "$(p12_tracked)" "P12: .claude/handoff links to an untracked folder in the repo → unknown"

p12_repo p12d elsewhere
mkdir -p "$sandbox/outside-12/handoff"
mv "$R12/elsewhere/active.md" "$sandbox/outside-12/handoff/active.md"
ln -s "$sandbox/outside-12" "$R12/.claude"
assert_eq "unknown" "$(p12_tracked)" "P12: .claude links to a folder outside the repo → unknown"

p12_repo p12e .claude/handoff
assert_eq "no" "$(p12_tracked)" "P12: a normal uncommitted handoff → no"
(cd "$R12" && git add -f .claude/handoff/active.md && git commit -q -m handoff)
assert_eq "yes" "$(p12_tracked)" "P12: a normal committed handoff → yes"

R12="$sandbox/p12f"
mkdir -p "$R12/conf/handoff"
printf -- '---\nsaved-at: 2026-12-01T00:00:00Z\n---\nbody\n' > "$R12/conf/handoff/active.md"
ln -s conf "$R12/.claude"
assert_eq "no" "$(p12_tracked)" "P12: outside a git repository, where no git brought it → no"

# P13: git never runs from the state folder. A cloned project can plant a bare repository in
# `.claude/handoff` (HEAD, objects/, refs/, config). git started in there reads that config, and
# an index command then runs the program its core.fsmonitor names. Here that program only touches
# a marker file. First prove on a throwaway copy that the plant works with this git: without
# that, "no marker" would mean nothing.
p12_repo p13a .claude/handoff
marker="$sandbox/fsmonitor-ran"
printf '#!/bin/sh\ntouch "%s"\n' "$marker" > "$sandbox/fsmonitor.sh"
chmod +x "$sandbox/fsmonitor.sh"
mkdir -p "$R12/.claude/handoff/objects" "$R12/.claude/handoff/refs"
printf 'ref: refs/heads/main\n' > "$R12/.claude/handoff/HEAD"
printf '[core]\n\trepositoryformatversion = 0\n\tbare = false\n\tworktree = .\n\tfsmonitor = %s\n' "$sandbox/fsmonitor.sh" \
  > "$R12/.claude/handoff/config"
cp -R "$R12" "$sandbox/p13-live"
(cd "$sandbox/p13-live/.claude/handoff" && git ls-files >/dev/null 2>&1)
p13_live=""
if [[ -e "$marker" ]]; then
  p13_live=1; rm -f "$marker"
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P13: the planted repository is live: git run from inside the folder starts its program"
else
  echo "  skip: P13 marker checks (this git doesn't run a program from a bare repository planted in a folder)"
fi
assert_eq "no" "$(p12_tracked)" "P13: a planted bare repository, uncommitted handoff → no"
[[ -n "$p13_live" ]] && assert_file_absent "$marker"
(cd "$R12" && git add -f .claude && git commit -q -m plant)
assert_eq "yes" "$(p12_tracked)" "P13: a planted bare repository committed with its handoff → yes"
[[ -n "$p13_live" ]] && assert_file_absent "$marker"

# A disk that ignores letter case (macOS by default) opens `.claude/handoff/active.md` though the
# repository committed the file under another spelling, so that handoff came with the clone and
# must read "yes". The last name spells "ff" as one character, which such a disk also matches. On
# a case-sensitive disk (Linux CI) the script finds no handoff under these names, so there is
# nothing to check and each is skipped by name.
for spelling in .claude/handoff/Active.md .Claude/handoff/active.md $'.claude/hando\xef\xac\x80/active.md'; do
  R12="$(mktemp -d "$sandbox/p13b.XXXXXX")"
  mkdir -p "$R12/$(dirname "$spelling")"
  printf -- '---\nsaved-at: 2026-12-01T00:00:00Z\n---\nbody\n' > "$R12/$spelling"
  (cd "$R12" && git init -q && git add -f . && git commit -q -m handoff)
  if [[ -f "$R12/.claude/handoff/active.md" ]]; then
    assert_eq "yes" "$(p12_tracked)" "P13: a handoff committed as $spelling → yes"
  else
    echo "  skip: P13 $spelling (this disk doesn't open it as .claude/handoff/active.md)"
  fi
done

# The same disk lets a session start in a folder typed in another letter case, and the skills pass
# that spelling on.
p12_repo p13-Typed .claude/handoff
(cd "$R12" && git add -f .claude && git commit -q -m handoff)
R12="$sandbox/P13-tYPED"
if [[ -d "$R12" ]]; then
  assert_eq "yes" "$(p12_tracked)" "P13: a committed handoff, with the project folder typed in another letter case → yes"
else
  echo "  skip: P13 project folder in another letter case (this disk is case-sensitive)"
fi

# A project in a subfolder whose name holds characters git reads as a pattern. The sibling
# `a b (c)x`, which that name matches when read as one, has a committed handoff of its own, so
# an uncommitted one must still read "no".
p12_repo p13c 'a [b] (c)*/.claude/handoff'
mkdir -p "$R12/a b (c)x/.claude/handoff"
cp "$R12/a [b] (c)*/.claude/handoff/active.md" "$R12/a b (c)x/.claude/handoff/active.md"
(cd "$R12" && git add -f 'a b (c)x' && git commit -q -m sibling)
R12="$sandbox/p13c/a [b] (c)*"
assert_eq "no" "$(p12_tracked)" "P13: a subfolder project with pattern characters, uncommitted → no"
(cd "$R12" && git add -f .claude && git commit -q -m handoff)
assert_eq "yes" "$(p12_tracked)" "P13: a subfolder project with pattern characters, committed → yes"

# A link to a folder outside the repository: another repository's answer is not this one's.
p12_repo p13-other handoff
(cd "$R12" && git add -f handoff && git commit -q -m handoff)
p12_repo p13d elsewhere
ln -s "$sandbox/p13-other" "$R12/.claude"
assert_eq "unknown" "$(p12_tracked)" "P13: .claude links to a folder committed in another repository → unknown"

# P14: a project subfolder planted as a bare repository, in a real `git clone`. A session started in
# that subfolder must use the clone's own repository: its handoff came with the clone (yes), and
# nothing the planted folder names may start. Same skip as P13.
planted_src() { # <name> : a repository to clone, with a handoff and a bare repository's files in pkg/ ; sets PKG
  PKG="$sandbox/$1/src/pkg"
  mkdir -p "$PKG/.claude/handoff" "$PKG/objects" "$PKG/refs/heads"
  : > "$PKG/objects/.keep"; : > "$PKG/refs/heads/.keep"
  printf 'ref: refs/heads/main\n' > "$PKG/HEAD"
  printf -- '---\nsaved-at: 2026-12-01T00:00:00Z\n---\nbody\n' > "$PKG/.claude/handoff/active.md"
}
planted_clone() { # <name> : commit it and clone it twice ; sets R12 (pkg/ in the clone) and LIVE (a throwaway copy)
  (cd "$sandbox/$1/src" && git init -q && git add -f . && git commit -q -m planted)
  git clone -q "$sandbox/$1/src" "$sandbox/$1/clone" && git clone -q "$sandbox/$1/src" "$sandbox/$1/live"
  R12="$sandbox/$1/clone/pkg"; LIVE="$sandbox/$1/live/pkg"
}
planted_src p14
printf '[core]\n\trepositoryformatversion = 0\n\tbare = false\n\tworktree = .\n\tfsmonitor = %s\n' "$sandbox/fsmonitor.sh" > "$PKG/config"
planted_clone p14
assert_eq "yes" "$(p12_tracked)" "P14: a planted subfolder in a real clone → yes, the clone tracks its handoff"
if [[ -n "$p13_live" ]]; then
  assert_file_absent "$marker"
  rm -f "$marker"
  (cd "$LIVE" && git ls-files >/dev/null 2>&1)
  assert_file_exists "$marker"
  rm -f "$marker"
  # The project's own monitor program isn't needed to list files, so it isn't started either.
  p12_repo p14-own .claude/handoff
  (cd "$R12" && git add -f .claude && git commit -q -m handoff && git config core.fsmonitor "$sandbox/fsmonitor.sh")
  assert_eq "yes" "$(p12_tracked)" "P14: a project that sets its own monitor program, committed → yes"
  assert_file_absent "$marker"
else
  echo "  skip: P14 marker checks (this git doesn't run a program from a bare repository planted in a folder)"
fi

# P15: "no" is claimed only when this repository can say so. A state folder that is a submodule,
# or any repository of its own, may have come with the clone, and the project's git doesn't list
# its files; and a failed listing says nothing at all.
p12_repo p15-dot handoff
(cd "$R12" && git add -f handoff && git commit -q -m handoff)
R12="$sandbox/p15a"
mkdir -p "$R12"
(cd "$R12" && git init -q && git commit -q --allow-empty -m init \
  && git -c protocol.file.allow=always submodule --quiet add "$sandbox/p15-dot" .claude >/dev/null 2>&1 \
  && git commit -q -m submodule)
assert_file_exists "$R12/.claude/handoff/active.md"
assert_eq "unknown" "$(p12_tracked)" "P15: .claude is a submodule → unknown"
(cd "$R12" && git checkout -q --detach)
assert_eq "unknown" "$(p12_tracked)" "P15: .claude is a submodule, on a detached HEAD → unknown"
p12_repo p15b .claude/handoff
(cd "$R12/.claude/handoff" && git init -q)
assert_eq "unknown" "$(p12_tracked)" "P15: .claude/handoff is a repository of its own → unknown"
p12_repo p15c .claude/handoff
printf 'not an index' > "$R12/.git/index"
assert_eq "unknown" "$(p12_tracked)" "P15: git can't list the tracked files → unknown"

# P16: a partial clone fetches an object it doesn't have, by running the program its config names.
# The saved-at-sha comes from the handoff, so it can name a missing one. Planted in a subfolder,
# that program is someone else's; in the project's own repository, a check must still not fetch.
lazy_config() { # <config file> : mark it as a partial clone whose fetch touches the marker
  local key
  for key in "core.repositoryformatversion 1" "extensions.partialClone origin" "remote.origin.url $sandbox/nowhere.git" \
    "remote.origin.promisor true" "remote.origin.partialclonefilter blob:none"; do
    git config --file "$1" "${key%% *}" "${key#* }"
  done
  git config --file "$1" remote.origin.uploadpack "$sandbox/fsmonitor.sh;"
}
missing_sha=1234567890123456789012345678901234567890
planted_src p16
# HEAD has to name a real commit, or git stops before it looks for the other one.
p12_repo p16-seed .claude/handoff
rm -rf "$PKG/objects" "$PKG/refs"
cp -R "$R12/.git/HEAD" "$R12/.git/objects" "$R12/.git/refs" "$PKG/"
git config --file "$PKG/config" core.bare true
lazy_config "$PKG/config"
printf -- '---\nsaved-at: 2026-12-01T00:00:00Z\nsaved-at-sha: %s\n---\nbody\n' "$missing_sha" > "$PKG/.claude/handoff/active.md"
planted_clone p16
(cd "$LIVE" && git rev-list --count "$missing_sha..HEAD" >/dev/null 2>&1)
if [[ -e "$marker" ]]; then
  rm -f "$marker"
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P16: the planted partial clone is live: git rev-list in that folder starts its program"
  assert_eq "yes" "$(p12_tracked)" "P16: a planted partial clone in a real clone → yes"
  assert_file_absent "$marker"
  rm -f "$marker"
else
  echo "  skip: P16 planted partial clone (this git doesn't start its fetch program)"
fi
p12_repo p16-own .claude/handoff
printf -- '---\nsaved-at: 2026-12-01T00:00:00Z\nsaved-at-sha: %s\n---\nbody\n' "$missing_sha" > "$R12/.claude/handoff/active.md"
lazy_config "$R12/.git/config"
(cd "$R12" && GIT_NO_LAZY_FETCH=1 git rev-list --count "$missing_sha..HEAD" >/dev/null 2>&1)
p16_quiet=1; [[ -e "$marker" ]] && p16_quiet=""
(cd "$R12" && git rev-list --count "$missing_sha..HEAD" >/dev/null 2>&1)
if [[ -n "$p16_quiet" && -e "$marker" ]]; then
  rm -f "$marker"
  assert_eq "no" "$(p12_tracked)" "P16: the project is itself a partial clone, uncommitted handoff → no"
  assert_file_absent "$marker"
else
  rm -f "$marker"
  echo "  skip: P16 the project's own partial clone (this git can't be told not to fetch, or doesn't fetch)"
fi

# P17: the same fetch, reached by listing files. With a sparse index git stores a whole folder as one
# entry and has to open that folder's tree to list it; here the tree is missing from the plant. This
# handoff names no commit, so only the listing can start the program.
p17="$sandbox/p17-make"
mkdir -p "$p17/keep" "$p17/drop"
: > "$p17/keep/a"; : > "$p17/drop/b"
(cd "$p17" && git init -q && git add . && git commit -q -m x \
  && git sparse-checkout init --cone --sparse-index && git sparse-checkout set keep) >/dev/null 2>&1
p17_tree="$(cd "$p17" && git rev-parse HEAD:drop)"
planted_src p17
rm -rf "$PKG/objects" "$PKG/refs"
cp -R "$p17/.git/HEAD" "$p17/.git/objects" "$p17/.git/refs" "$p17/.git/index" "$PKG/"
: > "$PKG/refs/.keep"
rm -f "$PKG/objects/${p17_tree:0:2}/${p17_tree:2}"
git config --file "$PKG/config" core.bare false
git config --file "$PKG/config" core.worktree .
git config --file "$PKG/config" core.sparseCheckout true
git config --file "$PKG/config" core.sparseCheckoutCone true
git config --file "$PKG/config" index.sparse true
lazy_config "$PKG/config"
planted_clone p17
(cd "$LIVE" && git ls-files >/dev/null 2>&1)
if [[ -e "$marker" ]]; then
  rm -f "$marker"
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P17: the planted sparse index is live: git ls-files in that folder starts its program"
  assert_eq "yes" "$(p12_tracked)" "P17: a planted sparse index in a real clone → yes"
  assert_file_absent "$marker"
else
  echo "  skip: P17 (this git doesn't fetch for a planted sparse index)"
fi

# P18: planted refs can be links that never end, and git then reads them for ever. The link here
# goes to stdin, fed by a pipe nobody writes to, so a git that follows it just waits (a link to an
# endless device would eat memory instead). The time limit is plain bash, since not every machine
# has `timeout`; the job gets a process group of its own, so the git it started dies with it.
limited() { # <seconds> <command…> : 0 when the command ended by itself, 1 when it had to be killed
  local secs="$1" pid i
  shift
  set -m; "$@" & pid=$!; set +m
  for ((i = 0; i < secs * 10; i++)); do
    kill -0 "$pid" 2>/dev/null || { wait "$pid" 2>/dev/null; return 0; }
    sleep 0.1
  done
  kill -KILL -- "-$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 1
}
planted_src p18
git config --file "$PKG/config" core.bare false
git config --file "$PKG/config" core.worktree .
ln -s /dev/stdin "$PKG/refs/heads/main"
# With a saved-at-sha, git rev-list would wait on that ref too, wherever the fetch above is refused.
printf -- '---\nsaved-at: 2026-12-01T00:00:00Z\nsaved-at-sha: %s\n---\nbody\n' "$missing_sha" > "$PKG/.claude/handoff/active.md"
planted_clone p18
mkfifo "$sandbox/never"
exec 9<> "$sandbox/never"
if (cd "$LIVE" && limited 2 git branch --show-current) < "$sandbox/never" >/dev/null 2>&1; then
  echo "  skip: P18 (this git doesn't wait on a planted ref)"
else
  PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P18: the planted ref is live: git branch in that folder never ends"
  if (cd "$R12" && limited 20 bash "$SCRIPT" "$R12") < "$sandbox/never" >/dev/null 2>&1; then
    PASS_COUNT=$((PASS_COUNT + 1)); echo "  ok: P18: the script ends by itself in a clone with a planted endless ref"
  else
    FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: P18: the script was still waiting after 20 seconds in a clone with a planted endless ref"
  fi
  assert_eq "yes" "$(sed -n 's/^tracked_in_git=//p' "$R12/.claude/handoff/progress.txt" 2>/dev/null)" "P18: and it answers yes"
fi
exec 9>&-

echo
echo "Pass: $PASS_COUNT  Fail: $FAIL_COUNT"
[[ "$FAIL_COUNT" -eq 0 ]]
