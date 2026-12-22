# review-model assembly — `review-findings` JSON → walkthrough session-model

Build the review-model (a `session-model` with the optional review fields populated) from the engine's
**reconciled** `review-findings` object, then hand it to `walkthrough:render`. The target shape is
`walkthrough/skills/create/references/session-model.md` — its § "Review fields (lens)" block is the
contract this maps onto. Reuse the standard session-model fields for the narrative; populate the review
fields below. **Omit-empty, never stub** (the same discipline create uses): a field is set only when
there is real content for it.

## Narrative spine → `sections[]` + `timeline[]` + `decisions[]`
The spec→plan→impl story is told with the **standard** session-model fields (no review extensions):
- `title` / `summary` — the review's headline + a one-paragraph plain recap of what was reviewed. When the engine's
  `summary` names a coverage gap (a finder that died, a truncated diff, a security pass that didn't run), end the recap
  with it, whether or not `degraded` is set: a gap the reader can't see reads as a clean result.
- `typeTags` — e.g. `["review", "<change-type>"]`.
- `sections[]` — the document spine (the goal, what changed, the verdict rationale). Prose carries the
  narrative; `components[]` lists which catalog components each section hosts.
- `timeline[]` — the spec → plan → implementation arc (`{t, label, ref}`; `ref` → a section id).
- `decisions[]` — the design decisions surfaced from the intent record / plan (`{title, why, alternatives, tradeoffs[]}`).
- `nodes[]`/`edges[]` — only if a diagram genuinely helps; a review usually needs none.

These reuse the existing fields verbatim — do not rename them.

## `adherence` → `{ specItems[], planSteps[] }`
Feeds the adherence-panel. **Two source paths — state both:**

1. **In-session (lens's normal path).** lens runs the engine and the render in the **same context**, so the
   **spec-adherence** finder's `specItems[]` (`{label, state: met|partial|missing}`) and the
   **plan-adherence** finder's `planSteps[]` (`{label, state: followed|deviated}`) are available directly.
   Use them verbatim — they include the `met`/`followed` items, so the panel shows full coverage, not just gaps.

**Grouped when multi-spec (N>1).** When the intent record spanned **more than one spec/plan**, emit the
grouped `adherence` shape instead of the flat arrays:

```json
"adherence": {
  "groups": [
    { "source": "<spec/plan filename>", "kind": "spec",
      "items": [ { "label": "...", "state": "met|partial|missing" } ] },
    { "source": "<plan filename>", "kind": "plan",
      "items": [ { "label": "...", "state": "followed|deviated" } ] }
  ]
}
```

Build the groups by bucketing the merged `specItems[]`/`planSteps[]` on their `sourceSpec`/`sourcePlan`
provenance (one group per distinct source; `kind` is `spec` for `sourceSpec` buckets, `plan` for
`sourcePlan`). With a **single** spec/plan (N=1) **or** on the headless/contract-only path, emit the
existing **flat** `specItems[]`/`planSteps[]` (byte-identical to today). The renderer reads `groups[]` when
present, the flat arrays otherwise.

2. **Headless / contract-only (e.g. an orchestrator consuming the engine's `review-findings` JSON without the
   finders' side outputs).** The finders' `specItems[]`/`planSteps[]` are not in scope here, but the engine's
   return **may still carry a top-level `adherence: { specItems[], planSteps[] }` block** (the 1.4.0
   side-output). **Consume that block when present** — its items already carry `{label, state}` (and
   `sourceSpec`/`sourcePlan` when multi-source), so the panel shows full met/followed coverage exactly as the
   in-session path does; group by `sourceSpec`/`sourcePlan` per the N>1 rule above.

   **Only when the engine's `adherence` block is absent** (a **true fallback** — the contract carries just
   `findings[]`) do you **DERIVE** the adherence gaps from the `requirements`-dimension findings:
   - `requirements` + `label:"spec-gap"` → a `specItems[]` entry, `state` `partial` or `missing` (read the
     finding's claim/detail to pick which).
   - `requirements` + `label:"plan-deviation"` → a `planSteps[]` entry, `state: deviated`.
   - `requirements` + `label:"scope-creep"` → not an adherence item (it maps to a finding only — see below).

   In this degraded path the **met / followed** items are absent (the contract carries only gaps), so the
   panel lists only the unmet/deviated items. State this limitation in the rendered doc.

## `findings[]` → session-model `findings[]`
Each engine finding becomes one session-model `findings[]` entry. Map `dimension` + `label` → the
session-model `category` enum (`spec-gap|plan-deviation|bug|silent-failure|security|risk|test-gap|quality`):

| engine `dimension` | engine `label` | session-model `category` |
|---|---|---|
| `requirements` | `spec-gap` | `spec-gap` |
| `requirements` | `plan-deviation` | `plan-deviation` |
| `requirements` | `scope-creep` | `quality` |
| `correctness` | `bug` (or any) | `bug` |
| `silent-failure` | * | `silent-failure` |
| `security` | * | `security` |
| `risk` | * | `risk` |
| `test` | `test-gap` (or any) | `test-gap` |
| `types` | * | `quality` |
| `comment` | * | `quality` |
| `simplify` | * | `quality` |

Carry onto each entry:
- `id` — the engine's run-stable `F<n>` (unique within this one review document; cross-run matching uses the reconcile fingerprint, not the id).
- `severity` — verbatim (`critical|high|medium|low`; the engine never emits `info` — `info` is a
  render-only chip role, see the chip map below).
- `location` — `"<file>:<line>"` from the finding's `file`/`line` (omit if the finding has none).
- `claim`, `detail`, `suggestedFix` — verbatim from the finding (omit-empty per field).
- `status` — the reconcile **verification** status: `verified` (verifier confirmed) or `unverified-flagged`
  (verify errored mid-way, kept and flagged). This is the session-model `status` enum — distinct from the verifier's
  own per-vote `status` (that status only reports whether verification *ran cleanly* vs *errored*;
  refuted findings are dropped before assembly, so only these two values ever reach the model).
- `iteration` — the reconcile **fixed/open/new** label (`fixed|still-open|new`, plus `possibly-resolved`
  for a low-confidence match — reconcile's full label is `possibly-resolved — verify`; strip the ` — verify` suffix (the suffix is markdown-only) to get the bare enum value) → the session-model `iteration` field (rendered as the iteration chip).
  **Omit on a first review** (no prior state). The aggregate counts → the model's top-level
  `iterationDelta` (also omitted on a first review).

Each finding id → a `DET` sheet (`SURF[id]='sheet'`), per walkthrough's `render-contract.md` § Review-specific
assembly: `{kicker:"<severity> · <category>", heading:"<claim>", summary:"<detail>",
where:["<location>"], points:["Fix: <suggestedFix>", "Status: <verification-status>"], surface:"sheet"}`
(iteration is the structured `iteration` field/chip, not a sheet point).

## `files[].risk` → from risk-classify `files[]`
The **risk-classify** finder's `files[]` (`{path, change, risk, note?}`) populates the session-model
`files[]` with `risk` set (`auth|data|money|migration|concurrency|public-api|none`). `change` colors the
row; `risk` drives risk coloring in the file tree / cards. In the headless path, `files[]` may be absent —
omit the risk coloring then.

## `diffHunks[]` → annotated hunks
The annotated diff hunks (`{path, lines:[{k:"ctx|add|del", n, text, finding}]}`). Set each annotated
line's `finding` to the **owning finding id**, so the diff pin calls `openSurface('<finding-id>')` and
routes to that finding's sheet.

## `verdict` → DERIVED from `recommendedEscalation`
The engine's top-level `recommendedEscalation` (`minor|moderate|major|critical`) derives the hero verdict
chip:

| `recommendedEscalation` | `verdict` |
|---|---|
| `critical` | `block` |
| `major` | `block` |
| `moderate` | `fix` |
| `minor` (or none) | `ship` |

(`verdict` renders as the hero chip: `ship`=ok, `fix`=warn, `block`=danger — per session-model § review fields.)

## severity → chip role
For the findings cards/pins (the `.chip` status role on each finding):

| `severity` | chip role |
|---|---|
| `critical` | `danger` |
| `high` | `danger` |
| `medium` | `warn` |
| `low` | `info` |

`info` is a **render-only** chip role — it never appears as a finding `severity` in the engine contract;
it exists only here, as the chip styling for `low`.
