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

# One place guarantees an answer: whatever ends this script before it has answered, even a command that
# fails under set -e, the EXIT handler prints `true` and exits 0. A signal still ends it non-zero.
# The handler turns set -e off, so a failing rm or a closed stderr cannot cost the answer.
answered=0; out=""; reason="an unexpected failure"
# SC2329: nothing calls finish by name; the EXIT trap below does.
# shellcheck disable=SC2329
finish() {
  set +e
  if [ "$answered" -eq 0 ]; then echo true; echo "docs-tooling-changed: $reason; assuming the docs tooling changed" >&2; fi
  [ -z "$out" ] || rm -f "$out"
  exit 0
}
trap finish EXIT
answer() { answered=1; echo "$1"; exit 0; }

base="${1:-}"
reason="no base ref given"; [ -n "$base" ]
reason="cannot resolve $base"; git rev-parse --verify --quiet "${base}^{tree}" >/dev/null 2>&1
reason="cannot resolve HEAD"; git rev-parse --verify --quiet "HEAD^{tree}" >/dev/null 2>&1

reason="cannot make a temporary file"; out="$(mktemp)"
reason="git diff failed"
git diff --name-only --no-renames --no-relative -z "$base" HEAD -- >"$out" 2>/dev/null

reason="cannot read the diff"
while IFS= read -r -d '' path; do
  case "$path" in
    .claude/skills/release-docs/*|.claude/skills/doc-audit/*|tests/release-docs/*) answer true ;;
    tests/run-all.sh|site/og-card.html|site/og.png|.github/workflows/ci.yml) answer true ;;
  esac
done <"$out" || exit 1
answer false
