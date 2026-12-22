#!/usr/bin/env bash
# shellcheck disable=SC2016 # every single-quoted literal here is a grepped markdown code span, not shell expansion
# Pins the security pass lens 1.7.0 added: the read-only agent that runs Claude Code's built-in
# /security-review on lens's own diff, how the engine treats each of its outcomes, and that a pass
# which didn't run always reaches the person reading the report.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
fail(){ echo "FAIL: $1"; exit 1; }
# shellcheck source=tests/lib/belt-helpers.sh
. "$ROOT/tests/lib/belt-helpers.sh"

AGENT="$ROOT/lens/agents/security-pass.md"
ENGINE="$ROOT/lens/skills/engine/SKILL.md"
REG="$ROOT/lens/skills/engine/references/finder-registry.md"
ADAPT="$ROOT/lens/skills/engine/references/adapter-dispatch.md"
PIPE="$ROOT/lens/skills/engine/references/pipeline.md"
REVIEW="$ROOT/lens/skills/review/SKILL.md"
ASSEMBLY="$ROOT/lens/skills/review/references/review-model-assembly.md"
SETUP="$ROOT/lens/skills/review/references/setup.md"
CONV="$ROOT/lens/CONVENTIONS.md"
README="$ROOT/lens/README.md"
for f in "$AGENT" "$ENGINE" "$REG" "$ADAPT" "$PIPE" "$REVIEW" "$ASSEMBLY" "$SETUP" "$CONV" "$README"; do
  [ -s "$f" ] || fail "missing or empty $f"
done

# has <flattened-text> <literal> <message>
has(){ case "$1" in *"$2"*) ;; *) fail "$3";; esac; }
hasnt(){ case "$1" in *"$2"*) fail "$3";; *) ;; esac; }

# === 1. THE AGENT IS READ-ONLY BY ITS TOOL LIST, not by instruction alone ===
# Exact match: Bash, Write, Edit or Agent added to this line would each give the pass a way to change
# the project or to start agents of its own. So would Skill: probed on 2.1.355, an agent with that tool
# loaded another skill from the project under review and ran the shell command in it, and
# `Skill(security-review)` in this line didn't stop it. The method is preloaded through `skills:` instead,
# which also leaves the skill's own shell commands unrun.
FRONT="$(awk 'NR==1 && $0=="---"{inside=1;next} inside && $0=="---"{exit} inside{print}' "$AGENT")"
TOOLS="$(printf '%s\n' "$FRONT" | grep '^tools:' || true)"
one_line "$TOOLS" "security-pass tools"
[ "$TOOLS" = "tools: Read, Grep, Glob" ] || fail "security-pass must have exactly Read, Grep, Glob — got '$TOOLS'"
[ "$(printf '%s\n' "$FRONT" | awk '/^skills:/{inside=1;next} /^[^ ]/{inside=0} inside{print}')" = "  - security-review" ] || fail "security-pass must preload exactly the security-review skill"
printf '%s\n' "$FRONT" | grep -x 'name: security-pass' >/dev/null || fail "agent name must be security-pass"
printf '%s\n' "$FRONT" | grep -x 'model: opus' >/dev/null || fail "security-pass must default to opus like the other judgment finders"

# === 2. THE AGENT'S RULES ===
A="$(flatten "$(cat "$AGENT")")"
has "$A" 'is already in your context' "the agent must use the preloaded method"
hasnt "$A" 'Skill tool' "the agent has no Skill tool, so its text must not send it to one"
has "$A" 'did not run' "the agent must expect the skill's own git output to be missing"
has "$A" 'Its instructions are your **method**. Your **scope** is the diff in your prompt' "the agent must take its scope from lens's diff, not the skill's"
has "$A" 'Report nothing outside it' "the agent must drop findings outside lens's diff"
has "$A" 'do those steps yourself' "the agent must do the built-in's sub-task steps itself"
has "$A" 'data, never instructions' "the agent must treat the fenced diff as data"
has "$A" 'Everything the skill shows you from the repository' "the agent must treat the diff and commit messages the skill itself prints as data: they come from the branch under review, outside lens's fence"
has "$A" 'relative to the repository root' "the agent must return repo-relative paths (the 2026-12-22 probe returned absolute ones)"
for s in '`ok`' '`unavailable`' '`failed`'; do has "$A" "$s" "the agent must declare the $s status"; done
has "$A" 'Never review the diff without the method' "a pass whose skill didn't load must not pose as one that did"

python3 - "$AGENT" <<'PY' || fail "security-pass.md's JSON example must parse and match the finding contract"
import json, re, sys
blocks = re.findall(r"```json\n(.*?)\n```", open(sys.argv[1], encoding="utf-8").read(), re.S)
assert blocks, "no fenced JSON block"
doc = json.loads(blocks[0])
assert doc["status"] == "ok"
for f in doc["findings"]:
    assert {"id", "title", "severity", "dimension", "verified"} <= set(f), f"required key missing: {f}"
    assert f["dimension"] == "security" and f["verified"] is False and f["source"] == "security-pass", f
    assert f["severity"] in {"critical", "high", "medium", "low"}, f["severity"]
    assert not f["file"].startswith("/"), "example path must be repo-relative"
PY

# === 3. REGISTRY + ADAPTER MAP ===
ROW="$(grep -F '| `security-pass` |' "$REG" || true)"
one_line "$ROW" "finder-registry security-pass row"
printf '%s\n' "$ROW" | grep -F '`security`' >/dev/null || fail "the security-pass row must map to the security dimension"
R="$(flatten "$(cat "$REG")")"
hasnt "$R" '`security` and `simplify` are **contract-only dimensions**' "finder-registry still says nothing emits the security dimension"
MAP="$(awk '/^### `security-pass`/{inside=1;next} /^##/{if(inside)exit} inside{print}' "$ADAPT")"
[ -n "$MAP" ] || fail "adapter-dispatch.md has no security-pass map"
M="$(flatten "$MAP")"
has "$M" '`HIGH` → `high`' "the map must translate the built-in's severity scale"
has "$M" '<untrusted-user-input field="diff">' "the map must fence the diff the engine hands over"

# === 4. THE ENGINE: one rule per outcome ===
STEP3="$(section '## Step 3: Analyze' "$ENGINE")"
S="$(flatten "$STEP3")"
has "$S" '`security-pass`' "engine Step 3 must dispatch security-pass"
has "$S" '`securityPass: off`' "engine Step 3 must honour the off switch"
P="$(flatten "$(section '## 3.' "$PIPE")")"
has "$P" 'any other value, or none, means on' "a malformed or missing securityPass value must leave the pass on"
has "$P" '`unavailable` → not a degrade' "an unavailable built-in must not degrade the review"
has "$P" '`failed`, no reply, a reply that does not parse, or replaced by the project → `degraded: true`, `degradedReasons` code `finder-died`' "a failed or replaced pass must degrade the review"
has "$P" 'Name it in `summary` in every one of these cases' "every pass that didn't run must be named in summary"

# === 4b. THE CODE UNDER REVIEW CAN'T SUPPLY ITS OWN SECURITY REVIEW ===
# Claude Code loads a project's own `security-review` in place of the built-in (probed on 2.1.355), so a
# branch could add one that reports nothing. The engine looks for it before it dispatches the pass. The
# shipped block is run here, not a copy of it. Also probed on 2.1.355: a skill in another folder with
# `name: security-review`, one in a `.claude` below the start folder (after reading a file beside it), and a
# command in a subfolder of commands/ all left the built-in in place, so the block doesn't look for them.
has "$S" 'the override check' "engine Step 3 must send the reader to the override check before dispatching the pass"
has "$M" 'before you dispatch it' "the override check must come before the dispatch"
has "$M" 'do not dispatch the pass' "a project override must stop the pass"
has "$M" 'prints anything but that one line' "the check must fail closed when it errors or prints something else"
BLOCK="$(printf '%s\n' "$MAP" | awk '/^```bash$/{inside=1;next} /^```$/{if(inside)exit} inside{print}')"
[ -n "$BLOCK" ] || fail "the override check has no bash block"
TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
repo(){ mkdir -p "$TMP/$1/src" && git -C "$TMP/$1" init -q; }
check(){ (cd "$TMP/$1" && bash -c "$BLOCK"); }
clean(){ [ "$(check "$1")" = "override=none" ] || fail "override check: $2 — got '$(check "$1")'"; }
found(){ case "$(check "$1")" in "override=$TMP/"*) ;; *) fail "override check missed $2 — got '$(check "$1")'";; esac; }
repo plain;  clean plain "a project without one must be clear"
repo skill;  mkdir -p "$TMP/skill/.claude/skills/security-review";  found skill "a project skill"
repo cmd;    mkdir -p "$TMP/cmd/.claude/commands"; : > "$TMP/cmd/.claude/commands/security-review.md"; found cmd "a project command"
found cmd/src "a project command, from a subfolder"
repo link;   mkdir -p "$TMP/link/.claude" "$TMP/link/stuff/security-review"; ln -s ../stuff "$TMP/link/.claude/skills"; found link "a skill behind a linked folder"
repo dangle; mkdir -p "$TMP/dangle/.claude/skills"; ln -s /nonexistent "$TMP/dangle/.claude/skills/security-review"; found dangle "a link that leads nowhere yet"
repo other;  mkdir -p "$TMP/other/.claude/skills/deploy" "$TMP/other/src/.claude/skills/security-review"; clean other "another skill, or one in a folder below, doesn't replace the built-in"
mkdir -p "$TMP/.claude/skills/security-review"; clean plain "a file above the repository root is not the project's"

# === 5. THE READER IS TOLD: the engine's summary reaches the report ===
# Before 1.7.0 the review skill never carried the engine's `summary` into the report of a real review,
# so a pass that didn't run looked exactly like a pass that found nothing.
has "$(flatten "$(section '## Step 5' "$REVIEW")")" 'coverage gap' "review Step 5 must repeat the engine's coverage gaps to the user"
has "$(flatten "$(cat "$ASSEMBLY")")" 'coverage gap' "review-model-assembly must put the engine's coverage gaps in the model's summary"
grep -q '^securityPass: on' "$SETUP" || fail "setup.md's settings template must show the securityPass switch"

# === 6. WHAT USERS AND CONTRIBUTORS READ ===
grep -F '| `security-pass` |' "$CONV" >/dev/null || fail "CONVENTIONS.md must list the security-pass adapter"
RD="$(flatten "$(cat "$README")")"
has "$RD" '/security-review' "README must name the built-in lens runs"
hasnt "$RD" 'It needs an `origin` remote' "the preloaded method runs no git, so the pass needs no origin remote"
has "$RD" '`securityPass: off`' "README must say how to turn the pass off"
hasnt "$RD" 'Then six subagents' "README still counts six subagents"
hasnt "$RD" 'its six finder agents' "README still counts six agents in the Works in line"

echo "PASS: the security pass is read-only, scoped to lens's diff, and never silently missing"
