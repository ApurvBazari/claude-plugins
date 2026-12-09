#!/usr/bin/env bash
# shellcheck disable=SC2016 # the single-quoted strings are Markdown text this belt looks for, never shell to expand
# test_toolwright_text.sh — the text checks for the toolwright plugin.
#
# Usage: bash tests/toolwright/test_toolwright_text.sh   (from any folder)
#
# toolwright ships only Markdown skills, agents and references, so its behaviour lives in text. This belt pins the
# text its callers rely on: the folder's shape, the manifest, every frontmatter block, the references between files,
# and the exact strings the orchestrator reads. It runs text checks only: it never starts `claude`, a model, or
# anything that uses the network.
#
# It reports every failure it finds, then exits 1. Each task appends its own section (`# --- Task N ---`) and uses
# the helpers below; paths are relative to the repo root.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
TW="toolwright"
FAILS=0
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# fail MESSAGE — record one failure and keep going.
fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }

# has FILE TEXT — FILE holds TEXT on one line, as a fixed string.
has() {
  if [[ ! -f "$1" ]]; then
    fail "$1: file is missing (it should hold: $2)"
  elif ! grep -qF -- "$2" "$1"; then
    fail "$1: missing text: $2"
  fi
}

# lacks FILE TEXT — FILE exists and holds TEXT nowhere.
lacks() {
  if [[ ! -f "$1" ]]; then
    fail "$1: file is missing (it should exist and not hold: $2)"
  elif grep -qF -- "$2" "$1"; then
    fail "$1: forbidden text: $2"
  fi
}

finish() {
  if [[ "$FAILS" -gt 0 ]]; then
    echo "test_toolwright_text: $FAILS failure(s)"
    exit 1
  fi
  echo "PASS: test_toolwright_text"
  exit 0
}

# The frontmatter checker: python3 with PyYAML, as tests/test_frontmatter_yaml.sh uses. No parser is a failure,
# never a skip.
if ! python3 -c 'import yaml' 2>/dev/null; then
  fail "python3 can't import yaml, so frontmatter can't be checked (pip install pyyaml)"
  finish
fi

cat > "$TMP/frontmatter.py" <<'PY'
import sys
import yaml

bad = 0


def problem(path, text):
    global bad
    print(f"{path}: {text}")
    bad += 1


for path in sys.argv[1:]:
    with open(path, "rb") as f:
        raw = f.read()
    if not raw.startswith(b"---\n"):
        problem(path, "frontmatter must open with '---' at byte 0 (no BOM, blank line or CR before it)")
        continue
    lines = raw.decode("utf-8").split("\n")
    close = next((i for i in range(1, len(lines)) if lines[i] == "---"), None)
    if close is None:
        problem(path, "frontmatter opens with '---' but never closes")
        continue
    try:
        data = yaml.safe_load("\n".join(lines[1:close]))
    except yaml.YAMLError as e:
        mark = getattr(e, "problem_mark", None)
        where = f" (line {mark.line + 2})" if mark else ""
        why = getattr(e, "problem", None) or str(e).splitlines()[0]
        problem(path, f"frontmatter doesn't parse as YAML{where}: {why}; wrap a value holding ': ' in double quotes")
        continue
    if not isinstance(data, dict):
        problem(path, f"frontmatter is a {type(data).__name__}, not a mapping of keys")
        continue
    for key in ("name", "description"):
        value = data.get(key)
        if not isinstance(value, str) or not value.strip():
            problem(path, f"frontmatter has no '{key}'")
    for key in data:
        if "_" in str(key):
            problem(path, f"frontmatter key '{key}' uses an underscore; Claude Code reads hyphenated keys only")
sys.exit(1 if bad else 0)
PY

# check_frontmatter FILE... — run the checker; each problem it prints becomes one failure.
check_frontmatter() {
  local out line
  if ! out="$(python3 "$TMP/frontmatter.py" "$@" 2>&1)"; then
    while IFS= read -r line; do
      if [[ -n "$line" ]]; then fail "$line"; fi
    done <<<"$out"
  fi
}

# --- Task 1: the folder, the manifest, frontmatter, references and the ownership rules ---

if [[ ! -d "$TW" ]]; then
  fail "$TW/ is missing, so nothing else can be checked"
  finish
fi

PJ="$TW/.claude-plugin/plugin.json"
OWN="$TW/references/ownership.md"
CONV="$TW/CONVENTIONS.md"

for f in "$PJ" "$TW/README.md" "$TW/LICENSE" "$CONV" "$OWN"; do
  [[ -f "$f" ]] || fail "$f: file is missing"
done
if [[ -f "$TW/LICENSE" ]] && ! cmp -s LICENSE "$TW/LICENSE"; then
  fail "$TW/LICENSE: must be a byte copy of the repo's LICENSE"
fi

# Only the manifest, LICENSE and Markdown: no script, schema, JSON knowledge file or hooks.json (spec §3).
while IFS= read -r f; do
  case "${f#"$TW"/}" in
    .claude-plugin/plugin.json | LICENSE) ;;
    .claude-plugin/*) fail "$f: only plugin.json belongs in .claude-plugin/" ;;
    .DS_Store | */.DS_Store) ;;
    *.md) ;;
    *) fail "$f: $TW/ holds only .claude-plugin/plugin.json, LICENSE and .md files" ;;
  esac
done < <(find "$TW" ! -type d)

while IFS= read -r d; do
  fail "$d: $TW/ has no hooks/, scripts/, schemas/ or knowledge/ folder"
done < <(find "$TW" -type d \( -name hooks -o -name scripts -o -name schemas -o -name knowledge \))

# Claude Code registers every .md under agents/ as an agent, so agents/ holds agent files and no folder.
if [[ -d "$TW/agents" ]]; then
  while IFS= read -r d; do
    fail "$d: agents/ holds no folders (a reference there would load as an agent; use $TW/references/)"
  done < <(find "$TW/agents" -mindepth 1 -type d)
fi

# The manifest.
if [[ -f "$PJ" ]]; then
  if ! python3 -m json.tool "$PJ" >/dev/null 2>&1; then
    fail "$PJ: doesn't parse as JSON"
  else
    json_get() {
      python3 -c 'import json, sys
d = json.load(open(sys.argv[1]))
v = d.get(sys.argv[2]) if isinstance(d, dict) else None
print("" if v is None else v)' "$PJ" "$1"
    }
    [[ "$(json_get name)" == "toolwright" ]] || fail "$PJ: name must be toolwright"
    [[ "$(json_get displayName)" == "Toolwright" ]] || fail "$PJ: displayName must be Toolwright"
    [[ "$(json_get license)" == "MIT" ]] || fail "$PJ: license must be MIT"
    version="$(json_get version)"
    version_re='^0\.[0-9]+\.[0-9]+$'
    [[ "$version" =~ $version_re ]] || fail "$PJ: version '$version' must stay below 1.0.0 (0.x.y) until the release"
    for key in description author homepage documentationUrl supportUrl privacyPolicyUrl repository keywords; do
      [[ -n "$(json_get "$key")" ]] || fail "$PJ: missing $key"
    done
  fi
  # No hook or server ships inside the manifest either: that would be code by another door.
  lacks "$PJ" '"hooks":'
  lacks "$PJ" '"mcpServers":'
fi

# Every skill and agent frontmatter: at byte 0, parses as YAML, has name and description, hyphenated keys.
# First prove the checker rejects each of those faults and accepts a good block, so an empty or broken checker
# can't pass the files below.
printf -- '---\nname: probe\ndescription: "Checks the plan: each step."\nuser-invocable: false\n---\n# Probe\n' > "$TMP/good.md"
printf -- '---\nname: probe\ndescription: Checks the plan: each step.\n---\n' > "$TMP/bare-colon.md"
printf -- '\n---\nname: probe\ndescription: Checks each step.\n---\n' > "$TMP/not-at-byte-0.md"
printf -- '---\ndescription: Checks each step.\n---\n' > "$TMP/no-name.md"
printf -- '---\nname: probe\n---\n' > "$TMP/no-description.md"
printf -- '---\nname: probe\ndescription: Checks each step.\nuser_invocable: false\n---\n' > "$TMP/underscore-key.md"
printf -- '---\nname: probe\ndescription: Checks each step.\n' > "$TMP/never-closes.md"
python3 "$TMP/frontmatter.py" "$TMP/good.md" >/dev/null 2>&1 \
  || fail "the frontmatter checker rejected a good block, so its verdicts can't be trusted"
for c in bare-colon not-at-byte-0 no-name no-description underscore-key never-closes; do
  if python3 "$TMP/frontmatter.py" "$TMP/$c.md" >/dev/null 2>&1; then
    fail "the frontmatter checker accepted a $c block, so this belt couldn't catch one"
  fi
done

shopt -s nullglob
fm_files=("$TW"/skills/*/SKILL.md "$TW"/agents/*.md)
shopt -u nullglob
if [[ "${#fm_files[@]}" -gt 0 ]]; then
  check_frontmatter "${fm_files[@]}"
fi

# References between files resolve (the repo's own guards, pointed at this folder).
for chk in check-skill-refs.sh check-ref-paths.sh; do
  if ! out="$(bash ".github/scripts/$chk" "$TW" 2>&1)"; then
    fail ".github/scripts/$chk $TW failed:"
    printf '%s\n' "$out" | sed 's/^/    /'
  fi
done

# references/ownership.md: the one home of spec §6.3, §6.3a, §6.4 and the path rule.
# The write set, word for word (Global Constraints).
has "$OWN" '- root `CLAUDE.md` / `AGENTS.md`: its own marked block;'
has "$OWN" '- root `.gitignore`: its own block;'
has "$OWN" '- root `.mcp.json`: the entries it added;'
has "$OWN" '- `.claude/settings.json`: the entries it added;'
has "$OWN" '- `.claude/rules/**`, `.claude/skills/**`, `.claude/agents/**`, `.claude/hooks/**`: files it created;'
has "$OWN" '- `.claude/toolwright.md`.'
has "$OWN" 'Never written: `CLAUDE.local.md`, `.claude/settings.local.json`, nested `CLAUDE.md`/`AGENTS.md`, `.github/**`, `docs/**`, any other path.'
has "$OWN" 'Other paths under `.claude/` are neither read nor written.'
# Both marker pairs, the block's first line and the created-file header lines (used by Tasks 4 to 7).
has "$OWN" '<!-- toolwright:start -->'
has "$OWN" '<!-- toolwright:end -->'
has "$OWN" '# toolwright:start'
has "$OWN" '# toolwright:end'
has "$OWN" '<!-- Kept by toolwright: edits between these markers are replaced on the next update. Put your own text outside them. -->'
has "$OWN" '# Kept by toolwright: edits between these markers are replaced on the next update. Put your own text outside them.'
has "$OWN" '<!-- toolwright: kept by toolwright. Remove this line to keep your edits; toolwright then leaves this file to you. -->'
has "$OWN" '# toolwright: kept by toolwright. Remove this line to keep your edits; toolwright then leaves this file to you.'
# The path rule: the root comes from git in the current folder, never from CLAUDE_PROJECT_DIR.
has "$OWN" 'git rev-parse --show-toplevel'
has "$OWN" 'CLAUDE_PROJECT_DIR'
has "$OWN" 'toolwright: stopped (not a git repository)'
# The notes file and its layout.
has "$OWN" '.claude/toolwright.md'
has "$OWN" 'git log -1 --format=%H -- .claude/toolwright.md'
has "$OWN" 'claude --version'
has "$OWN" '## Claude Code version'
has "$OWN" '## Owns'
has "$OWN" '## Declined'
for kind in block file entry gitignore-block declined-offer declined-change; do
  has "$OWN" "- $kind: "
done
# onboard's text stays the owner's.
has "$OWN" 'onboard:'
has "$OWN" 'toolwright: not set up'
# A half-broken block, and an owned item the owner changed or removed: never guessed at, reported under Skipped:.
has "$OWN" 'half-broken'
has "$OWN" 'Skipped:'
has "$OWN" 'unparseable'

# CONVENTIONS.md lists the exact strings as an interface.
for s in \
  '<!-- toolwright:start -->' '<!-- toolwright:end -->' '# toolwright:start' '# toolwright:end' \
  '.claude/toolwright.md' \
  'toolwright: nothing to update' 'toolwright: not set up' 'toolwright: updated' 'toolwright: stopped (<reason>)' \
  'Skipped:' 'Offers:' 'headless' 'notes=<path>' 'pages=<folder>' \
  'git rev-parse --show-toplevel' 'CLAUDE_PROJECT_DIR' 'git log -1 --format=%H -- .claude/toolwright.md' \
  'claude --version'; do
  has "$CONV" "$s"
done

finish
