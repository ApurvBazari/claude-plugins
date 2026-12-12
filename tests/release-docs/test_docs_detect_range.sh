#!/usr/bin/env bash
# test_docs_detect_range.sh — prerequisite-new, stale-mention and --candidates (release-docs spec § 5).
# shellcheck disable=SC2016
# SC2015: each `check && echo ok || fail` reporter is intended — echo cannot fail, so fail runs
# exactly when the check does.
# shellcheck disable=SC2015
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
failures=0
fail() { echo "FAIL: $*"; failures=$((failures + 1)); }
# shellcheck source=tests/release-docs/helpers.sh
. "$ROOT/tests/release-docs/helpers.sh"

# T4-PREREQ: a script changed in range adds hard deps (a for-loop form); git is listed, python3 is
# only a mention inside the jq bullet, so it still counts as missing. An `if command -v` is optional.
fx_repo prereq
put alpha/scripts/new.sh '#!/usr/bin/env bash' 'set -euo pipefail' \
  'for cmd in git python3; do' \
  '  command -v "$cmd" >/dev/null 2>&1 || { echo "need $cmd" >&2; exit 2; }' 'done' \
  'if command -v jq >/dev/null 2>&1; then jq . x; fi'
git add -A && git commit -qm script
detect
expect "T4-PREREQ README + page" 2 "$(count prerequisite-new)"
expect "T4-PREREQ names python3" "python3" "$(field prerequisite-new item)"

# T4-MISSINGVAR: the `missing=` accumulator form counts as hard.
fx_repo missingvar
put alpha/scripts/acc.sh '#!/usr/bin/env bash' 'missing=""' \
  'command -v node >/dev/null 2>&1 || missing="node"' '[ -z "$missing" ] || exit 2'
git add -A && git commit -qm acc
detect
expect "T4-MISSINGVAR node flagged (README + page)" 2 "$(count prerequisite-new)"

# T4-IFNOT: `if ! command -v X; then … exit 1; fi` is hard, however far down the block its exit is
# (notify/scripts/install-notifier.sh's idiom); an `if !` block with no exit is still optional.
fx_repo ifnot
put alpha/scripts/neg.sh '#!/usr/bin/env bash' \
  'if ! command -v node >/dev/null 2>&1; then' '  echo "node is required" >&2' \
  '  echo "install it first" >&2' '  echo "then re-run" >&2' '  exit 1' 'fi' \
  'if ! command -v jq >/dev/null 2>&1; then echo "no jq; falling back"; fi'
git add -A && git commit -qm neg
detect
expect "T4-IFNOT node flagged (README + page)" 2 "$(count prerequisite-new)"
expect "T4-IFNOT names node, never the exit-less jq" "node node" \
  "$(field prerequisite-new item 0) $(field prerequisite-new item 1)"

# T4-NOSECTION: a README with no Prerequisites section and a page with no prerequisites grid still
# owe the hard dep — each obligation says to add the missing list.
fx_repo nosection
put alpha/README.md '# alpha' '' '## Skills' '' '### `/alpha:run`' '' 'Runs.'
sed -i.bak -e '/sec-label">prerequisites/d' \
  -e 's#<div class="edge"><div class="n">git</div><div class="t">Required</div></div></section>#</section>#' \
  site/alpha/index.html
rm -f site/alpha/index.html.bak
git add -A && git commit -qm "no prerequisites" && git branch -f main HEAD
put alpha/scripts/py.sh '#!/usr/bin/env bash' 'command -v python3 >/dev/null 2>&1 || exit 2'
git add -A && git commit -qm py
detect
expect "T4-NOSECTION README obligation" 1 "$(count prerequisite-new alpha/README.md)"
expect "T4-NOSECTION page obligation" 1 "$(count prerequisite-new site/alpha/index.html)"
case "$(field prerequisite-new detail 0)" in
  *"add a Prerequisites section"*) echo "ok: T4-NOSECTION README detail says to add the section" ;;
  *) fail "T4-NOSECTION README detail: $(field prerequisite-new detail 0)" ;;
esac
case "$(field prerequisite-new detail 1)" in
  *"add a prerequisites grid"*) echo "ok: T4-NOSECTION page detail says to add the grid" ;;
  *) fail "T4-NOSECTION page detail: $(field prerequisite-new detail 1)" ;;
esac

# T4-STALE: a CHANGELOG rename makes the old name a candidate; README still names it.
fx_repo stale
put alpha/README.md '# alpha' '' '## Skills' '' '### `/alpha:run`' '' 'Writes `.claude/old-log.json`.' '' \
  '## Prerequisites' '' '- **git** — history'
git add -A && git commit -qm readme
git branch -f main HEAD
bump 1.1.0 '- The log `.claude/old-log.json` is renamed to `.claude/new-log.json`.'
detect
expect "T4-STALE one stale-mention (path and basename on one line collapse)" 1 "$(count stale-mention alpha/README.md)"
expect "T4-STALE token is the longest match" ".claude/old-log.json" "$(field stale-mention token)"
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=json.load(open('$SCRATCH/c.json')); sys.exit(0 if '.claude/old-log.json' in c and 'old-log.json' in c and '.claude/new-log.json' not in c else 1)" \
  && echo "ok: T4-CANDIDATES old in, new out" || fail "T4-CANDIDATES $(cat "$SCRATCH/c.json")"

# T4-INTENTIONAL: context on the line resolves; a different line is still open.
python3 - <<'PY'
import json
json.dump({"schemaVersion": 1, "entries": {}, "intentional": [
    {"file": "alpha/README.md", "token": ".claude/old-log.json", "context": "legacy",
     "reason": "legacy name is still read"}]}, open(".github/docs-ledger.json", "w"))
PY
detect
expect "T4-INTENTIONAL context absent from the line -> still open" 1 "$(count stale-mention)"
sed -i.bak 's/Writes `.claude\/old-log.json`./Reads the legacy `.claude\/old-log.json` too./' alpha/README.md
detect
expect "T4-INTENTIONAL context on the line -> resolved" 0 "$(count stale-mention)"

# T4-INTENTIONAL-CONTEXT (final review I3): a context that is the token (give or take punctuation)
# is on every line naming it, so one entry would silence the whole file, today's lines and future
# ones. The context needs 6+ non-space characters besides the token: bad input, exit 2, named.
for ctx in '.claude/old-log.json' '`.claude/old-log.json` t' 'the `.claude/old-log.json`'; do
  python3 - "$ctx" <<'PY'
import json, sys
json.dump({"schemaVersion": 1, "entries": {}, "intentional": [
    {"file": "alpha/README.md", "token": ".claude/old-log.json", "context": sys.argv[1],
     "reason": "legacy name is still read"}]}, open(".github/docs-ledger.json", "w"))
PY
  detect
  expect "T4-INTENTIONAL-CONTEXT [$ctx] exits 2" 2 "$RC"
  expect "T4-INTENTIONAL-CONTEXT [$ctx] no traceback" 0 "$(grep -c Traceback "$SCRATCH/stderr")"
  grep -qF "6 non-space characters" "$SCRATCH/stderr" \
    && echo "ok: T4-INTENTIONAL-CONTEXT [$ctx] says why" || fail "T4-INTENTIONAL-CONTEXT [$ctx] stderr: $(cat "$SCRATCH/stderr")"
done
python3 - <<'PY'
import json
json.dump({"schemaVersion": 1, "entries": {}, "intentional": [
    {"file": "alpha/README.md", "token": ".claude/old-log.json", "context": "Reads the legacy",
     "reason": "legacy name is still read"}]}, open(".github/docs-ledger.json", "w"))
PY
detect
expect "T4-INTENTIONAL-CONTEXT non-vacuous: a real phrase still resolves" "0 0" "$RC $(count stale-mention)"
python3 - "$ROOT/.github/docs-ledger.json" <<'PY' && echo "ok: T4-INTENTIONAL-CONTEXT the seeded ledger passes" || fail "T4-INTENTIONAL-CONTEXT the seeded ledger fails"
import json, sys
bad = [i for i in json.load(open(sys.argv[1]))["intentional"]
       if len("".join(i["context"].replace(i["token"], "").split())) < 6]
print(bad or "")
sys.exit(1 if bad else 0)
PY

# T4-RETIRED + T4-BOUNDARY: a retired token is flagged on a page; /alpha:ru does not match /alpha:run.
fx_repo retired
python3 -c "import json; p='.github/docs-surfaces.json'; d=json.load(open(p)); d['retired']=['/alpha:ru','old-thing.json']; json.dump(d, open(p,'w'))"
sed -i.bak 's#<h1>alpha</h1>#<h1>alpha</h1><p>See <code>old-thing.json</code>.</p>#' site/alpha/index.html
detect
expect "T4-RETIRED page mention" 1 "$(count stale-mention site/alpha/index.html)"
expect "T4-BOUNDARY /alpha:ru never matches /alpha:run" "old-thing.json" "$(field stale-mention token)"
mkdir -p site/alpha/examples && printf '<p>old-thing.json</p>\n' > site/alpha/examples/session.html
python3 -c "import json; p='.github/docs-surfaces.json'; d=json.load(open(p)); d['surfaces'].append('site/**/*.html'); json.dump(d, open(p,'w'))"
detect
expect "T4-FROZEN a surface glob that reaches examples/ is still overruled by frozen" 1 "$(count stale-mention)"
python3 -c "import json; p='.github/docs-surfaces.json'; d=json.load(open(p)); d['frozen']=[]; json.dump(d, open(p,'w'))"
detect
expect "T4-FROZEN non-vacuous: without frozen the example is flagged" 2 "$(count stale-mention)"

# T4-BOUNDARY-HYPHEN: a retired name never matches a live one it prefixes across `-` or `.x`
# (Review Focus 4: /lens:render vs /lens:render-review); sentence punctuation still ends a name.
fx_repo hyphen
python3 -c "import json; p='.github/docs-surfaces.json'; d=json.load(open(p)); d['retired']=['/alpha:go','alpha-log']; json.dump(d, open(p,'w'))"
put alpha/README.md '# alpha' '' '## Skills' '' '### `/alpha:run`' '' 'Use `/alpha:go-fast` now.' \
  'Writes `alpha-log.json`.' 'See `alpha-log-v2`.' '' '## Prerequisites' '' '- **git** — history'
detect
expect "T4-BOUNDARY-HYPHEN no match across - or .x" 0 "$(count stale-mention)"
printf '%s\n' 'Old: `/alpha:go`.' 'Old log: alpha-log.' >> alpha/README.md
detect
expect "T4-BOUNDARY-HYPHEN non-vacuous: exact names before punctuation match" 2 "$(count stale-mention)"

# T4-REMOVED: a removed skill becomes /alpha:<name>; a deleted file's full path is a candidate.
fx_repo removed
put alpha/skills/old/SKILL.md '---' 'name: old' 'description: Old.' '---'
put alpha/docs-note.md 'x'
git add -A && git commit -qm old && git branch -f main HEAD
git rm -rq alpha/skills/old alpha/docs-note.md && git commit -qm "remove old"
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=json.load(open('$SCRATCH/c.json')); sys.exit(0 if '/alpha:old' in c and 'alpha/docs-note.md' in c else 1)" \
  && echo "ok: T4-REMOVED candidates" || fail "T4-REMOVED $(cat "$SCRATCH/c.json")"

# T4-ALIVE: a token that still exists as a file is not a candidate.
fx_repo alive
put alpha/schema.json '{}'
git add -A && git commit -qm schema && git branch -f main HEAD
bump 1.1.0 '- `schema.json` relocated from `alpha/old/` to `alpha/`.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=json.load(open('$SCRATCH/c.json')); sys.exit(0 if 'schema.json' not in c and 'alpha/old/' in c else 1)" \
  && echo "ok: T4-ALIVE live file dropped, retired dir kept" || fail "T4-ALIVE $(cat "$SCRATCH/c.json")"

# T4-LIVE (final review C1): a live skill or agent named in a retirement sentence is never a
# candidate. The verb retires something of it (a flag, an output, a prompt), not the name, and on
# the real repo one such line opened 29 stale-mentions of `/onboard:evolve` on correct docs. Each
# phrasing reads the name (after a past verb, or under `### Removed`), so only liveness drops it.
# live_case <label> <live token> <changelog line...>
live_case() {
  local label="$1" tok="$2"
  shift 2
  fx_repo "live-$label"
  put alpha/skills/render-view/SKILL.md '---' 'name: render-view' 'description: Renders.' '---'
  printf '%s\n' '' 'Use `render-view`, and `alpha:checker` reviews.' >> alpha/README.md
  git add -A && git commit -qm live && git branch -f main HEAD
  bump 1.1.0 "$@"
  bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
  python3 -c "import json,sys; sys.exit(1 if sys.argv[1] in json.load(open(sys.argv[2])) else 0)" \
    "$tok" "$SCRATCH/c.json" \
    && echo "ok: T4-LIVE $label: live $tok is not a candidate" || fail "T4-LIVE $label $(tr -d '\n' < "$SCRATCH/c.json")"
  detect
  expect "T4-LIVE $label: no stale-mention of the live $tok" 0 "$(count stale-mention)"
}
live_case removed-from /alpha:run '- Removed the `--xx` flag of `/alpha:run`.'
live_case moved render-view '- Moved `render-view` output to a new path.'
live_case removed-heading /alpha:run '### Removed' '- `/alpha:run` no longer offers the `--yy` prompt.'
live_case agent alpha:checker '- Removed the `--zz` option of `alpha:checker`.'
# The retired name itself is still a candidate: a removed skill stays one beside a live sibling.
fx_repo live-removed
put alpha/skills/old-view/SKILL.md '---' 'name: old-view' 'description: Old.' '---'
git add -A && git commit -qm old && git branch -f main HEAD
git rm -rq alpha/skills/old-view && git commit -qm "remove old-view"
bump 1.1.0 '- Removed `old-view`; `/alpha:run` covers it.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=json.load(open(sys.argv[1])); sys.exit(0 if 'old-view' in c and '/alpha:old-view' in c and '/alpha:run' not in c else 1)" \
  "$SCRATCH/c.json" && echo "ok: T4-LIVE non-vacuous: the removed skill is still a candidate" \
  || fail "T4-LIVE removed $(tr -d '\n' < "$SCRATCH/c.json")"

# T4-ACTOR (final review C1, deferred T4 item): before a present-tense or base-form verb stands its
# actor, not the thing retired — "`/onboard:evolve` now removes …", "`newKey` replaces `oldKey`" —
# while a past form still reads both sides ("`x` is removed", "Removed `x`"). T4-HYPHEN: a verb
# glued behind a hyphen ("unanimous-drop") is part of a compound name, not a verb.
fx_repo actor
bump 1.1.0 '- `newKey` replaces `oldKey` in the config.' '- `stayKey` now drops stale rows.' \
  '- The unanimous-drop rule in `x-rule.md` is clarified.' '- `gone-key` is removed.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=json.load(open(sys.argv[1])); sys.exit(0 if 'oldKey' in c and 'gone-key' in c and 'newKey' not in c and 'stayKey' not in c else 1)" \
  "$SCRATCH/c.json" && echo "ok: T4-ACTOR the actor of a present verb is not a candidate; its object is" \
  || fail "T4-ACTOR $(tr -d '\n' < "$SCRATCH/c.json")"
python3 -c "import json,sys; sys.exit(1 if 'x-rule.md' in json.load(open(sys.argv[1])) else 0)" "$SCRATCH/c.json" \
  && echo "ok: T4-HYPHEN unanimous-drop is not a verb" || fail "T4-HYPHEN $(tr -d '\n' < "$SCRATCH/c.json")"

# T4-INTRANS (SDD ruling R30 c): a present-tense or base-form verb used without an object has no
# actor before it. Its subject is the thing retired: "`oldKey` renames to `newKey`", "`old-flag`
# drops out". That is a verb followed by nothing, or by to / into / → / out / from / away. Only
# the names back to the previous verb of the clause are read (a compound predicate's actor stays
# out), and a name after the verb is where the thing went, never a candidate.
intrans() { # <what> <names that must be candidates> <names that must not be> [label, T4-INTRANS]
  local label="${4:-T4-INTRANS}"
  python3 - "$SCRATCH/c.json" "$2" "$3" <<'PY' && echo "ok: $label $1" || fail "$label $1 — $(tr -d '\n' < "$SCRATCH/c.json")"
import json, sys
c = json.load(open(sys.argv[1]))
missing = [t for t in sys.argv[2].split() if t not in c]
extra = [t for t in sys.argv[3].split() if t in c]
if missing or extra:
    print("missing %s, unwanted %s" % (missing, extra))
sys.exit(1 if missing or extra else 0)
PY
}
fx_repo intrans
bump 1.1.0 '- `oldKey` renames to `newKey`.' '- `old-flag` drops out.' '- `gone-key` drops from the schema.' \
  '- `past-knob` retires.' '- `old-page.md` moves into `new-dir/`.' '- `arrow-old` moves → `arrow-new`.' \
  '- `first-key` and `second-key` drop away.' '- `dash-flag` retires — nothing read it.' \
  '- `actorKey` replaces `objKey` and moves to the top.' '- `out-key` drops out of `kept-file.md`.' \
  '- `busy-tool` moves `moved-old` to `moved-new`.' '- `side-tool` moves in a new direction.' \
  '- `keep-tool` now removes stale rows.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
intrans "renames to: the subject, not the new name" "oldKey" "newKey"
intrans "drops out, drops from" "old-flag gone-key" ""
intrans "a verb that ends its clause" "past-knob dash-flag" ""
intrans "moves into, moves →: the subject, not where it went" "old-page.md arrow-old" "new-dir/ arrow-new"
intrans "every name of a list subject" "first-key second-key" ""
intrans "a compound predicate reads back to the previous verb only" "objKey" "actorKey"
intrans "a name after the verb is not a candidate" "out-key" "kept-file.md"
intrans "a verb with an object still reads only its object" "moved-old" "busy-tool moved-new keep-tool"
intrans "a follower outside the list leaves the actor alone" "" "side-tool"

# T4-FROM (TW-12, ruling 12): after a removal verb (removed / deleted / dropped, in any form),
# the name a `from` points at is not retired: "`x` is removed from the `y` marketplace" retires `x`,
# and `y` is only where it was. After any other verb, a plain `from` is read as before: "renamed
# from" and "moved from" still keep both names.
fx_repo fromsplit
bump 1.1.0 '- `gone-tool` is removed from the `kept-market` marketplace.' \
  '- `old-row` is deleted from `kept-table.json`.' '- Dropped `old-col` from `kept-view.md`.' \
  '- `ren-old` is renamed from `ren-older`.' '- Moved `mv-file.md` from `src-dir/`.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
intrans "removed/deleted/dropped from: the thing removed, not where from" \
  "gone-tool old-row old-col" "kept-market kept-table.json kept-view.md" T4-FROM
intrans "plain from after another verb is unchanged" "ren-old ren-older mv-file.md src-dir/" "" T4-FROM
# The same split on the other paths that read a removal verb's clause: a present form, a clause
# handed over across the colon or dash beside the verb (both hand-over calls), and the verbless
# bullet under a `### Removed` heading. The heading comes last, so only the bullet after it is under it.
fx_repo fromsplit2
bump 1.1.0 '- Removes `pres-tool` from `kept-pres.md`.' '- **Removed**: `hand-tool` from `kept-hand.md`.' \
  '- `left-tool` from `kept-left.md` — removed.' '' '### Removed' '- `sec-tool` from `kept-sec.md`.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
intrans "present form: removes … from" "pres-tool" "kept-pres.md" T4-FROM
intrans "a clause handed over after a colon: **Removed**: … from" "hand-tool" "kept-hand.md" T4-FROM
intrans "a clause handed over before a dash: … from … — removed" "left-tool" "kept-left.md" T4-FROM
intrans "a Removed heading's bullet: … from" "sec-tool" "kept-sec.md" T4-FROM

# Only the name a `from` points at is skipped, so every other object of the sentence still counts:
# a second object after the first `from`, an object that follows its own `from`, and one joined by
# `and` or a comma to a `from` that names nothing.
fx_repo fromsplit3
bump 1.1.0 '- Removed `two-a` from `kept-a.md` and `two-b` from `kept-b.json`.' \
  '- `sub-a` is removed from `kept-c.md`, `sub-b` from `kept-d.md`.' '- Dropped from `kept-e.sh` the `lateMode` option.' \
  '- Removed the `wiz-a` flag from the wizard and the `wiz-b` key.' '- Removed `com-a` from the docs, `com-b` too.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
intrans "every object of a removal sentence" "two-a two-b sub-a sub-b lateMode wiz-a wiz-b com-a com-b" \
  "kept-a.md kept-b.json kept-c.md kept-d.md kept-e.sh" T4-FROM

# The name a `from` points at can stand in Markdown: bold, italics or a link.
fx_repo fromsplit4
bump 1.1.0 '- Removed `md-a` from **`kept-bold.md`**.' '- Removed `md-b` from _`kept-ital.md`_.' \
  '- Removed `md-c` from [`kept-link.md`](https://example.invalid/x).' '- Dropped `md-d` from the page **`kept-word.md`**.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
intrans "a from that points at a name in Markdown" "md-a md-b md-c md-d" \
  "kept-bold.md kept-ital.md kept-link.md kept-word.md" T4-FROM

# V4 tuning, pinned with the exact entry shapes the full history produced.
# T4-CLAUSE: a retirement verb reads only its own clause (`:`, `—`, `–` and parentheses bound it).
# Live names in a lead-in, an aside or a parenthetical were the history's false candidates
# (walkthrough:render, codebase-analyzer, claude-opus-4-8[1m], guides/agents-guide, paths: …).
# T4-EVERYVERB: every verb is read, not only the first — the rename below sits behind a bold lead-in
# whose own `renamed with` splits before any token (onboard 3.1.0's greenfield-drift.json entry).
# T4-FIXTURE: a legacy file kept under a tests fixtures/ dir does not keep the retired name alive.
fx_repo clause
put tests/alpha/fixtures/legacy/.claude/old-drift.json '{}'
git add -A && git commit -qm fixture && git branch -f main HEAD
bump 1.1.0 \
  '- fix: `alpha:run` is now model-invocable — dropped `disable-model-invocation: true` (kept `user-invocable: false`, matching `alpha:core`).' \
  '- **Dead `analysis` skill folded into `alpha-analyzer`**: the undispatched `old-analysis` skill is deleted;' \
  '- single-sourced the default (updated to `model-x[1m]`), and removed a phantom `answers.model` field.' \
  '- **Drift-log renamed with a migration (why)**: the drift log `.claude/old-drift.json` is renamed to `.claude/new-drift.json`.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=json.load(open('$SCRATCH/c.json')); bad=[t for t in ('alpha:run','alpha:core','alpha-analyzer','model-x[1m]') if t in c]; sys.exit(1 if bad else 0)" \
  && echo "ok: T4-CLAUSE names outside the verb's clause are not candidates" || fail "T4-CLAUSE $(cat "$SCRATCH/c.json")"
python3 -c "import json,sys; c=json.load(open('$SCRATCH/c.json')); sys.exit(0 if 'old-analysis' in c and 'answers.model' in c and '.claude/old-drift.json' in c else 1)" \
  && echo "ok: T4-EVERYVERB each verb's own object is a candidate" || fail "T4-EVERYVERB $(cat "$SCRATCH/c.json")"
python3 -c "import json,sys; c=json.load(open('$SCRATCH/c.json')); sys.exit(0 if 'old-drift.json' in c and '.claude/new-drift.json' not in c else 1)" \
  && echo "ok: T4-FIXTURE a fixture copy does not keep old-drift.json alive" || fail "T4-FIXTURE $(cat "$SCRATCH/c.json")"

# Fix round 1 — recall holes the review found.
# T4-SECTION: a verbless bullet under a `### Removed` heading is a retirement (handoff 1.0.2's
# `trigger-phrases`); the same shape under `### Changed`, or under a heading that merely mentions a
# rename further in, is not.
fx_repo section
bump 1.1.0 '### Changed' '- The `other-knob` setting is documented.' '' \
  '### Fixes — the drift-log rename' '- The `live-knob` doc is clearer.' '' \
  '### Removed' '- The `trigger-knob` setting from the docs — it was never read by any code.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=json.load(open('$SCRATCH/c.json')); sys.exit(0 if c == ['trigger-knob'] else 1)" \
  && echo "ok: T4-SECTION only the Removed bullet's name" || fail "T4-SECTION $(cat "$SCRATCH/c.json")"

# T4-PRESENT: present and imperative verbs retire too (walkthrough 0.2.0's "Remove the …").
fx_repo present
bump 1.1.0 '- Remove the `collect-context.sh` helper and its smoke test — alpha is now script-free.' \
  '- Renames `old-key` to `new-key`.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=json.load(open('$SCRATCH/c.json')); sys.exit(0 if 'collect-context.sh' in c and 'old-key' in c and 'new-key' not in c else 1)" \
  && echo "ok: T4-PRESENT remove / renames" || fail "T4-PRESENT $(cat "$SCRATCH/c.json")"

# T4-WIDEN: when the verb's own clause holds no name and a colon or dash sits right beside the verb,
# the adjacent clause is read — the commonest retirement shapes.
fx_repo widen
bump 1.1.0 '- **Removed**: `old-tool.sh` and `other-tool.sh`.' '- Removed: `gone-tool.sh`.' \
  '- `dash-tool.sh` — removed; use `new-tool.sh` instead.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=json.load(open('$SCRATCH/c.json')); sys.exit(0 if sorted(c) == ['dash-tool.sh','gone-tool.sh','old-tool.sh','other-tool.sh'] else 1)" \
  && echo "ok: T4-WIDEN colon and dash shapes" || fail "T4-WIDEN $(cat "$SCRATCH/c.json")"

# T4-SCRIPTREL: a removed script or schema is a candidate as its plugin-relative path and basename
# too (spec § 5: removed script names and schema files), so a README naming scripts/tool.sh is caught.
fx_repo scriptrel
put alpha/schemas/out.schema.json '{}'
printf '%s\n' '' 'Run `scripts/tool.sh` to build.' >> alpha/README.md
git add -A && git commit -qm schema && git branch -f main HEAD
git rm -q alpha/scripts/tool.sh alpha/schemas/out.schema.json && git commit -qm "drop tool and schema"
detect
expect "T4-SCRIPTREL README names the removed script" 1 "$(count stale-mention alpha/README.md)"
expect "T4-SCRIPTREL token is the plugin-relative path" "scripts/tool.sh" "$(field stale-mention token)"
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=json.load(open('$SCRATCH/c.json')); sys.exit(0 if {'tool.sh','scripts/tool.sh','out.schema.json','schemas/out.schema.json'} <= set(c) else 1)" \
  && echo "ok: T4-SCRIPTREL relative path + basename for script and schema" || fail "T4-SCRIPTREL $(cat "$SCRATCH/c.json")"

# T4-LIVELIST (SDD ruling R30 f): a retirement sentence that names a live config key makes the key
# a candidate ("Removed the `fast` alias of `defaultMode`"), and alive() knows only paths, skills
# and agents. A live[] entry in docs-surfaces.json drops the candidate, and only while a plugin
# source still has the token: a tracked regular file under a plugin's directory that is not a doc
# surface, a frozen doc, a CHANGELOG.md, a fixture, or a path the write fence lets a run change.
setlive() { # <live json> [retired json] — write live[] (and retired[]) into the working config
  python3 - "$1" "${2:-}" <<'PY'
import json, sys
p = ".github/docs-surfaces.json"
d = json.load(open(p))
d["live"] = json.loads(sys.argv[1])
if sys.argv[2]:
    d["retired"] = json.loads(sys.argv[2])
json.dump(d, open(p, "w"))
PY
}
in_candidates() { # <token> — exit 0 when --candidates lists it
  bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json" 2>"$SCRATCH/stderr"
  python3 -c "import json,sys; sys.exit(0 if sys.argv[1] in json.load(open(sys.argv[2])) else 1)" "$1" "$SCRATCH/c.json"
}
fx_repo livelist
printf '%s\n' '' 'Reads `defaultMode` from the config.' >> alpha/skills/run/SKILL.md
printf '%s\n' '' 'Set `defaultMode` in the config.' >> alpha/README.md
git add -A && git commit -qm key && git branch -f main HEAD
bump 1.1.0 '- Removed the `fast` alias of `defaultMode`.'
detect
expect "T4-LIVELIST with no live key in the config, the live name is flagged" 1 "$(count stale-mention alpha/README.md)"
setlive '["defaultMode", "never-a-candidate"]'
detect
expect "T4-LIVELIST a proven entry closes the flag" "0 0" "$RC $(count stale-mention)"
if in_candidates defaultMode; then fail "T4-LIVELIST --candidates still lists the proven name: $(tr -d '\n' < "$SCRATCH/c.json")"
else echo "ok: T4-LIVELIST --candidates lists only what is undecided"; fi

# T4-LIVELIST-BOTH: retired[] wins. A name in both lists stays flagged.
setlive '["defaultMode"]' '["defaultMode"]'
detect
expect "T4-LIVELIST-BOTH retired[] wins over live[]" 1 "$(count stale-mention alpha/README.md)"
setlive '["defaultMode"]' '[]'

# T4-LIVELIST-UNPROVEN: the code drops the key. The entry is still in live[] and does nothing. The
# README, a plugin reference, the CHANGELOG, a test outside the plugin, a file beside the ledger and
# a fixture inside the plugin all still name it, and none of them is a plugin source.
put alpha/skills/run/SKILL.md '---' 'name: run' 'description: Runs.' '---' '' '# Run'
put alpha/references/guide.md 'Set `defaultMode`.'
put tests/test_mode.sh 'echo defaultMode'
put .github/notes.json '{"defaultMode": 1}'
put alpha/tests/fixtures/legacy/config.json '{"defaultMode": "fast"}'
git add -A && git commit -qm "the code drops the key"
detect
expect "T4-LIVELIST-UNPROVEN an entry no plugin source has does nothing" 1 "$(count stale-mention alpha/README.md)"
if in_candidates defaultMode; then echo "ok: T4-LIVELIST-UNPROVEN --candidates lists it again"
else fail "T4-LIVELIST-UNPROVEN --candidates hides an unproven name: $(tr -d '\n' < "$SCRATCH/c.json")"; fi

# T4-LIVELIST-WHOLE: the proof is on the whole token, by the rule the doc lines are matched with.
put alpha/scripts/tool.sh '#!/usr/bin/env bash' 'echo "$defaultModeLegacy" defaultMode-v2 defaultMode.json'
detect
expect "T4-LIVELIST-WHOLE a longer name is not the token" 1 "$(count stale-mention alpha/README.md)"
put alpha/scripts/tool.sh '#!/usr/bin/env bash' 'echo "$defaultMode".'
detect
expect "T4-LIVELIST-WHOLE non-vacuous: the exact name before punctuation proves it" 0 "$(count stale-mention alpha/README.md)"
git checkout -q -- alpha/scripts/tool.sh

# T4-LIVELIST-SYMLINK: only a regular file proves. A tracked symlink into a doc surface would let a
# run write its own proof, since it may edit the doc.
ln -s ../../README.md alpha/skills/run/notes.md
git add -A && git commit -qm "a symlink to the README"
detect
expect "T4-LIVELIST-SYMLINK a symlink to a doc proves nothing" 1 "$(count stale-mention alpha/README.md)"
git rm -q alpha/skills/run/notes.md && git commit -qm "no symlink"

# T4-LIVELIST-ALLOWED: a path the write fence lets a run change is never a plugin source, even
# inside a plugin's directory (here the plugin's page), and neither is a frozen doc there.
python3 - <<'PY'
import json
p = ".github/docs-surfaces.json"
d = json.load(open(p))
d["pages"]["alpha"] = "alpha/page.html"
d["frozen"].append("alpha/history/**")
json.dump(d, open(p, "w"))
PY
{ fx_page 1.1.0; echo '<p>defaultMode</p>'; } > alpha/page.html
put alpha/history/2025.md 'It was `defaultMode` then.'
git add -A && git commit -qm "a page and a frozen doc inside the plugin"
detect
expect "T4-LIVELIST-ALLOWED neither a writable page nor a frozen doc proves" "0 1" "$RC $(count stale-mention alpha/README.md)"

# T4-LIVELIST-OWNCONFIG: what a plugin source is comes from HEAD's config, for the detector as for
# the fence and the PR body. The working tree's config is the run's to edit: one that drops the
# README from `surfaces` would turn a doc the run may write into the proof of its own entry, and the
# gate would close flags that the fence, judging from HEAD, refuses to close.
fx_repo livelist-ownconfig
printf '%s\n' '' 'Set `defaultMode` in the config.' >> alpha/README.md
put alpha/references/guide.md 'Set `defaultMode`.'
git add -A && git commit -qm docs && git branch -f main HEAD
bump 1.1.0 '- Removed the `fast` alias of `defaultMode`.'
python3 -c "import json; p='.github/docs-surfaces.json'; d=json.load(open(p)); d['live']=['defaultMode']; d['surfaces'].remove('{plugin}/README.md'); json.dump(d, open(p,'w'))"
detect
expect "T4-LIVELIST-OWNCONFIG a doc dropped from the working config's surfaces proves nothing" "0 1" "$RC $(count stale-mention alpha/references/guide.md)"
if in_candidates defaultMode; then echo "ok: T4-LIVELIST-OWNCONFIG --candidates still lists the name"
else fail "T4-LIVELIST-OWNCONFIG --candidates hides the name: $(tr -d '\n' < "$SCRATCH/c.json")"; fi

# T4-LIVELIST-META: a token is matched as written (`modes[]` is not a character class), and a
# plugin source that is not UTF-8 is read without a crash.
fx_repo livelist-meta
printf '%s\n' '' 'Reads `modes[]` from the config.' >> alpha/skills/run/SKILL.md
printf '\377\376\000binary\n' > alpha/skills/run/blob.bin
printf '%s\n' '' 'Set `modes[]` in the config.' >> alpha/README.md
git add -A && git commit -qm key && git branch -f main HEAD
bump 1.1.0 '- Removed the `fast` value of `modes[]`.'
detect
expect "T4-LIVELIST-META non-vacuous: flagged without an entry" 1 "$(count stale-mention alpha/README.md)"
setlive '["modes[]"]'
detect
expect "T4-LIVELIST-META proven as written, beside a non-UTF-8 source" "0 0" "$RC $(count stale-mention)"

# T4-FAVOR (SDD ruling R30 f): "in favor of" / "in favour of" hands over to the new name, as `to`
# and `with` do. onboard's "drop the `eval …` pattern in favor of a literal `__TEST_CMD__`
# placeholder" made the new placeholder a candidate, and three correct doc lines false flags.
fx_repo favor
bump 1.1.0 '- Hardened the template: drop the `--old-flag` option in favor of a literal `__NEW_CMD__` placeholder.' \
  '- Removed `old-mode.json` in favour of `new-mode.json`.'
bash "$DETECT" --candidates main..HEAD > "$SCRATCH/c.json"
python3 -c "import json,sys; c=set(json.load(open(sys.argv[1]))); sys.exit(0 if {'--old-flag','old-mode.json'} <= c and not {'__NEW_CMD__','new-mode.json'} & c else 1)" \
  "$SCRATCH/c.json" && echo "ok: T4-FAVOR the old names are candidates, the names after 'in favo(u)r of' are not" \
  || fail "T4-FAVOR $(tr -d '\n' < "$SCRATCH/c.json")"

# T4-BADDATA: malformed retired[] / intentional[] (the unattended model writes both) exits 2 with a
# message, never a traceback and never a pile of bogus obligations.
fx_repo baddata
for bad in "retired=[5]" 'retired=[""]' 'retired=["  "]'; do
  python3 -c "import json; p='.github/docs-surfaces.json'; d=json.load(open(p)); d['retired']=json.loads('${bad#retired=}'); json.dump(d, open(p,'w'))"
  detect
  expect "T4-BADDATA $bad exits 2" 2 "$RC"
  expect "T4-BADDATA $bad no traceback" 0 "$(grep -c Traceback "$SCRATCH/stderr")"
done
python3 -c "import json; p='.github/docs-surfaces.json'; d=json.load(open(p)); d['retired']=[]; json.dump(d, open(p,'w'))"
# live[] is validated as retired[] is, and --candidates reads it too. Absent is not malformed.
for bad in '5' '[5]' '[""]' '["  "]'; do
  python3 -c "import json,sys; p='.github/docs-surfaces.json'; d=json.load(open(p)); d['live']=json.loads(sys.argv[1]); json.dump(d, open(p,'w'))" "$bad"
  detect
  expect "T4-BADDATA live=$bad exits 2" 2 "$RC"
  expect "T4-BADDATA live=$bad no traceback" 0 "$(grep -c Traceback "$SCRATCH/stderr")"
  RC=0; bash "$DETECT" --candidates main..HEAD >/dev/null 2>"$SCRATCH/stderr" || RC=$?
  expect "T4-BADDATA live=$bad --candidates exits 2" 2 "$RC"
  expect "T4-BADDATA live=$bad --candidates no traceback" 0 "$(grep -c Traceback "$SCRATCH/stderr")"
done
python3 -c "import json; p='.github/docs-surfaces.json'; d=json.load(open(p)); d.pop('live'); json.dump(d, open(p,'w'))"
detect
expect "T4-BADDATA a config with no live key loads" 0 "$RC"
for bad in '["oops"]' '[{"file": "alpha/README.md", "token": "x-y", "context": "", "reason": "r"}]' \
  '[{"file": "alpha/README.md", "token": "x-y", "context": "c", "reason": 5}]'; do
  python3 -c "import json,sys; json.dump({'schemaVersion': 1, 'entries': {}, 'intentional': json.loads(sys.argv[1])}, open('.github/docs-ledger.json', 'w'))" "$bad"
  detect
  expect "T4-BADDATA intentional $bad exits 2" 2 "$RC"
  expect "T4-BADDATA intentional $bad no traceback" 0 "$(grep -c Traceback "$SCRATCH/stderr")"
done

exit "$failures"
