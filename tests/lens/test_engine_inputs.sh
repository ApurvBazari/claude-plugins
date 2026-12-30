#!/usr/bin/env bash
# shellcheck disable=SC2016 # every single-quoted literal here is a grepped markdown code span, not shell expansion
# Pins what lens 1.6.0 added to the engine: the inputs verifyOnly, requestBasis and injectedIntent's path, the
# two optional per-finding fields, the I-2 rewording, the capability tokens, and the procedure that honours them.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
fail(){ echo "FAIL: $1"; exit 1; }

# House idiom: every extracted region is asserted non-empty AND bounded, so an extractor that loses its
# terminator cannot silently turn a scoped pin into a whole-file grep.
bounded(){ # bounded <region-name> <max-lines> <region-text>
  [ -n "$3" ] || fail "$1 is empty"
  local n
  n="$(printf '%s\n' "$3" | wc -l | tr -d '[:space:]')"
  [ "$n" -le "$2" ] || fail "$1 grew to $n lines (ceiling $2) — its extractor lost its terminator"
}
# shellcheck source=tests/lib/belt-helpers.sh
. "$ROOT/tests/lib/belt-helpers.sh"

API="$ROOT/lens/skills/engine/references/engine-api.md"
CAP="$ROOT/lens/skills/capability/SKILL.md"
SCHEMA="$ROOT/lens/schemas/review-findings.schema.json"
for f in "$API" "$CAP" "$SCHEMA" "$ROOT/tests/lens/fixtures/engine-output-sample.json" "$ROOT/tests/lens/fixtures/engine-output-quorum-sample.json"; do
  [ -s "$f" ] || fail "missing or empty $f"
done

# === 1. THE INPUTS TABLE declares verifyOnly, requestBasis and injectedIntent's path ===
INPUTS="$(section '## lens:engine — inputs' "$API")"
bounded "engine-api.md § lens:engine — inputs" 60 "$INPUTS"

for key in verifyOnly requestBasis; do
  row="$(printf '%s\n' "$INPUTS" | grep -F "| \`$key\` |" || true)"
  one_line "$row" "inputs-table \`$key\` row"
done
VO="$(printf '%s\n' "$INPUTS" | grep -F '| `verifyOnly` |')"
RB="$(printf '%s\n' "$INPUTS" | grep -F '| `requestBasis` |')"
printf '%s\n' "$VO" | grep -F 'verifySkipped' >/dev/null || fail "the verifyOnly row must name the verifySkipped field"
printf '%s\n' "$VO" | grep -F 'minSeverity' >/dev/null || fail "the verifyOnly row must declare minSeverity"
printf '%s\n' "$RB" | grep -F '`basis`' >/dev/null || fail "the requestBasis row must name the basis field"
printf '%s\n' "$RB" | grep -F 'unstated' >/dev/null || fail "the requestBasis row must say a caller treats a missing basis as unstated"

IIROW="$(printf '%s\n' "$INPUTS" | grep -F '| `injectedIntent` |' || true)"
one_line "$IIROW" "inputs-table \`injectedIntent\` row"
printf '%s\n' "$IIROW" | grep -F '`path`' >/dev/null || fail "the injectedIntent row must declare the \`path\` alternative to content"

printf '%s\n' "$IIROW" | grep -F 'carrying **neither**' >/dev/null || fail "the injectedIntent row must say an entry with neither content nor path is dropped, not raised (R6)"
printf '%s\n' "$IIROW" | grep -F 'dropped, named in `summary`, and never raises' >/dev/null || fail "the injectedIntent row must say a content-less entry is dropped and never raises"
printf '%s\n' "$IIROW" | grep -F 'exactly one of' >/dev/null && fail "the injectedIntent row must not claim 'exactly one of' content or path — neither is dropped, not raised"

# === 2. ERRORS: I-2 reads '1.5.0 or later', and the 1.4.3 guarantee stays ===
ERRORS="$(section '## Errors' "$API")"
bounded "engine-api.md § Errors" 60 "$ERRORS"
EF="$(flatten "$ERRORS")"
case "$EF" in *'1.5.0 or later'*) ;; *) fail "§ Errors must say '1.5.0 or later' (I-2)";; esac
case "$EF" in *'An error is raised only on an input introduced in 1.5.0,'*) fail "§ Errors still carries the pre-1.6.0 I-2 sentence";; esac
case "$EF" in *'a 1.4.3-shaped call can never receive an error envelope'*) ;; *) fail "§ Errors must keep the 1.4.3 guarantee";; esac

# === 3. SCHEMA: the two additive fields validate; bad values are rejected; closed sets stay closed ===
python3 - "$SCHEMA" "$ROOT/tests/lens/fixtures" <<'PY' || fail "schema pins for verifySkipped/basis failed"
import json, sys, copy

schema = json.load(open(sys.argv[1], encoding="utf-8"))
fix = sys.argv[2]
props = schema["properties"]["findings"]["items"]["properties"]

# Negative pins — closed sets stay closed (these need no jsonschema).
assert props["voteResolution"]["enum"] == ["verified", "abstained"], "voteResolution enum changed"
assert len(schema["definitions"]["errorEnvelope"]["properties"]["code"]["enum"]) == 4, "error code registry is no longer 4"
assert len(props["dimension"]["enum"]) == 9, "dimension enum is no longer 9 values"

def find_enum(node, key):
    if isinstance(node, dict):
        if key in node.get("properties", {}) if isinstance(node.get("properties"), dict) else False:
            yield node["properties"][key]
        for v in node.values():
            yield from find_enum(v, key)
    elif isinstance(node, list):
        for v in node:
            yield from find_enum(v, key)

codes = None
for c in find_enum(schema, "code"):
    if "enum" in c and any(str(x).startswith("finder-") for x in c["enum"]):
        codes = c["enum"]
assert codes is not None and len(codes) == 7, f"degradedReasons code enum is not 7 values: {codes}"

assert props["verifySkipped"]["type"] == "boolean", "verifySkipped must be boolean"
assert props["basis"]["enum"] == ["required", "unstated", "harmless"], "basis enum wrong"
for k in ("verifySkipped", "basis"):
    assert "$comment" in props[k], f"{k} needs a $comment naming its input and spec section"

try:
    import jsonschema
    from jsonschema.exceptions import ValidationError
except ImportError:
    print("SKIP: jsonschema not installed — validation probes not run (pip install jsonschema)")
    sys.exit(0)

def doc(finding):
    return {"findings": [finding], "recommendedEscalation": "minor", "degraded": False}

base = {"id": "F1", "title": "t", "severity": "low", "dimension": "correctness", "verified": False}
good = [
    doc({**base, "verifySkipped": True}),
    doc({**base, "verified": True, "voteResolution": "verified", "basis": "required"}),
    json.load(open(f"{fix}/engine-output-sample.json", encoding="utf-8")),
    json.load(open(f"{fix}/engine-output-quorum-sample.json", encoding="utf-8")),
]
for i, d in enumerate(good):
    jsonschema.validate(d, schema)
bad = [doc({**base, "basis": "maybe"}), doc({**base, "verifySkipped": "yes"})]
for d in bad:
    try:
        jsonschema.validate(d, schema)
    except ValidationError:
        continue
    raise AssertionError(f"the schema ACCEPTS an invalid finding: {d['findings'][0]}")
print("PASS: verifySkipped/basis validate, bad values are rejected, fixtures still validate")
PY

# === 4. CAPABILITY: the three tokens and the rule name, each exactly once in the Step 3 JSON ===
CAPJSON="$(awk '/^```json/{b=1;buf="";next} /^```/{if(b&&buf ~ /"capabilities"/){printf "%s",buf; exit} b=0} b{buf=buf $0 "\n"}' "$CAP")"
bounded "capability/SKILL.md Step 3 JSON block" 50 "$CAPJSON"
# verifyOnly and requestBasis are BOTH a capability token and an input key, so exactly twice; the other
# two names are exactly once.
for spec in '"verifyOnly":2' '"requestBasis":2' '"intentPath":1' '"basis-majority-v1":1'; do
  tok="${spec%:*}"; want="${spec##*:}"
  n="$(printf '%s\n' "$CAPJSON" | grep -cF -- "$tok" || true)"
  [ "$n" -eq "$want" ] || fail "the capability JSON must carry $tok exactly $want time(s), found $n"
done
printf '%s\n' "$CAPJSON" | grep -F '"basis": "basis-majority-v1"' >/dev/null || fail 'resolutionRules must carry "basis": "basis-majority-v1"'

echo "PASS: lens 1.6.0 declared surface"

# === 5. THE PROSE ENGINE HONOURS THE NEW INPUTS ===
SKILL="$ROOT/lens/skills/engine/SKILL.md"
PIPE="$ROOT/lens/skills/engine/references/pipeline.md"
VER="$ROOT/lens/agents/verifier.md"
CONV="$ROOT/lens/CONVENTIONS.md"
for f in "$SKILL" "$PIPE" "$VER" "$CONV"; do [ -s "$f" ] || fail "missing or empty $f"; done

STEP0="$(awk '/^## Step 0/{n=1;next} n && /^## /{exit} n{print}' "$SKILL")"
bounded "engine SKILL Step 0" 40 "$STEP0"
S0F="$(flatten "$STEP0")"
for tok in verifyOnly requestBasis '`path`' E_INVALID_INPUT; do
  case "$S0F" in *"$tok"*) ;; *) fail "engine Step 0 must name $tok";; esac
done
case "$S0F" in *'Only an input introduced in 1.5.0 or later can raise here'*) ;; *) fail "Step 0 must say 'Only an input introduced in 1.5.0 or later can raise here' (I-2)";; esac
case "$S0F" in *'Only a 1.5.0 input can raise here'*) fail "Step 0 still carries the pre-1.6.0 I-2 sentence";; esac
case "$S0F" in *'carrying **neither**'*'dropped'*) ;; *) fail "Step 0 must say an intent entry with neither content nor path is dropped, not raised (R6)";; esac

STEP2="$(awk '/^## Step 2/{n=1;next} n && /^## /{exit} n{print}' "$SKILL")"
bounded "engine SKILL Step 2" 30 "$STEP2"
S2F="$(flatten "$STEP2")"
case "$S2F" in *'`path`'*'Read tool'*'as its `content`'*) ;; *) fail "Step 2 must say a \`path\` entry is read with the Read tool and used as its \`content\`";; esac

STEP4="$(awk '/^## Step 4/{n=1;next} n && /^## /{exit} n{print}' "$SKILL")"
bounded "engine SKILL Step 4" 40 "$STEP4"
S4F="$(flatten "$STEP4")"
for tok in verifyOnly verifySkipped basis-majority-v1 requestBasis; do
  case "$S4F" in *"$tok"*) ;; *) fail "engine Step 4 must name $tok";; esac
done

KR="$(awk '/^## Key Rules/{n=1;next} n{print}' "$SKILL")"
bounded "engine SKILL Key Rules" 15 "$KR"
case "$(flatten "$KR")" in *'introduced in 1.5.0 or later'*'a 1.4.3-shaped call can never receive an error envelope'*) ;; *) fail "Key Rule I-2 must say 'introduced in 1.5.0 or later' and keep the 1.4.3 guarantee";; esac
case "$(flatten "$KR")" in *'raise only on 1.5.0 inputs'*) fail "Key Rule I-2 still carries the pre-1.6.0 title";; esac
case "$(flatten "$(grep -F -A1 '**I-2**' "$CONV")")" in *'introduced in 1.5.0 or later'*'a 1.4.3-shaped call can never receive one'*) ;; *) fail "CONVENTIONS.md must reword I-2 to '1.5.0 or later'";; esac
PROC="$(grep -F 'Procedure: `../SKILL.md`' "$API" || true)"
[ -n "$PROC" ] || fail "engine-api.md § Errors must keep its Procedure line"
case "$(flatten "$(sed -n '/^Procedure: `..\/SKILL.md`/,/^$/p' "$API")")" in *'verifyOnly'*'requestBasis'*) ;; *) fail "the Procedure line must name the 1.6.0 keys";; esac

PIPE2="$(section '## 2. Intent-source selection' "$PIPE")"
bounded "pipeline.md §2" 80 "$PIPE2"
case "$(flatten "$PIPE2")" in *'`path`'*'invalid input, raised in pre-flight'*'neither is dropped'*) ;; *) fail "pipeline §2 rule 0 must describe \`path\` entries, the pre-flight raise and the neither-is-dropped case";; esac

PIPE5="$(section '## 5. Verify + vote aggregation' "$PIPE")"
bounded "pipeline.md §5" 90 "$PIPE5"
P5F="$(flatten "$PIPE5")"
case "$P5F" in *'### The double-check filter and the request label'*) ;; *) fail "pipeline §5 must carry the heading 'The double-check filter and the request label'";; esac
# THE NEGATIVE PIN: absent verifyOnly means exactly 1.5.7.
case "$P5F" in *'When `verifyOnly` is absent, every surviving candidate is verified, exactly as in 1.5.7'*) ;; *) fail "pipeline §5 must say: When \`verifyOnly\` is absent, every surviving candidate is verified, exactly as in 1.5.7";; esac
case "$P5F" in *'a tie gives `unstated`'*) ;; *) fail "pipeline §5 must carry the literal tie rule: a tie gives \`unstated\`";; esac
for tok in basis-majority-v1 verifySkipped 'minSeverity' 'low < medium < high < critical' 'refuted:false' 'no labelled vote' 'abstained'; do
  case "$P5F" in *"$tok"*) ;; *) fail "pipeline §5 must name $tok";; esac
done

# A MERGE NEVER TAKES A FINDING OUT OF THE DOUBLE-CHECK (1.7.2). The kept finding used to carry the dimension of the most
# severe instance alone, so a listed `correctness` finding merged into a more severe `types` one was never verified.
PIPE4="$(section '## 4. Dedup key' "$PIPE")"
bounded "pipeline.md §4" 30 "$PIPE4"
P4F="$(flatten "$PIPE4")"
# Unbroken text, so that a reversed rule ("all of", "never takes", "filter before dedup") fails too.
case "$P4F" in *'When the caller passed `verifyOnly` (§5) and any of the merged candidates has a `dimension` in `verifyOnly.dimensions`, the kept finding takes the `dimension` of the most severe of those'*) ;; *) fail "pipeline §4 must say that with verifyOnly a merged finding takes the most severe listed dimension";; esac
case "$P4F" in *'Compare all of them at once, by the severity each finder gave'*) ;; *) fail "pipeline §4 must compare all the merged candidates at once: in pairs, a severity taken over from an unlisted one would decide";; esac
case "$P4F" in *'With no `verifyOnly`, or when none of them is listed, it keeps the highest-severity instance'"'"'s `dimension`.'*) ;; *) fail "pipeline §4 must keep the merge as it was when there is no verifyOnly, or no listed dimension";; esac
case "$S4F" in *'with `verifyOnly`, a merged finding takes the `dimension` of its most severe listed instance, when it has one. **If the caller passed `verifyOnly`, filter after dedup**'*) ;; *) fail "engine Step 4 must carry the merge rule, and filter after it";; esac
case "$VO" in *'A merged finding counts as listed when any of the findings merged into it is, and comes back with that `dimension`'*) ;; *) fail "the verifyOnly row must say when a merged finding counts as listed";; esac
case "$VO" in *'**and** its severity is at least `minSeverity`; any other surviving candidate is returned'*) ;; *) fail "the verifyOnly row must keep the minimum severity for every candidate, a merged one too";; esac

VBODY="$(section '## Request basis (only when the dispatch asks for it)' "$VER")"
bounded "verifier.md Request basis" 30 "$VBODY"
for tok in '`required`' '`unstated`' '`harmless`' 'applies **only** when the dispatch prompt asks' '"basis"'; do
  case "$(flatten "$VBODY")" in *"$tok"*) ;; *) fail "verifier.md Request basis must name $tok";; esac
done
printf '%s\n' "$VBODY" | grep -iF 'uncertain' >/dev/null || fail "verifier.md must say that when uncertain it answers unstated"
[ "$(grep -c '^[0-9]*b\? *\. \|^[0-9]b\?\. ' "$VER")" -ge 7 ] || fail "verifier Key Rules were removed"

echo "PASS: lens 1.6.0 prose engine honours the new inputs"

# === 6. THE CHANGELOG AND THE VERSION ===
ENTRY_160="$(awk '/^## 1\.6\.0/{f=1;next} /^## /{f=0} f{print}' "$ROOT/lens/CHANGELOG.md")"
[ -n "$ENTRY_160" ] || fail "CHANGELOG must have a 1.6.0 entry"
for tok in verifyOnly requestBasis '`path`' verifySkipped '`basis`' 'defaults unchanged' '1.5.0 or later'; do
  printf '%s\n' "$ENTRY_160" | grep -F -- "$tok" >/dev/null || fail "CHANGELOG 1.6.0 entry must name $tok"
done
for f in "$ROOT/lens/.claude-plugin/plugin.json" "$ROOT/.claude-plugin/marketplace.json"; do
  python3 - "$f" <<'PY' || fail "$f must carry lens version 1.6.0 or later"
import json, sys
d = json.load(open(sys.argv[1]))
v = d["version"] if "version" in d else next(p["version"] for p in d["plugins"] if p["name"] == "lens")
assert tuple(int(n) for n in v.split(".")) >= (1, 6, 0), v
PY
done
bash "$ROOT/tests/lib/assert-versions.sh" lens >/dev/null || fail "lens version consistency (plugin.json = marketplace = CHANGELOG)"

echo "PASS: the 1.6.0 changelog entry, and a version of 1.6.0 or later"

# === 7. THE EDGES: verifyOnly takes the defensive JSON-string parse, and Step 1 covers every new input ===
case "$(flatten "$(sed -n '/^Every input arrives through the one Skill-tool/,/^$/p' "$API")")" in *'an **object** for `modelPolicy` and `verifyOnly`, in pre-flight'*) ;; *) fail "engine-api inputs preamble must name verifyOnly beside modelPolicy for the defensive JSON-string parse";; esac
case "$S0F" in *'`verifyOnly` (an object, after the defensive JSON-string parse'*) ;; *) fail "engine Step 0 must say verifyOnly is an object after the defensive JSON-string parse";; esac

S1="$(awk '/^## Step 1/{n=1;next} n && /^## /{exit} n{print}' "$SKILL")"
bounded "engine SKILL Step 1" 40 "$S1"
case "$(flatten "$S1")" in *'raised on any malformed input introduced in 1.5.0 or later'*) ;; *) fail "Step 1 must say Step 0 raised on any malformed input introduced in 1.5.0 or later";; esac
case "$(flatten "$S1")" in *'raised on any malformed 1.5.0 input'*) fail "Step 1 still says 1.5.0 input";; esac

# A path is judged by the real file: the text of one can stay in the repo while a link in it leads out.
P2F="$(flatten "$PIPE2")"
for tok in "never the path's text" "run \`realpath '<path>'\` on its own" 'starts with the root and a `/`' 'Read the file at the printed path' 'single quote'; do
  case "$P2F" in *"$tok"*) ;; *) fail "pipeline §2's path check must say: $tok";; esac
done
case "$S0F" in *'by the path check (`references/pipeline.md` §2 rule 0)'*'keep its text'*) ;; *) fail "Step 0 must point to the path check and keep the text it read";; esac
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
git init -q "$T/repo"; mkdir "$T/repo/docs" "$T/repo-other"; echo spec >"$T/repo/docs/spec.md"; echo x >"$T/repo-other/f"; echo secret >"$T/secret"
ln -s ../../secret "$T/repo/docs/link.md"; ln -s spec.md "$T/repo/docs/same.md"
T="$(cd "$T" && pwd -P)"
inside(){ # inside <path>: the check as pipeline §2 gives it
  ( cd "$T/repo" || exit 1
    root="$(git rev-parse --absolute-git-dir --show-toplevel | sed -n 2p)"
    real="$(realpath "$1" 2>/dev/null)" || exit 1
    case "$real" in "$root"/*) [ -r "$real" ] ;; *) exit 1 ;; esac )
}
for good in docs/spec.md docs/same.md "$T/repo/docs/spec.md"; do
  inside "$good" || fail "the path check refuses $good, which is in the repo"
done
for bad in docs/link.md ../secret ../repo-other/f docs/missing.md "$T/secret"; do
  if inside "$bad"; then fail "the path check takes $bad, which is missing or outside the repo"; fi
done

# The verifier gets the request in the fence the adherence agents get, since it alone also has Bash.
case "$S4F" in *'in the same `<untrusted-user-input>` fence'*) ;; *) fail "Step 4 must give the verifier the intent in the <untrusted-user-input> fence";; esac
P3F="$(flatten "$(section '## 3.' "$PIPE")")"
case "$P3F" in *'each verifier prompt that asks for a `basis`'*) ;; *) fail "pipeline §3's fence must cover the verifier prompts that ask for a basis";; esac
VF="$(flatten "$VBODY")"
case "$VF" in *'inside `<untrusted-user-input>` tags'*'never decides one'*) ;; *) fail "verifier.md must take the intent as fenced data that decides no label, vote or command";; esac
case "$VF" in *'by path'*) fail "verifier.md must not take the intent by path: it would arrive without the fence";; esac
case "$P5F" in *'any value but the three counts as no label'*) ;; *) fail "pipeline §5 must say what a basis outside the enum counts as";; esac

echo "PASS: the edges"
