#!/usr/bin/env bash
# Belt test for assert-versions.sh — runs it against every real plugin (all must be
# self-consistent right now) and against a synthetic mismatch (must fail).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HELPER="$ROOT/tests/lib/assert-versions.sh"
fail(){ echo "FAIL: $1"; exit 1; }
[ -x "$HELPER" ] || fail "assert-versions.sh missing or not executable"

# 1) Every shipped plugin is currently version-consistent.
for p in toolwright notify handoff walkthrough lens; do
  bash "$HELPER" "$p" >/dev/null || fail "expected $p to be version-consistent"
done

# 1b) onboard is gone from the marketplace, and `renames` removes it with a notice
# (null, not a move to toolwright: see the commit that replaced onboard).
MP="$ROOT/.claude-plugin/marketplace.json"
jq -e '[.plugins[].name] | index("onboard") | not' "$MP" >/dev/null \
  || fail "marketplace.json still lists a plugin named onboard"
jq -e '(.renames | has("onboard")) and .renames.onboard == null' "$MP" >/dev/null \
  || fail "marketplace.json renames must map onboard to null"

# 2) Synthetic mismatch: a temp plugin whose CHANGELOG heading disagrees with plugin.json must FAIL.
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/zzz/.claude-plugin" "$TMP/.claude-plugin"
printf '{"name":"zzz","version":"9.9.9"}\n' > "$TMP/zzz/.claude-plugin/plugin.json"
printf '{"plugins":[{"name":"zzz","version":"9.9.9"}]}\n' > "$TMP/.claude-plugin/marketplace.json"
printf '# Changelog\n\n## 1.0.0 — 2020-01-01\n' > "$TMP/zzz/CHANGELOG.md"
if ROOT_OVERRIDE="$TMP" bash "$HELPER" zzz >/dev/null 2>&1; then
  fail "expected version mismatch (9.9.9 plugin vs 1.0.0 changelog) to FAIL"
fi

# 3) A plugin with no marketplace entry must FAIL with the helper's own named line, not a
# Python StopIteration traceback.
TMP3="$(mktemp -d)"; trap 'rm -rf "$TMP" "$TMP3"' EXIT
mkdir -p "$TMP3/zzz/.claude-plugin" "$TMP3/.claude-plugin"
printf '{"name":"zzz","version":"1.0.0"}\n' > "$TMP3/zzz/.claude-plugin/plugin.json"
printf '{"plugins":[{"name":"other","version":"1.0.0"}]}\n' > "$TMP3/.claude-plugin/marketplace.json"
printf '# Changelog\n\n## 1.0.0 — 2020-01-01\n' > "$TMP3/zzz/CHANGELOG.md"
out3="$(ROOT_OVERRIDE="$TMP3" bash "$HELPER" zzz 2>&1)"; rc3=$?
[ "$rc3" -ne 0 ] || fail "expected a plugin with no marketplace entry to FAIL, got rc 0"
case "$out3" in
  *"FAIL: assert-versions[zzz]: no marketplace entry for zzz"*) ;;
  *) fail "a missing marketplace entry must be named; got: $out3" ;;
esac
case "$out3" in *Traceback*) fail "a missing marketplace entry printed a traceback: $out3" ;; esac

echo "PASS: assert-versions helper"
