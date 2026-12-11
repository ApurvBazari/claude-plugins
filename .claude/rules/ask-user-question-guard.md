---
paths:
  - "toolwright/**"
  - "notify/**"
  - "handoff/**"
  - "walkthrough/**"
---

# AskUserQuestion Single-Option Guard

> **Shipped copies.** Installed plugins never receive this repo-root file, so the plugins that use the rule carry their own copy: `toolwright/references/ask-user-question-guard.md` and `walkthrough/references/ask-user-question-guard.md`. Skills cite those copies. Each copy is worded for its plugin and may leave out sections it doesn't need, but the **decision tree must stay identical**: when you change it here, change it in both copies in the same commit.

When a `multiSelect: true` call to `AskUserQuestion` has only **one** candidate in its `options` list, the tool call fails with `Invalid tool parameters` — the schema requires `options.minItems: 2`. Wizards that build option lists dynamically (from detection scripts, wizard state, or caller extras) MUST guard against this case before invoking the tool.

## Root cause

Verified across 4 release-gate reproductions (2026-04-17 findings B3, B9, F1 in init ×3 and update ×1): any multiSelect where the candidate list collapses to a single entry hits the schema violation on first try. Callers then fall back to sequential single-select calls — content preserved but the batched-approval contract (M2 sweep) is broken.

## Decision tree

```
options = build_dynamic_options(...)

if len(options) == 0:
  ┗ SKIP the question entirely — nothing to ask.

elif len(options) == 1:
  ├─ standalone question (asked in its own call)
  │    → convert to single-select yes/no:
  │       AskUserQuestion({
  │         question: "Configure <the-only-candidate>?",
  │         multiSelect: false,
  │         options: [
  │           { label: "Yes (Recommended)", description: "<signal>" },
  │           { label: "No",                 description: "Skip this" }
  │         ]
  │       })
  │
  └─ batched multi-group approval (e.g., a toolwright setup call that asks up to four questions at once)
       → pad that group with an explicit None option:
          options = [
            { label: <the-only-candidate>, description: "..." },
            { label: "None / Skip",
              description: "Do not include anything from this group" }
          ]
          keep multiSelect: true; keep the single-call envelope

elif len(options) >= 2:
  ┗ pass through — no guard needed.
```

## When to use which branch

| Caller shape | Shape today | After guard |
|---|---|---|
| Standalone single-step question | multiSelect with dynamic list | single-select yes/no |
| Batched multi-group approval (several questions in one call) | single AskUserQuestion with per-group multi-selects | same envelope; affected group padded |

The **padded-None** branch preserves the single-call contract that a batched caller depends on (one AskUserQuestion, one user interaction, multiple approvals). The **yes/no** branch is a better UX for one-off questions because "pick 1 of 1" is an awkward phrasing.

## Downstream semantics — `None / Skip` selection

When the user selects `None / Skip` in a padded group, callers MUST treat the selection as **empty-array-equivalent** for that group:
- Telemetry: record `status: "declined"` with `reason: "user-skipped-padded-group"`.
- Generated artifacts: do not reference the dropped candidate in CLAUDE.md / snapshots / meta.
- If the user selects both the real candidate AND `None / Skip` (allowed by the multiSelect form), treat as user error → prefer the real candidate (drop None) and surface a gentle note in the generation log.

## Anti-patterns

❌ **Blindly invoking AskUserQuestion without a length check:**

```
options = detect_lsp_signals()  # returns 1 candidate
AskUserQuestion(options: options, multiSelect: true)  # fails
```

❌ **Silent fallback to sequential single-selects** (breaks M2 batched-approval contract):

```
if len(options) == 1:
  # degrade to 3 separate AskUserQuestion calls — don't do this
```

❌ **Hardcoding extra "None" option always** (adds UX noise when len ≥ 2):

```
options = candidates + [{label: "None / Skip"}]  # append unconditionally
```

Only append `None / Skip` when `len(candidates) == 1` AND the caller is a batched approval.

## Canonical callers (must consult this rule)

- `toolwright/skills/setup/SKILL.md` — Step 5 (the gap questions) and Step 9 (edits, agents and plugins after the diff), asked as `toolwright/skills/setup/references/interview.md` gives them. Their option lists are fixed today; the guard applies when one comes to be built from data.
- `notify/skills/*` — any wizard-like step (audit on first use).

When adding a new skill that uses `AskUserQuestion` with dynamic options, reference this rule in a brief § Guard Usage note alongside the call.
