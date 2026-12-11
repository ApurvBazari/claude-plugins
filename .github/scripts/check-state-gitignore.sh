#!/usr/bin/env bash
# check-state-gitignore.sh — verify the root .gitignore ignores the local state
# the plugins in this repo write.
#
# Usage: check-state-gitignore.sh [root]     (root defaults to ".")
#
# Two privacy classes:
#   1. session-content dirs — walkthrough renders, handoff directives and lens
#      reviews can embed transcript/session content.
#   2. owner-local lists — the private-names list names projects that must
#      never reach the public repo.
# Keeping all of them gitignored is a simple, durable guard against an accidental
# `git add .` committing them.
#
# Required entries (each an exact line of <root>/.gitignore):
#   .claude/handoff/
#   .claude/walkthrough/
#   .claude/lens/
#   .claude/private-names.txt

set -euo pipefail

root="${1:-.}"
gitignore="$root/.gitignore"

if [[ ! -f "$gitignore" ]]; then
  echo "::error::$gitignore not found" >&2
  exit 1
fi

required=(
  ".claude/handoff/"
  ".claude/walkthrough/"
  ".claude/lens/"
  ".claude/private-names.txt"
)

missing=()
for entry in "${required[@]}"; do
  if ! grep -qxF "$entry" "$gitignore"; then
    missing+=("$entry")
  fi
done

if [[ "${#missing[@]}" -gt 0 ]]; then
  {
    echo "::error::.gitignore is missing required state-file / session-content entries:"
    printf '  %s\n' "${missing[@]}"
    echo ""
    echo "Add these lines to .gitignore — they hold session content or private names that must not be committed."
  } >&2
  exit 1
fi

echo "All required state-file / session-content entries are present in .gitignore"
