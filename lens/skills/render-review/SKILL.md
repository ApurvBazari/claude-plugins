---
name: render-review
description: Internal. Called by an orchestrator to render a review-findings object as HTML via walkthrough:render.
user-invocable: false
---

# Render Review — Pure HTML Render of a review-findings Object

You are invoked by an **orchestrator** (not a human). You take a review-findings object that has
ALREADY been computed (by `lens:engine`), render it to a self-contained interactive HTML review
document, and return the written path. You are **stateless and write-once**: the only file you create
is the caller's `outputPath`. You never write `review-state.json`, never create a task list, and never
re-run finders.

**Run `git rev-parse --absolute-git-dir --show-toplevel` on its own, with the Bash tool's `timeout` parameter at
10000 (never a `timeout` command, which macOS lacks), before any other git command, `git status` included.** It
prints two lines: the git folder, then the repository's root. When the current folder, by its real path, is a
folder named `.git` or inside one, or holds a line break, a tab or another character you can't see (it may show as
a code such as `&#13;`), or when the first line neither ends in `/.git` nor holds `/.git/`, and is the current
folder or a folder above it by its real path, or when git prints anything but two lines, fails or never answers,
run no other git command: you may be in a folder that is only laid out like a repository, and its settings can make
git run programs (the repository check, `../engine/references/pipeline.md` §1). The render itself goes on without
the diff panel.

## Your inputs (supplied in context by the caller)
- `findings` — the current `review-findings` object (required).
- `priorFindings` — a prior-run `review-findings` object (optional; enables reconcile).
- `diffRef` — a git ref/range to read for annotated diff hunks (optional).
- `spec` / `plan` / `adherence` — intent for the adherence matrix (optional).
- `outputPath` — the absolute path to write the HTML (required; create the dir if absent).
- `findings.emptyScope` — the discriminator for *nothing to review* (true means the caller's scope was
  empty; false/absent means an ordinary review). Full contract: `../engine/references/engine-api.md`.

## Step 1: Reconcile (compute-only, in memory)
If `findings.emptyScope` is true, return `noop: nothing to review` and write NO artifact.

If `priorFindings` is supplied, reconcile `findings` against it per `../review/references/reconcile.md`
**§ Orchestrator mode** — fingerprint by dimension + normalized claim + stable context, label each
finding `fixed | still-open | new | possibly-resolved`, and compute `delta {fixed,new,stillOpen}` +
`severityTrend`. Write NOTHING. If `priorFindings` is absent, skip — this is a clean first pass (no
iteration labels, no trend).

## Step 2: Assemble the review-model
Build the review-model per `../review/references/review-model-assembly.md`: narrative spine +
`adherence` (from the `adherence` block / `requirements`-dimension findings) + `findings[]` (each with
`iteration`, `status`, `location`, `claim`, `detail`, `suggestedFix`) + `files[].risk` + `diffHunks[]`
(read `diffRef` if supplied; omit the panel if unavailable, or if the repository check stopped git) + derived `verdict` (from
`recommendedEscalation`). Apply omit-empty; never stub.

## Step 3: Render
If `walkthrough` is installed, invoke `walkthrough:render` with the assembled model in context and the
caller's `outputPath`. Otherwise emit a markdown report per `../review/references/markdown-fallback.md`
to `outputPath` with a `.md` extension.

## Step 4: Return
You have exactly three returns, and a caller must be able to tell them apart:

- **Rendered** — confirm the artifact exists and is non-empty, then return
  `{ renderedPath: <path>, delta?, severityTrend? }` (or the line `wrote: <path>`).
- **Nothing to render** — the Step 1 empty-scope short-circuit returns the line `noop: nothing to review`,
  with no artifact. This is a **success**: the caller asked you to render an empty scope and there was
  nothing to draw.
- **Failed** — return `skipped: <one-line reason>` — never partial state, never an exception that blocks
  the caller.

`skipped:` is the **failure channel only**. Never return it for a healthy empty scope, and never return
`noop:` for a render that broke — a caller keying on `skipped:` treats it as a degrade, so conflating the
two makes an ordinary empty diff look like a failure and a real failure look like a no-op.

## Key Rules
- **Write-once.** The only file you create is `outputPath`. No `review-state.json`, no task list.
- **No recompute.** You render the findings you were given; you never re-run finders or re-judge.
- **Degrade, never block (R10).** Missing walkthrough → markdown fallback; missing diff → omit hunks;
  any failure → `skipped:`.
- **Three returns, one failure channel.** `wrote: <path>` (rendered) · `noop: nothing to review` (empty
  scope, no artifact, still a success) · `skipped: <reason>` (**failure, and nothing else**).
- **Reuse, don't fork.** Reconcile + assembly logic live in `../review/references/`; cite them, do not
  reimplement.
