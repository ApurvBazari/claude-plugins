#!/usr/bin/env bash
# Keeps the handoff plugin script-free: Anthropic's plugin directory refuses script files and hooks, so
# the plugin ships only Markdown, JSON, its icon (PNG and SVG) and LICENSE. check_tree prints one line per
# problem and returns 1 when there is any. It runs on the files git tracks under handoff/, which must be
# clean, and on copies with one refused thing added, which must each fail naming that thing.
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TOP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TOP"' EXIT

# Print one line per refused thing under <dir> (a copy of the plugin folder); return 1 if there is any.
# Refused: a file that is not .md, .json, .png, .svg or named LICENSE; a symbolic link (it can stand in
# for a script); a folder named hooks; a hooks key in .claude-plugin/plugin.json, or a manifest that
# can't be read as JSON.
check_tree() {
  local dir="$1" bad=0 path rel
  [[ -d "$dir" ]] || { echo "check_tree: no such folder: '$dir'"; return 1; }
  while IFS= read -r -d '' path; do
    rel="${path#"$dir"/}"
    if [[ -L "$path" ]]; then
      echo "symbolic link: $rel"; bad=1
    elif [[ -d "$path" ]]; then
      [[ "$(basename "$path")" == hooks ]] && { echo "hooks folder: $rel"; bad=1; }
    else
      case "$(basename "$path")" in
        LICENSE|*.md|*.json|*.png|*.svg) ;;
        *) echo "file the directory refuses: $rel"; bad=1 ;;
      esac
    fi
  done < <(find "$dir" -mindepth 1 -print0)
  local manifest="$dir/.claude-plugin/plugin.json"
  if [[ ! -f "$manifest" ]]; then
    echo "no manifest: .claude-plugin/plugin.json"; bad=1
  elif ! jq empty "$manifest" >/dev/null 2>&1; then
    echo "manifest is not valid JSON: .claude-plugin/plugin.json"; bad=1
  elif [[ "$(jq 'has("hooks")' "$manifest")" == true ]]; then
    echo "hooks key in .claude-plugin/plugin.json"; bad=1
  fi
  return "$bad"
}

# Copy the files git tracks under handoff/ (with the working tree's content) into <dest>, the way they
# would ship. Returns 1 when it can't.
copy_shipped() {
  local dest="$1" f
  mkdir -p "$dest" || return 1
  while IFS= read -r -d '' f; do
    mkdir -p "$dest/$(dirname "${f#handoff/}")" && cp -P "$ROOT/$f" "$dest/${f#handoff/}" || return 1
  done < <(git -C "$ROOT" ls-files -z handoff)
  [[ -f "$dest/.claude-plugin/plugin.json" ]] || { echo "copy_shipped: no manifest in the copy" >&2; return 1; }
}

# Make a fresh copy and print its path. Usage: fresh <name>
fresh() {
  local d="$TOP/$1"
  copy_shipped "$d" || return 1
  echo "$d"
}

echo "Tracked files under handoff/"
d="$(fresh clean)" || exit 1
out="$(check_tree "$d")"; rc=$?
assert_eq "0" "$rc" "the tracked files pass"
assert_eq "" "$out" "the tracked files raise no problem"

# Each case adds one refused thing to a fresh copy and expects a failure that names it.
expect_fail() {
  # Usage: expect_fail <label> <name the output must carry> <command that adds the thing in $d>
  local label="$1" needle="$2" setup="$3" out rc
  d="$(fresh "$label")" || { FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: $label: no copy"; return; }
  (cd "$d" && eval "$setup") || { FAIL_COUNT=$((FAIL_COUNT + 1)); echo "  FAIL: $label: could not plant it"; return; }
  out="$(check_tree "$d")"; rc=$?
  assert_eq "1" "$rc" "$label: fails"
  assert_contains "$needle" "$out" "$label: names it"
}

echo "A copy with one refused thing added"
expect_fail "scripts/x.sh" "scripts/x.sh" 'mkdir scripts && : > scripts/x.sh'
expect_fail "x.js" "x.js" ': > x.js'
expect_fail "x.mjs" "x.mjs" ': > x.mjs'
expect_fail "x.html" "x.html" ': > x.html'
expect_fail "hooks/hooks.json" "hooks folder: hooks" 'mkdir hooks && echo "{}" > hooks/hooks.json'
expect_fail "empty hooks folder" "hooks folder: hooks" 'mkdir hooks'
expect_fail "hooks key in the manifest" "hooks key" 'jq ". + {hooks: {}}" .claude-plugin/plugin.json > m && mv m .claude-plugin/plugin.json'
expect_fail "symbolic link" "symbolic link: link.md" 'ln -s README.md link.md'
expect_fail "file name with spaces" "my script.sh" ': > "my script.sh"'
expect_fail "unreadable manifest" "not valid JSON" 'echo "{" > .claude-plugin/plugin.json'
expect_fail "missing manifest" "no manifest" 'rm .claude-plugin/plugin.json'

summary
