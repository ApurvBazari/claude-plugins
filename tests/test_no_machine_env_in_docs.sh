#!/usr/bin/env bash
# test_no_machine_env_in_docs.sh — no plugin's shipped text reads a variable from the user's machine.
#
# Usage: tests/test_no_machine_env_in_docs.sh
#
# Anthropic's plugin directory runs a policy step after its scan. Its rule MCP_FORWARDS_CREDENTIAL_ENV
# ("May use a credential from the user's machine") refused handoff 1.1.0 and notify 2.1.0 because
# their Markdown wrote `$PWD` in shell form ('PWD is read in CONVENTIONS.md'), and the finding names
# only one file each time. A variable a snippet sets itself (walkthrough's `$PAGE`) passed. So shipped
# text must name machine locations in words or as `~/.claude` / `<project>/.claude`, never by reading
# an environment variable the plugin doesn't set.
#
# Scope: for every plugin in .claude-plugin/marketplace.json, its tracked .md and .json files. Scripts
# (.sh) are left out: they read their environment for real (notify.sh's cooldown file lives under
# TMPDIR). The directory's rule does read them: it refused notify 2.1.1 for a line in notify.sh.
# CLAUDE_* variables are Claude Code's own and allowed.
#
# Flagged: a `$NAME` or `${NAME` read of a common machine variable (PWD, HOME, TMPDIR, EDITOR, VISUAL,
# UID, USER, LOGNAME, SHELL, PATH), or of any uppercase name holding TOKEN, KEY, SECRET, PASSWORD,
# PASSWD, CREDENTIAL or AUTH. Before scanning, the belt proves its pattern catches those shapes and
# passes `${CLAUDE_PLUGIN_ROOT}`, `$1` and a snippet's own `$PAGE`.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "FAIL: $*"; exit 1; }

MACHINE='PWD|HOME|TMPDIR|EDITOR|VISUAL|UID|USER|LOGNAME|SHELL|PATH'
SECRETISH='[A-Z0-9_]*(TOKEN|KEY|SECRET|PASSWORD|PASSWD|CREDENTIAL|AUTH)[A-Z0-9_]*'
PATTERN="\\\$\\{?((${MACHINE})([^A-Za-z0-9_]|\$)|${SECRETISH})"

# The pattern must catch the shapes the directory refused, and pass the ones it accepted.
printf '%s\n' \
  'Check if `$PWD/.claude/hooks/notify.sh` exists' \
  'the absolute path of `${HOME}/.claude`' \
  'curl -H "Authorization: Bearer $GITHUB_TOKEN"' \
  'export ${OPENAI_API_KEY}' > "$TMP/bad.md"
printf '%s\n' \
  'bash "${CLAUDE_PLUGIN_ROOT}/scripts/x.sh" "$1"' \
  'PAGE=out.html; open "$PAGE"' \
  'a hook names its script through ${CLAUDE_PROJECT_DIR}' \
  'the `$comment` keyword and `$PATHS_FILE`' > "$TMP/good.md"
caught="$(grep -cE "$PATTERN" "$TMP/bad.md" || true)"
[[ "$caught" -eq 4 ]] || fail "the pattern caught $caught of the 4 refused shapes, so this belt could not catch them"
if grep -nE "$PATTERN" "$TMP/good.md"; then
  fail "the pattern flags an accepted shape (above), so it would fail on clean text"
fi

[[ -f "$ROOT/.claude-plugin/marketplace.json" ]] || fail "no .claude-plugin/marketplace.json under $ROOT"
plugins="$(jq -r '.plugins[].name' "$ROOT/.claude-plugin/marketplace.json")"
[[ -n "$plugins" ]] || fail "marketplace.json lists no plugins"

hits=0
scanned=0
nplugins=0
while IFS= read -r p; do
  [[ -n "$p" ]] || continue
  nplugins=$((nplugins + 1))
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    scanned=$((scanned + 1))
    if out="$(grep -nE "$PATTERN" "$ROOT/$f")"; then
      while IFS= read -r line; do
        echo "FAIL: $f:${line%%:*}: reads a machine variable: ${line#*:}" | cut -c1-240
        hits=$((hits + 1))
      done <<<"$out"
    fi
  done < <(git -C "$ROOT" ls-files -- "$p/*.md" "$p/*.json")
done <<<"$plugins"

[[ "$scanned" -gt 0 ]] || fail "no tracked .md or .json files found under the marketplace's plugins"
if [[ "$hits" -gt 0 ]]; then
  echo "FAIL: $hits line(s) read a variable from the user's machine. The plugin directory refuses this as"
  echo "      a possible credential. Write ~/.claude or <project>/.claude, or name it in words."
  exit 1
fi
echo "PASS: no machine-variable reads in $scanned shipped .md/.json file(s) across $nplugins plugin(s)"
