#!/usr/bin/env bash
# docs-tooling-changed.sh <base-ref> — print `true` when the change from <base-ref> to HEAD touches the
# docs tooling, `false` when it does not. It always exits 0 and prints `true` whenever it cannot tell:
# no argument, an unknown ref, a shallow clone without the base commit, or any git error. The reason
# goes to stderr; stdout holds only `true` or `false`.
#
# Docs tooling is: .claude/skills/release-docs/, .claude/skills/doc-audit/, tests/release-docs/ (by
# prefix), and tests/run-all.sh, site/og-card.html, site/og.png, .github/workflows/ci.yml (by full path).
# Renames are off, so a file moved out of a folder counts as a deletion there.
set -euo pipefail

unsure() { echo "docs-tooling-changed: $1; assuming the docs tooling changed" >&2; echo true; exit 0; }

base="${1:-}"
[ -n "$base" ] || unsure "no base ref given"

git rev-parse --verify --quiet "${base}^{tree}" >/dev/null 2>&1 || unsure "cannot resolve $base"
git rev-parse --verify --quiet "HEAD^{tree}" >/dev/null 2>&1 || unsure "cannot resolve HEAD"

out="$(mktemp)"
trap 'rm -f "$out"' EXIT
git diff --name-only --no-renames -z "$base" HEAD -- >"$out" 2>/dev/null || unsure "git diff failed"

while IFS= read -r -d '' path; do
  case "$path" in
    .claude/skills/release-docs/*|.claude/skills/doc-audit/*|tests/release-docs/*) echo true; exit 0 ;;
    tests/run-all.sh|site/og-card.html|site/og.png|.github/workflows/ci.yml) echo true; exit 0 ;;
  esac
done <"$out"
echo false
