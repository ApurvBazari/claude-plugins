---
name: review
description: Check the current session's changes against the spec and plan they were meant to follow, verify each finding, and write a review document. Use when the user runs /lens:review or asks whether the work matches its spec or plan before it ships. Never edits your code; writes only the review document and its own files in .claude/lens/.
---

# Review — Intent-Grounded Review of the Current Session

You are invoked via `/lens:review [target]`. Run the engine, then render. You **never touch the
user's code**: never commit, edit, stage, or block — produce the artifact; the human decides. Your only
writes are lens's own files (see Key Rules).

**Run `git rev-parse --absolute-git-dir --show-toplevel` on its own, with the Bash tool's `timeout` parameter at
10000 (never a `timeout` command, which macOS lacks), before any other git command, `git status` included.** It
prints two lines: the git folder, then the repository's root. When the current folder, by its real path, is a
folder named `.git` or inside one, or holds a line break, a tab or another character you can't see (it may show as
a code such as `&#13;`), or when the first line neither ends in `/.git` nor holds `/.git/`, and is the current
folder or a folder above it by its real path, or when git prints anything but two lines, fails or never answers,
run no other git command: you may be in a folder that is only laid out like a repository, and its settings can make
git run programs (the repository check, `../engine/references/pipeline.md` §1). Go on to the engine either way: it
returns an empty scope then.

## Step 0: Create the task list (standalone only)
Create the in-session progress task list per `references/task-tracking.md` — one `TaskCreate` per stage,
all `status:"pending"`: `scope`, `intent`, `analyze`, `verify`, `reconcile`, `render`, `report`, plus
`setup` **only** when `.claude/lens/settings.md` is absent. Keep each returned `taskId`. As the pipeline
runs, mark each **review-owned** task (`setup`, `reconcile`, `render`, `report`) `in_progress` when its
step begins and `completed` when it ends; the four **engine-owned** tasks (`scope`, `intent`, `analyze`,
`verify`) are transitioned by the engine via the `taskIds` you hand it in Step 2.

## Step 1: First-run setup (guard)
If `.claude/lens/settings.md` is absent, mark the `setup` task `in_progress`, run `references/setup.md`: ask
via AskUserQuestion (1) gitignore the `.claude/lens/` dir? (offer "artifacts only — track the registry" so
teams can share finders) and (2) the default output path; persist to `settings.md`, then mark `setup`
`completed`. On later runs, just read settings (no `setup` task exists — see Step 0).

## Step 2: Run the engine
Invoke `lens:engine` (Skill tool), passing the target + the project finders registered in settings +
`taskIds = { scope, intent, analyze, verify }` so the engine transitions those four stages as it runs. It
returns a `review-findings` object in context. The full engine input/return contract is declared in
`../engine/references/engine-api.md`.
**Empty scope (empty diff / no repo):** key the empty-scope branch on `result.emptyScope === true` — the
engine's discriminator — **not** on an empty `findings[]`. When `result.emptyScope` is true, mark the
review-owned `reconcile` and `render` tasks `deleted`, mark `report` `completed` with a one-line
"nothing to review", with the engine's `summary` when it gives one, and skip Steps 3–5 — there is nothing
to reconcile, render, or write. (The engine already marked `scope` `completed` and `intent`/`analyze`/`verify` `deleted`, so every stage is accounted
for once, with no double-transition and no stranded stage.)
**Clean review (real diff, zero findings):** when `result.emptyScope` is falsy but `findings[]` is empty, a
review *did* run and simply found nothing — **fall through to Steps 3–5** and render a normal ship /
no-findings artifact (verdict `ship`, adherence still shown). Do **not** take the empty-scope branch.

## Step 3: Reconcile (state-aware)
Read `.claude/lens/review-state.json` for this target (if present). Match each engine finding to a prior
one by **fingerprint** per `references/reconcile.md` (dimension + normalized claim + nearest *stable*
context — never the raw line number); label **fixed / still-open / new** and flag low-confidence
matches *"possibly-resolved — verify"*. **Compute** the severity trend and the updated state map **in
memory** here — the write-back to `review-state.json` is deferred to Step 5 (after a successful render). (v1.1 `acknowledged`/won't-fix carry-forward is **not yet wired** — no input path in v1.)

## Step 4: Render (lens-render)
Build the review-model from the **reconciled** findings per `references/review-model-assembly.md`
(narrative + `adherence` from `requirements` findings + `findings[]` each with its `iteration` field (fixed/open/new → iteration chip) + the `iterationDelta` +
severity trend + `files[].risk` + `diffHunks[]` + derived `verdict`). If `walkthrough` is installed,
invoke `walkthrough:render` with the model in context and output path
`<configured-path>/<YYYY-MM-DD-HHMM>-<slug>.html` (default `.claude/lens/`). Otherwise emit a markdown
report per `references/markdown-fallback.md`.

## Step 5: Write state, then report
**Confirm the render succeeded first (per-path success check).** Before writing any state, verify Step 4
actually produced an artifact, keyed on which path ran:
- **walkthrough path** → confirm `walkthrough:render` **returned a written path** (a non-empty path string,
  and the file it names exists).
- **markdown path** → confirm the markdown file **exists and is non-empty** (per
  `references/markdown-fallback.md` § Render failure).

**Write-back (after a confirmed-successful render only).** Once the per-path check passes, write the state
map computed in Step 3 back to `.claude/lens/review-state.json` — the single state write — then mark the
`report` task `completed`. On a **render failure → skip the state write** (the existing guard) so the state
never advances without an artifact (no stale `fixed` labels next run); tell the user the render failed and
do **not** write `review-state.json`. **Leave NO task non-terminal on this failure path** (per
`references/task-tracking.md` — the status enum is `pending`/`in_progress`/`completed`/`deleted`, there is
**no `failed`** status, and no task may be left `in_progress`): mark the `render` task `deleted` (it ran but
produced no artifact, so it does not "complete") and mark the `report` task `completed` (telling the user
the render failed **is** the report). Then (on success) tell the user the path + the one-line `verdict` +
the iteration delta (e.g. "2 fixed · 1 new"), and any coverage gap the engine's `summary` names (e.g. "security pass
didn't run: turned off in settings"); offer to open (never auto-open).

## Key Rules
- **Never touches the user's code.** Never commit, edit, stage, or block. lens writes only its own files: `.claude/lens/settings.md` (first-run setup), `.gitignore` entries for `.claude/lens/` only when the user accepts that setup offer, the rendered review document, and `.claude/lens/review-state.json`.
- **Engine owns judgment; review owns rendering + state.** Keep the boundary clean — this skill adds no findings, the engine holds no state.
- **State-aware.** Re-running reconciles vs `review-state.json` (fixed/open/new); never re-flag a finding as new just because lines moved.
- **walkthrough optional.** Markdown fallback when absent (announce the degrade).
- **In-session task list (standalone only).** `/lens:review` surfaces progress via a `TaskCreate` list per `references/task-tracking.md`. Subjects are display-only; finder subagents are task-blind.
