#!/usr/bin/env bash
# Keeps the handoff plugin script-free: Anthropic's plugin directory takes script files and hooks only from
# organizations with Verified status, which this one doesn't have, so the plugin ships only Markdown, JSON, its
# icon (PNG and SVG) and LICENSE. check_tree prints one line per
# problem and returns 1 when there is any. It runs on the files git tracks under handoff/, which must be
# clean, and on copies with one refused thing added, which must each fail naming that thing.
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib.sh"

# Without jq the manifest can't be read, and every manifest would look broken: the rows that expect a failure
# would then pass without testing anything.
command -v jq >/dev/null 2>&1 || { echo "  FAIL: jq is not installed, and this belt needs it to read the manifest"; exit 1; }
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TOP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TOP"' EXIT

# Print one line per refused thing under <dir> (a copy of the plugin folder); return 1 if there is any.
# Refused: a file that is not .md, .json, .png, .svg or named LICENSE; a symbolic link (it can stand in
# for a script); a folder named hooks or scripts, in any letter case (one disk folds case, another not);
# a top-level hooks: key in the frontmatter of a .md file (Claude Code reads it there); a manifest that
# is not exactly one JSON object, and a hooks key in it.
check_tree() {
  local dir="$1" bad=0 path rel name lower
  [[ -d "$dir" ]] || { echo "check_tree: no such folder: '$dir'"; return 1; }
  while IFS= read -r -d '' path; do
    rel="${path#"$dir"/}"
    name="$(basename "$path")"
    lower="$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')"
    if [[ -L "$path" ]]; then
      echo "symbolic link: $rel"; bad=1
    elif [[ -d "$path" ]]; then
      case "$lower" in
        hooks|scripts) echo "$lower folder: $rel"; bad=1 ;;
      esac
    else
      case "$name" in
        LICENSE|*.json|*.png|*.svg) ;;
        *.md)
          # Frontmatter: from a first line of --- to the next --- line. No pipe: a reader that stops at the
          # first match would kill its writer, and pipefail would then hide the match. C locale: any byte is text.
          if LC_ALL=C awk '
            { sub(/[ \t\r]+$/, "") }
            NR == 1 { if ($0 != "---") exit 1; next }
            $0 == "---" { exit 1 }
            /^["\047]?hooks["\047]?[ \t]*:/ { found = 1; exit 0 }
            END { exit found ? 0 : 1 }
          ' < "$path"; then echo "hooks: in the frontmatter of $rel"; bad=1; fi ;;
        *) echo "file the directory refuses: $rel"; bad=1 ;;
      esac
    fi
  done < <(find "$dir" -mindepth 1 -print0)
  local manifest="$dir/.claude-plugin/plugin.json"
  if [[ ! -f "$manifest" ]]; then
    echo "no manifest: .claude-plugin/plugin.json"; bad=1
  else
    case "$(jq -s 'if length == 1 and (.[0]|type) == "object" then .[0]|has("hooks") else "bad" end' "$manifest" 2>/dev/null)" in
      false) ;;
      true) echo "hooks key in .claude-plugin/plugin.json"; bad=1 ;;
      *) echo "manifest is not one valid JSON object: .claude-plugin/plugin.json"; bad=1 ;;
    esac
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
  out="$(check_tree "$d" 2>&1)"; rc=$?
  assert_eq "1" "$rc" "$label: fails"
  assert_contains "$needle" "$out" "$label: names it"
  assert_not_contains "Illegal byte" "$out" "$label: prints no raw tool error"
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
expect_fail "unreadable manifest" "not one valid JSON object" 'echo "{" > .claude-plugin/plugin.json'
expect_fail "empty manifest" "not one valid JSON object" ': > .claude-plugin/plugin.json'
expect_fail "manifest that is an array" "not one valid JSON object" 'echo "[]" > .claude-plugin/plugin.json'
expect_fail "manifest with two documents" "not one valid JSON object" 'echo "{\"hooks\":{}} {\"name\":\"a\"}" > .claude-plugin/plugin.json'
expect_fail "hooks in frontmatter" "fm.md" 'printf -- "---\nname: a\nhooks:\n  x: 1\n---\nbody\n" > fm.md'
expect_fail "quoted hooks in frontmatter, CRLF" "fm.md" 'printf -- "---\r\nname: a\r\n\"hooks\": {}\r\n---\r\n" > fm.md'
expect_fail "scripts folder with only Markdown" "scripts folder: scripts" 'mkdir scripts && : > scripts/a.md'
expect_fail "Hooks folder, other case" "hooks folder: Hooks" 'mkdir Hooks && echo "{}" > Hooks/hooks.json'
expect_fail "SCRIPTS folder, other case" "scripts folder: SCRIPTS" 'mkdir SCRIPTS'
expect_fail "missing manifest" "no manifest" 'rm .claude-plugin/plugin.json'
# hooks: found early must still be seen when a long or non-UTF-8 body follows (the reader may stop early).
expect_fail "hooks in frontmatter above a 200 KB body" "big.md" 'printf -- "---\nhooks:\n---\n" > big.md && head -c 200000 /dev/zero | tr "\0" "x" >> big.md'
expect_fail "hooks in frontmatter above an invalid byte" "bad.md" 'printf -- "---\nhooks:\n---\ncaf\351\n" > bad.md'

echo "A copy with hooks: only in a Markdown body"
d="$(fresh body)" || exit 1
printf -- '---\nname: a\n---\nhooks:\n  x: 1\n' > "$d/body.md"
out="$(check_tree "$d")"; rc=$?
assert_eq "0" "$rc" "hooks: in the body passes"
assert_eq "" "$out" "hooks: in the body raises no problem"

summary
