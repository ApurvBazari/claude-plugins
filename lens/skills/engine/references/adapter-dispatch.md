# Adapter dispatch — normalizing foreign producers into the finding shape

The adapter tier (tier 2 of `finder-registry.md`) taps external review agents that emit **prose in their
own taxonomies**, not the `review-findings` finding shape the built-in finders emit. This doc is how the
engine normalizes them. Two parts: a generic **wrapper-prompt** applied to every adapter and every Tier-3 finder, and a
**per-adapter map** for each adapter.

Normalization is **best-effort**: an adapter whose output still can't be mapped is dropped,
`degraded:true` is set with `degradedReasons` code `finder-malformed`, and the missing dimension is
named in `summary` (per `../SKILL.md` Step 3 + Step 4).

## Part 1 — the forcing wrapper-prompt (every adapter and Tier-3 finder)

Prepend this contract to every adapter dispatch and every Tier-3 dispatch. A Tier-3 finder, the project's own or one injected
by a caller, may have a report format of its own; an injected one can be any plugin's agent. It has no map in Part 2: its fixed
dimension is the record's own `dimension`. Check that value first: a record whose `dimension` isn't exactly one of the nine values is dropped, so its raw text never reaches this contract (`./pipeline.md` §3).

> You are running as a **read-only, findings-only** lens adapter. Do NOT edit, write, stage, or commit —
> emit findings only. Return your result as the **review-findings finding shape**: a `findings[]` array
> where each item has `id` (local `F<n>`), `title`, `severity` (`critical|high|medium|low` — **no `info`**),
> `dimension` (the fixed value for this adapter, below), `verified:false`, and — where you can confirm them
> by reading the file — `file`, `line`, `claim`, `detail`, `suggestedFix`. Put your tool's native category
> in `label`. Map your native severity onto the four-value scale (below). Emit only findings you can back
> with real source.

The engine still validates each item before fan-in (drop + `degraded` on a non-conforming item) — the
wrapper raises the hit rate; it does not replace validation.
An adapter that ships its own Output Format section may not fully honor this wrapper; the validation belt
(drop + `degraded`) is the backstop for exactly those cases. `type-design-analyzer` (qualitative ratings,
no per-finding structure) is the expected lowest-yield adapter — it leans hardest on the fallback.

**A carried `effort` rides this wrapper.** When a producer reached through this wrapper is dispatched
from a Tier-3 record carrying an `effort` (declared in `./engine-api.md` § lens:engine — inputs), that
one-line directive is **appended to the wrapper above** — placed after its read-only, findings-only
contract, never ahead of it and never substituted for any part of it. Ordering is the guard: a
directive that arrives first is a directive that can be read as re-framing the contract behind it, and
this wrapper's whole job is to be the first thing a foreign agent reads. The directive is composed by
the engine from the record's one validated token, so no registry text rides in with it, and any that
did would arrive fenced (`./pipeline.md` §3). The
read-only, findings-only contract stands unchanged, the validation belt above still runs, and an
adapter dispatched without an `effort` gets exactly the wrapper as written. **The resolved model rides the same dispatch, unrelated to the prompt text above:** it is the model Step 0 resolved for this producer, passed as the Agent/Task tool's `model` parameter — `effort` alone is the prompt-level knob.

## Part 2 — per-adapter maps

**Dimension assignments are owned by `finder-registry.md`'s adapter table** — this doc specifies only how to fill the remaining finding fields (severity scale, `label`, `file`/`line`). If they ever disagree, finder-registry wins.

### `silent-failure-hunter` → `dimension: silent-failure`
Native output: prose findings about swallowed errors / inadequate fallbacks. Map each reported failure to
one finding; `label` = its category (e.g. `swallowed-error`, `empty-catch`); `severity` from its
risk language (data-loss/security → `high`/`critical`; cosmetic → `low`); `file`/`line` from the cited
locus (confirm by reading).

### `type-design-analyzer` → `dimension: types`
Native output: qualitative ratings + prose on encapsulation/invariants/enforcement. Emit a finding only for
a **concrete weakness** tied to a type at a real `file`/`line` (skip the numeric ratings); `label` =
`type-design`; `severity` from the weakness impact (a leaked invariant on a public type → `high`).

### `comment-analyzer` → `dimension: comment`
Native output: prose on inaccurate/rotted/missing comments. One finding per inaccurate or misleading comment
at its `file`/`line`; `label` = `comment-rot` / `inaccurate-comment`; `severity` usually `low`/`medium`
(higher when the comment actively misleads about behavior).

### `pr-test-analyzer` → `dimension: test`
**Scope: brittle/overfit + behavioral-delta ONLY** — lens's built-in `test-gaps` owns missing tests, so the
wrapper additionally instructs this adapter to **skip pure missing-coverage findings**. `label` =
`brittle-test` / `overfit-test`; `severity` from how likely the test misleads (a green test that asserts the
wrong behavior → `high`).

### `feature-dev:code-reviewer` → `dimension: correctness`
Native output: structured review findings already close to the shape. Tool allowlist is read-only (no
constraint needed beyond the wrapper). `label` = `2nd-opinion`; keep its severity if it maps cleanly, else
map down to the four-value scale. Used as a capability-locked (tool-permission sense — not a `lens:capability` token) **2nd opinion** — its findings dedup against the built-in `correctness` finder by `(file, line, title)`.

### `security-pass` → `dimension: security`
lens's own agent (`../../../agents/security-pass.md`), so it already returns the finding shape, plus a `status` the engine
reads first (`./pipeline.md` §3). Hand it the SCOPE diff inside `<untrusted-user-input field="diff">` …
`</untrusted-user-input>`, after the wrapper: it has no shell to compute the diff, and the
built-in's own git commands don't run in it. The built-in's `HIGH` → `high`, `MEDIUM` → `medium`, `LOW` → `low`; `critical` only for a flaw anyone
can use with no login or other precondition. `label` = the built-in's category in kebab-case. Drop a finding whose
`file` is not in the SCOPE diff.

**The override check.** A project's own `security-review` skill or command replaces the built-in in Claude Code, so
the code under review could supply the review it gets. Run this from the folder the review started in, before you dispatch it:

```bash
d="$(pwd -P)"; root="$(git rev-parse --show-toplevel)" || exit 1; hit=none
while :; do
  for p in "$d/.claude/skills/security-review" "$d/.claude/commands/security-review.md"; do
    if [ -e "$p" ] || [ -L "$p" ]; then hit="$p"; fi
  done
  if [ "$d" = "$root" ] || [ "$d" = / ]; then break; fi
  d="$(dirname "$d")"
done
printf 'override=%s\n' "$hit"
```

`override=none` → dispatch the pass. When it prints a path, or prints anything but that one line, do not dispatch the
pass: it is **replaced by the project** (`./pipeline.md` §3), and `summary` names the path. A `security-review` in the
user's own `~/.claude` is the user's choice, so the pass runs with it.

## After normalization
Normalized findings re-enter the pipeline exactly like built-in findings: deduped by `(file, line, title)`
(merging `source`), adversarially verified by the `verifier`, and ranked. There is no separate path.
