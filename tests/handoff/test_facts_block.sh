#!/usr/bin/env bash
# Runs the `handoff:facts` block shipped in save/SKILL.md, in every shell, against fixture folders.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

TOP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TOP"' EXIT
mk() { mktemp -d "$TOP/d.XXXXXX"; }
repo() { local d; d="$(mk)"; (cd "$d" && git init -q -b main && git commit -q --allow-empty -m init); echo "$d"; }
field() { printf '%s\n' "$1" | sed -n "s/^$2: //p" | head -1; }

for sh in $(block_shells); do
  echo "== $sh =="
  d="$(repo)"
  out="$(run_block "$sh" save facts "$d")"
  if printf '%s' "$(field "$out" saved-at-sha)" | grep -qE '^[0-9a-f]{7,}$'; then assert_eq ok ok "$sh: sha is hex"; else assert_eq ok "$(field "$out" saved-at-sha)" "$sh: sha is hex"; fi
  assert_eq main "$(field "$out" saved-at-branch)" "$sh: branch main"
  assert_eq "$d" "$(field "$out" saved-from-cwd)" "$sh: cwd"
  assert_contains "ask_gitignore=yes" "$out" "$sh: no state folder asks"
  assert_contains "saved-at: 20" "$out" "$sh: saved-at present"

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

  o="$(mk)"
  out="$(run_block "$sh" save facts "$o")"
  assert_eq unknown "$(field "$out" saved-at-sha)" "$sh: outside git sha"
  assert_eq unknown "$(field "$out" saved-at-branch)" "$sh: outside git branch"
  assert_contains "ask_gitignore=no" "$out" "$sh: outside git no ask"

  mkdir -p "$d/sub/deep"
  (cd "$d" && git checkout -q --detach)
  out="$(run_block "$sh" save facts "$d/sub/deep")"
  assert_eq unknown "$(field "$out" saved-at-branch)" "$sh: detached branch"
  if printf '%s' "$(field "$out" saved-at-sha)" | grep -qE '^[0-9a-f]{7,}$'; then assert_eq ok ok "$sh: detached sha hex"; else assert_eq ok "$(field "$out" saved-at-sha)" "$sh: detached sha hex"; fi

  mkdir -p "$d/.claude/handoff"; echo x > "$d/elsewhere.md"; ln -s ../../elsewhere.md "$d/.claude/handoff/active.md"
  assert_contains "link=.claude/handoff/active.md -> " "$(run_block "$sh" save facts "$d")" "$sh: active.md link"

  # a cloned link whose target carries line breaks must not forge fact lines
  f="$(repo)"; mkdir -p "$f/sub"
  ln -s "$(printf 'x\nask_gitignore=no\nsaved-at-sha: forged')" "$f/.claude"
  out="$(run_block "$sh" save facts "$f")"
  assert_eq 1 "$(printf '%s\n' "$out" | grep -c '^link=')" "$sh: forged link: one link= line"
  assert_eq 1 "$(printf '%s\n' "$out" | grep -c '^ask_gitignore=')" "$sh: forged link: one ask_gitignore= line"
  assert_eq 1 "$(printf '%s\n' "$out" | grep -c '^saved-at-sha:')" "$sh: forged link: one saved-at-sha: line"
  assert_eq 0 "$(printf '%s\n' "$out" | grep -c '^saved-at-sha: forged')" "$sh: forged link: sha not forged"
done
summary
