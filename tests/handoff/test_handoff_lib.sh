#!/usr/bin/env bash
# Unit tests for handoff/scripts/handoff-lib.sh — the single source of truth for
# frontmatter reading, ISO parsing, retention normalization, and whole-number settings.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/../.." && pwd)"
# shellcheck disable=SC1091
. "$HERE/lib.sh"
# shellcheck source=/dev/null
. "$REPO_ROOT/handoff/scripts/handoff-lib.sh"

tmp="$(mktemp)"
# A frontmatter doc whose BODY contains a `---` horizontal rule and a `key:`-shaped line.
cat > "$tmp" <<'EOF'
---
saved-at: 2026-07-01T10:00:00Z
saved-at-sha: abc123
deferred-at: "2026-07-02T09:00:00Z"
---
Intro paragraph.

---

saved-at: NOT-A-REAL-KEY-IN-BODY
More body text.
EOF

# get_fm_value reads only real frontmatter, strips quotes, ignores body `key:` lines
assert_eq "2026-07-01T10:00:00Z" "$(hf_get_fm_value "$tmp" saved-at)"     "fm: saved-at"
assert_eq "abc123"               "$(hf_get_fm_value "$tmp" saved-at-sha)" "fm: saved-at-sha"
assert_eq "2026-07-02T09:00:00Z" "$(hf_get_fm_value "$tmp" deferred-at)"  "fm: deferred-at (quotes stripped)"
assert_eq ""                     "$(hf_get_fm_value "$tmp" missing-key)"  "fm: absent key → empty"
assert_eq ""                     "$(hf_get_fm_value /no/such/file key)"   "fm: missing file → empty"

# get_fm_value strips ONE matching pair of quotes and nothing else (ruling 14). The old
# reader dropped a leading and a trailing quote separately, so a branch saved as fix-"q"
# read back as fix-"q and looked changed.
qtmp="$(mktemp)"
cat > "$qtmp" <<'EOF'
---
dq: "quoted"
sq: 'single'
inner: fix-"q"
mismatched: "mismatched'
lone: "
edq: ""
esq: ''
---
EOF
assert_eq 'quoted'        "$(hf_get_fm_value "$qtmp" dq)"         "fm: \"quoted\" → quoted"
assert_eq 'single'        "$(hf_get_fm_value "$qtmp" sq)"         "fm: 'single' → single"
assert_eq 'fix-"q"'       "$(hf_get_fm_value "$qtmp" inner)"      "fm: fix-\"q\" keeps its quotes (not a quoted value)"
assert_eq "\"mismatched'" "$(hf_get_fm_value "$qtmp" mismatched)" "fm: \"mismatched' keeps both quotes (no matching pair)"
assert_eq '"'             "$(hf_get_fm_value "$qtmp" lone)"       "fm: a lone \" stays (too short to be a pair)"
# Two quotes alone are the shortest pair: they read as empty, so saved-at-branch: "" is no branch.
assert_eq ''              "$(hf_get_fm_value "$qtmp" edq)"        "fm: \"\" → empty (the shortest matching pair)"
assert_eq ''              "$(hf_get_fm_value "$qtmp" esq)"        "fm: '' → empty (the shortest matching pair)"
rm -f "$qtmp"

# hf_get_body was removed in 1.1.0 with the hook's directive injection; nothing
# extracts the body in shell any more (pickup reads the file with the Read tool).
assert_eq "" "$(type -t hf_get_body)" "lib: hf_get_body is gone (no shell body extraction)"

# iso_to_epoch: valid → >0; garbage/empty → 0
assert_eq "1"  "$([[ "$(hf_iso_to_epoch 2026-07-01T10:00:00Z)" -gt 0 ]] && echo 1 || echo 0)" "iso: valid → >0"
assert_eq "0"  "$(hf_iso_to_epoch not-a-date)" "iso: garbage → 0"
assert_eq "0"  "$(hf_iso_to_epoch "")"         "iso: empty → 0"

# normalize_retention: the H6 contract
assert_eq "unlimited" "$(hf_normalize_retention unlimited)" "ret: unlimited"
assert_eq "unlimited" "$(hf_normalize_retention -1)"        "ret: -1 → unlimited"
assert_eq "unlimited" "$(hf_normalize_retention null)"      "ret: null → unlimited (H6)"
assert_eq "0"         "$(hf_normalize_retention 0)"         "ret: 0 stays 0 (delete-all)"
assert_eq "5"         "$(hf_normalize_retention 5)"         "ret: positive int"
assert_eq "10"        "$(hf_normalize_retention '')"        "ret: empty → default 10"
assert_eq "10"        "$(hf_normalize_retention 'x;rm -rf')" "ret: hostile non-numeric → 10"

# int_setting: whole numbers read as decimal (never octal), capped at max; junk → default
assert_eq "0"    "$(hf_int_setting 000 24 8760)"                  "int: 000 → 0 (all zeros)"
assert_eq "8"    "$(hf_int_setting 08 24 8760)"                   "int: 08 → 8 (not an octal error)"
assert_eq "10"   "$(hf_int_setting 0010 24 8760)"                 "int: 0010 → 10 (not octal 8)"
assert_eq "8760" "$(hf_int_setting 8761 24 8760)"                 "int: over max → max"
# 2^64 + 1: bash arithmetic wraps it to 1, so only the length check keeps it from slipping past the cap.
assert_eq "8760" "$(hf_int_setting 18446744073709551617 24 8760)" "int: longer than max → max (no overflow)"
assert_eq "24"   "$(hf_int_setting abc 24 8760)"                  "int: non-digits → default"
assert_eq "24"   "$(hf_int_setting '' 24 8760)"                   "int: empty → default"

rm -f "$tmp"
summary
