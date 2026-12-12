# Changelog

## 1.7.1 — 2026-12-12

### Changed
- **Citations that gave a path to nothing now give the file's real path.** `CONVENTIONS.md` and the skill pages named some files by a path that pointed at nothing from where it was written (`components/index.md`, `references/design-system.md`, `create/SKILL.md` and others). Each of those now gives the path from the file that holds it: `skills/create/references/components/index.md` in `CONVENTIONS.md`, `../create/references/components/index.md` in the update skill, `../../document/references/adapters/system.md` in self-check row 27. Most files named without a folder are still named that way. `gather-subject.md` names the subject's manifests as `<plugin>/.claude-plugin/plugin.json` and `<repo>/.claude-plugin/marketplace.json`, since they belong to the plugin or repository being documented, not to walkthrough. Two sentences, one in `CONVENTIONS.md` and one in `reconstruct-and-merge.md`, were reworded to fit the longer paths; otherwise the text around each citation is unchanged. `CONVENTIONS.md` and the update skill also say where a page keeps its detail data: in the `#wt-data` island since 1.3.1, and in an inline `const DET=` store on older pages.
- **The two legacy test fixtures, `legacy-archmap.html` and `legacy-depgraph.html`, now have the layout a real 1.5.0 page has.** Each holds the old `.archmap` or `.depgraph` markup, with the detail store in the `#wt-data` island. Before, they kept the inline `const SURF=` store that ended with 1.3.0, so they were not what `update` meets on a 1.5.0 page. Two new `test_doc_contracts.sh` checks hold the fixtures and the notify example below.
- **The listing icon and its SVG source moved into the plugin's manifest folder, where Anthropic's plugin directory asks for them.** The manifest's `icon` field points at the new place. The plugin never reads the icon, so nothing it does changed.

### Fixed
- **The notify example in `document`'s subject model describes notify's cooldown.** Part B of `subject-model.md` still described `minDurationSeconds` as a filter that held back fast responses, as notify's docs described it before 2.0.2. It now describes the cooldown notify runs: any notification that fires starts the window, stop and subagentStop notifications inside it are held back, and a permission or input notification is never held back itself. The tagline is notify's manifest description, word for word, as the plugin adapter says it should be.

## 1.7.0 — 2026-10-31

### Changed
- **Pages load nothing from the network.** The Google Fonts `@import` is gone from the page scaffold. Headings, body text and code now use system font stacks (`--serif`, `--sans`, `--mono` in the `:root` block), so a page makes no request when it opens and no reader's IP address goes to a font service. Self-check row 1 now asserts that the page has no external resource at all, and `update` drops a legacy Google Fonts `@import` when it rewrites an older page.
- **Tighter triggers.** `create` no longer fires on "walk me through it / this / that", which caught ordinary requests to explain code; it still fires on "walk me through what we did", "create a walkthrough", "visualize this session" and "make a session recap", and its description says a plain explanation belongs in chat. `document`'s description is shorter and fires on an explicit request for a page. The internal `render` skill and the two agents have shorter descriptions, which trims what every session loads.
- **README.** It opens with what the plugin reads, writes, runs and sends, where it works (Claude Code, Cowork, claude.ai chat), and an install line for the plugin directory as well as this marketplace. Every link is absolute, so it works on the directory's listing page.
- Description shortened to under 120 characters, as the repo's manifest rule requires.

### Added
- **Listing icon and display name.** A 512 px PNG icon for Anthropic's plugin directory, drawn from what walkthrough does (its SVG source sits beside it in the assets folder), and the display name "Walkthrough".
- `references/ask-user-question-guard.md`: the AskUserQuestion two-option rule now ships with the plugin. `create` and `update` cited the repository's `.claude/rules/` copy, which an installed plugin doesn't have.
- A `LICENSE` file in the plugin folder, and `homepage`, `documentationUrl`, `supportUrl`, `privacyPolicyUrl` and `author.url` in `plugin.json`.

## 1.6.0 — 2026-10-09

### Added
- **System map.** One renderer for anything with parts and connections: boxes that nest to any depth, labelled directed wires, sync and async flow, cycles between components, and change marks. A producer writes the graph into the page as plain HTML (nested boxes and a list of connections); a layout engine in the page places the boxes and draws the wires, and a reader opens or closes a boundary in place. With JavaScript off, or if the engine fails, the boxes and the list are still there. Recipe: `components/system-map.md`.
- **A layout engine that ships as a file** (`skills/create/references/system-map-engine.js`). A page with a system map carries it in its own fourth script block. One shell command inserts it; where that command cannot be used, the model types it; the message after writing says which path ran. The engine checks its own result and falls back to the plain view on any fault; when it gives up on a map, it leaves one line in the browser console saying why (it starts `walkthrough system-map engine: fell back to the plain view:`). It lays a map out twice when wires cross and keeps the version with fewer crossings. Limits, enforced by a belt: 28 KB, no line over 200 characters, ASCII only.
- **Model.** `nodes[]` gain `parent` (nesting), `sub`, `open` and the kinds `service`, `store`, `queue`, `external`. `edges[]` gain `flow` (`sync` or `async`) and `where[]`. Both gain `change` (`added`, `modified`, `deleted`) and `inferred`. Optional `graphs[]` hold named graphs, placed in a section with `graph:<id>`; `compareTo` names the before-graph of a change. Top-level `nodes[]` and `edges[]` work as before, so existing callers need no change.
- **Mapping a codebase.** `/walkthrough:document` can read a codebase and draw its system map. Two read-only agents do the reading: `system-analyzer` makes claims with evidence and `system-verifier` tries to refute them, under one rules file (`references/system-reading.md`). No evidence, no box; stated versus inferred; a fixed reading budget with the gaps listed; names only, with the agents and the skill told never to open, search or cite `.env`, key and credential files, or anything outside the folder being read (an instruction, checked again by the verifier and the self-check); containers by default and components on request; a library becomes a package map; manifests beat prose. Where agents cannot be dispatched the skill does both passes itself and says so.
- Self-check rows 24 to 27 (the plain view is the whole graph, the engine block, change marks, evidence on a code-read map), a `structure-change` concept type, and three belts: the engine's layout rules over every open and closed state of eight fixture graphs, the insert command run exactly as documented, and a golden page built from the real scaffold.

### Changed
- `nonlinear-system` and `module-dependency` now render as a system map. A cycle between components stays a system map; guards and transitions between states still route to the state diagram.
- A module dependency graph now needs JavaScript for its wires. Without it the page shows the boxes and the list of imports.
- `update` reads a system map back exactly, and turns an architecture map or a dependency graph on an older page into a system map.
- `/walkthrough:document <repository root>` now reads the code with two agents and produces a system-map page when the repository has a build or deploy manifest and is neither a plugin nor the marketplace. Before, it rendered the README. This happens without asking for a map. If the reading finds nothing to map, it falls back to rendering the README and says why.
- `render` now returns a second line to its caller when the page has a system map: the `System map engine: …` line, after the written path. A caller that parses the return value sees one more line.
- `document` no longer puts this repository's wordmark (`claude-plugins`) on another project's page. A mapped codebase's page carries its own name: its title is `<repository name> — system map` and its nav logo is `◆ <repository name>`.
- For `/walkthrough:document`, the output path is now the last argument, and only when it ends in `.html`. Everything else after the subject is read as a request for what to draw. Before, any second argument was the output path.
- The plugin now ships two agents and one browser script alongside its skills. It still has no hooks and no shell scripts.

### Removed
- The architecture map and the dependency graph recipes. Their CSS stays in the system map's stylesheet as a back-compat block for old markup; new pages use the system map.

## 1.5.0 — 2026-09-19

### Added
- **Provenance footer in every generated document.** A walkthrough is a self-contained HTML file meant to be shared, but it carried no mark of what produced it. Generated documents now end with a quiet mono footer — `generated by walkthrough`, linking to the marketplace repo. It is emitted verbatim by all four render paths (`page-scaffold.md` is the single source they each copy), styled from existing theme tokens so light and dark are both covered, and placed outside `<main>` so the IntersectionObserver reveal can never hide it. It carries no tracking parameters and no session data.
- `document`'s chrome-rebrand rule and `update`'s reconstruction mapping now both name the footer explicitly — the rebrand retains it as provenance rather than stripping it as session branding, and reconstruction recovers it into no model field.
- **The detail-pane close control is keyboard-operable.** It was a `span` with an `onclick` and no role, tabindex or label, which failed the plugin's own self-check row 23 in every document it produced; it now carries `role="button"`, `tabindex="0"` and an `aria-label`.

## 1.4.2 — 2026-09-15

### Changed
- **Plugin-root `CLAUDE.md` renamed to `CONVENTIONS.md`.** Claude Code never loads a `CLAUDE.md` at a plugin root as project context, so the file was inert weight in the shipped payload and `claude plugin validate --strict` flagged it on every plugin. The content is unchanged — it is the internal conventions doc for developing this plugin — it just no longer claims a filename the runtime reserves for project context. `walkthrough` now passes `claude plugin validate --strict` clean.

## 1.4.1 — 2026-09-15

### Fixed
- **self-check row 20 no longer sends installed users to a belt that does not ship.** The row ended "run it before offering the file", where *it* was `tests/walkthrough/test_validate_artifact.sh` — a repo-internal belt. The marketplace ships this plugin as a git-subdir of `walkthrough/` alone, so `tests/` never reaches an installed copy, and the last gate before write pointed at a file the user does not have. The row's requirement is unchanged (an executed `node --check` on each script plus a `JSON.parse` of the `#wt-data` island); only the belt reference is demoted to a parenthetical marked repo-internal.

## 1.4.0 — 2026-07-18

### Changed
- **Single-sourced the render pipeline.** `create`, `update`, `document`, and the plugin `CLAUDE.md` now defer to `render/references/render-contract.md` for the shared render behavior instead of restating it, closing the drift surface between the four render-pipeline callers.
- **Collapsed duplicate concept-routing rows.** `concept-coverage.md` is now the single routing table; the parallel concept-routing rows that had drifted alongside it are gone.
- **Dropped the `concepts[]` ledger + N/M/F/K coverage line.** The anti-force-fit invariant is re-anchored at selection time (`select` stage) instead of being tracked through a standing per-model ledger and summary line.
- **Single-sourced base CSS in `page-scaffold.md`.** `design-system.md`'s re-embedded copy of the base CSS is dropped (it now defers to `page-scaffold.md` as the base-CSS home); `seed.html`'s copy is reconciled against that single source and reframed as a standalone demo snapshot (kept as a rendered example, no longer cited as a base-CSS source).
- Fixed the `CLAUDE.md` gate-skill-count qualifier.

### Added
- **W9 keyboard operability.** Every `role="button"` interactive now activates on Enter/Space, not pointer-only.
- A new `test_doc_contracts.sh` guard.

## 1.3.1 — 2026-07-06

### Fixed
- **Failure architecture (W1/W2):** author-variable detail data moves to an inert `<script type="application/json" id="wt-data">` island (parsed at runtime); every executable `<script>` is now fixed boilerplate that can't `SyntaxError` from authoring. Section visibility is gated on an `html.js` class the script adds first, with a 2.5s failsafe reveal — a data typo, a handler bug, or JS being off can no longer blank the document. Escaping is now by construction (`JSON.stringify`), validated by `node --check` in the belt.
- **W3** card details call `openSurface` (not the `openCard` router-bypass). **W4** docs no longer claim sheet-kind details live in `DET` (they are pre-rendered `{{SHEETS}}` dialogs). **W5** `update`/`document` honor the persisted output base. **W7** removed the non-existent `--space-*` token reference; clarified the repo-local ask-guard reference; documented the `typeTags`→hero-chip recipe.
- `update` reconstructs the new JSON-island layout and still upgrades structured (1.1.0–1.3.0) and flat (pre-1.1.0) documents.

## 1.3.0 — 2026-07-03

### Added
- **Layered, cycle-aware ERD.** The schema/data-model renderer now places entities in dependency-depth bands (referenced on top, junctions at the bottom), anchors each relationship on its FK field row (`→ Target.field · cardinality`), lists every edge in a relationship summary, and draws one connector on hover/focus. Handles cycles (mutual FKs → marked back-edge) and self-references (self-loop) via break-and-mark. Self-contained: no standing overlay, no resize/theme/print listeners.
- **Navigable relationship summary.** Each entity name in a `.rels` summary row is an `openSurface` target (the row itself no longer presents a misleading pointer), so the summary is pointer-navigable to its endpoints; activating an endpoint link needs a pointer (the `.e` spans carry no `tabindex`/`role`), while the always-visible summary text stays the print / no-hover reading channel. Summary→entity star links only — never entity→entity — so the `openSurface` graph stays acyclic (#14).

### Changed
- self-check #18 carves out the ERD (data-model cycles are rendered, not routed to a state diagram).
- `.erd` (flat) retained as a back-compat alias for pre-1.3.0 docs.

## 1.2.1 — 2026-06-21

### Fixed
- fix: the structural self-check now asserts the assembled `<script>` parses as valid JS — every `DET`/`SURF`
  string value (`k`, `h`, `summary`, `points[]`, `where[]`, `code[]`) must escape embedded `"`/`\` (self-check
  assertion #20). An unescaped double-quote in a detail `summary` ended the JS string early; the resulting
  `SyntaxError` aborted the **entire** inline script, leaving every handler (`openSurface`, theme, tabs)
  undefined — so clicking any diagram/flow block did nothing. `page-scaffold.md` (the `details{}` → `DET`
  transform) now mandates JSON-style escaping of every emitted string value. Instruction-only hardening; no
  change to the output format.

## 1.2.0 — 2026-06-20

### Concept-coverage layer
- feat: `concept-coverage.md` — an auditable map of every concept-type the walkthrough can explain,
  routing each to its renderer (or a logged bespoke). Answers "what can we explain, and what's missing?"
  from one file.
- feat: `concepts[]` ledger on the session model — each concept a doc explains + how it renders.
- feat: the diagram-fidelity check is generalized into a universal **concept-fidelity gate** with an
  anti-force-fit invariant (a concept is never rendered by a component not registered for its type).
- feat: `completeness.md` gains a mechanical concept-coverage assertion + a coverage-note summary line.

### Five new renderers (concept map ships at zero uncovered rows)
- feat: **decision tree** (`branching-logic`) — labeled yes/no/condition edges, a tree, no cycles.
- feat: **ERD / schema** (`data-model`) — entity cards + cardinality connector chips.
- feat: **recursive tree** (`hierarchy`) — indented collapsible tree for deep parent→child structures.
- feat: **layer stack** (`layering`) — ordered vertical bands (tech / protocol / middleware stacks).
- feat: **cause→effect hypothesis ladder** (`causal-chain`) — debugging traces (symptom → ruled in/out → fix).
- New group files: `components/data.md`, `components/reasoning.md`. `update` reconstructs all five + the ledger.

All additive and inert-by-omission — sessions that don't need the new concepts render exactly as before.

## 1.1.0 — 2026-06-19

First marketplace release after 1.0.0 — consolidates the detail-surfaces, lens review-render layer, Cowork support, and grouped-adherence work. (These landed as internal 1.2.0–1.4.0 increments on the integration branch and were never published; folded into a single public minor bump.)

### Grouped adherence
- feat: the review adherence-panel (`components/review.md`) renders one sub-section per source spec/plan when the model carries `adherence.groups[]` (`{ source, kind, items[] }`), so multi-spec lens reviews show per-spec coverage at a glance. Falls back to the flat two-column layout when only `specItems[]`/`planSteps[]` are given. Populated by lens ≥ 1.1.0.

### Cowork-first-class
- `create` now resolves its output directory on first run: in a non-git folder (the Cowork knowledge-work case) it asks whether to write to a visible `walkthroughs/` folder or the hidden `.claude/walkthrough/`, and remembers the choice in `<base>/settings.md`. Git repositories are unaffected — they keep writing to `.claude/walkthrough/` with no new prompt.
- Documented Cowork compatibility: walkthrough is a pure-skill plugin (no hooks, no scripts), so it installs and runs in Claude Cowork and emits the same portable HTML deliverable. Added `cowork` / `claude-cowork` keywords and a "Works in Cowork" README section.
- No change to `update` / `document` (the location prompt is create-only) and no change to the synthesis model.

### Review render layer (for lens)
- feat: internal `render` skill (render a supplied model → HTML; reused by the lens plugin)
- feat: `components/review.md` — annotated-diff, findings-list, adherence-panel
- feat: optional review fields on session-model (`verdict`, `adherence`, `findings`, `diffHunks`) + `files[].risk` coloring
- fix: repoint render's session-model.md reference to ../create/references (broken cross-skill path).
- feat: review session-model gains optional `iteration` + `iterationDelta`; findings-list renders an iteration chip + delta subhead (populated only by lens).

### Detail surfaces
- Replaced the unstructured detail-panel blob (`DET{k,h,b}`) with a structured detail schema — `{kicker, heading, summary, where[], code[], points[], related[], surface?, components[]}` — rendered by a shared `renderSurface`.
- Added a centered native `<dialog>` **sheet** surface (~900px, token `::backdrop`, internal scroll) for rich details that host full catalog components, alongside the existing lightweight glance **pane**.
- Hybrid routing via `openSurface` + a `SURF` kind map: an explicit `surface` override wins, else the kind is inferred from content (hosted components, a code block, or long text → sheet).
- Capped-depth (3) nesting through the browser top layer: sheets and a reusable right-edge `paneDialog` stack via `showModal()` (free focus-trap, top-down Escape, `::backdrop`), with replace-topmost beyond the cap and an acyclic reference-graph requirement.
- Per-surface id-suffixing keeps hosted-component ids globally unique; new self-check gates enforce routing, sheet presence, id-uniqueness, acyclicity, and depth ≤ 3.
- Back-compat: `openD`/`openCard` remain as aliases; `update` reconstructs the structured store and upgrades pre-feature documents (flat `DET`, no `SURF`) on re-render.
- Lands entirely in the shared `create/references/` visual layer, so `create`, `update`, and `document` all inherit it.

### Representation fidelity + completeness gates
- New first-class catalog diagrams — **state / transition** (cyclic + guarded transitions) and **sequence / swimlane** (timed multi-actor messages) — so the two most common "no catalog entry fits" cases no longer depend on the bespoke escape hatch firing.
- Diagram-fidelity gate in `select`: a `nodes[]`+`edges[]` graph with cycles / back-edges / self-loops / guard labels routes to a state diagram, and an ordered multi-actor message exchange to a sequence diagram, instead of being force-fit into a flow / architecture map (which silently drops the cycle, guards, and lanes). Backed by a new self-check row.
- Completeness critic now derives the salient-item checklist from the source *before* comparing it to the model (so dropped detail can't be reclassified as "intentionally omitted" by the same pass), checks detail **depth** not just presence, and treats every in-session `path:line` as non-droppable — enforced by a new self-check row that no in-session code anchor is silently dropped.
- `update` reconstructs the two new diagram types; all changes land in the shared visual layer, so `create`, `update`, and `document` inherit them.

## 1.0.0 — 2026-06-05
- First stable release. Commits to a stable skill set (`create` / `update` / `document`), house style, and component-authoring API; breaking changes from here bump the major version.
- Consolidates the previously unreleased 0.3.0 and 0.4.0 cycles (the `document` skill, interactive explorer + data-timeline components, the `.chip` primitive, CSS-counter section kickers, and the shared self-check + completeness pre-write gates) into the first marketplace-stable version. See the 0.3.0 / 0.4.0 entries below for details.

## 0.4.0 — 2026-06-05

### Visual layer
- Auto-number section kickers via a CSS counter on `.sec-label` — authors write only the label text; the rendered `01 —`, `02 —`, etc. are generated automatically.
- New `.chip` primitive with five semantic status roles (`ok`, `info`, `warn`, `danger`, `neutral`) for inline status badges inside any component.

### Navigation
- Deterministic nav-link generation from the synthesized section list — nav entries are derived directly from `sections[]`, eliminating hand-rolled duplication.

### Component catalog
- New catalog group `components/interactive.md` with two entries: an interactive explorer (selector-driven diagram + detail pane) and a data-driven step timeline.

### Pre-write gates (shared by all three skills)
- Shared structural self-check (`self-check.md`): verifies self-containment, token usage, ASCII-only CSS, nav↔id alignment, and DET key integrity before write.
- Shared completeness gate (`completeness.md`): a salient-item coverage critic runs after synthesis; a passive coverage note appears in the offer step.

### `create` skill
- Proliferation guard: when a same-subject/slug file already exists in `.claude/walkthrough/`, `create` now prompts with three options (update-in-place / new versioned file / overwrite) instead of silently appending `-2` / `-3` to the filename.
- New intent trigger: "walk me through it" (and "walk me through this/that") now triggers `create` alongside the existing "visualize this session" / "session recap" patterns.

### `update` skill
- Reconstruct stage strips a legacy `NN —` hard-coded kicker prefix when rebuilding section labels, ensuring compatibility with the new CSS counter.

## 0.3.0
- Add `/walkthrough:document` — render any **subject** (a plugin, the marketplace, or any path) as a
  self-contained interactive HTML document in the same house style. Reuses `create`'s visual layer
  (design-system, interactivity, page-scaffold, components) unchanged and brings a generic
  `subject-model` plus plugin/marketplace adapters. README + manifest are the canonical source.
  Powers the repo's GitHub Pages site.

## 0.2.0
- Restructure the component catalog: the 678-line `components.md` is split into a slim
  `components/index.md` (a name→recipe routing table, always read) plus five role-grouped recipe
  files (`diagrams`, `decisions`, `files-timeline`, `metrics`, `layout-prose`). The renderer reads
  the index always and loads only the group files for components it actually uses. Recipes are
  byte-identical; rendered output is unchanged.
- Remove the `collect-git-context.sh` helper and its smoke test — walkthrough is now script-free.
  Walkthroughs synthesize from the session transcript (plus direct file reads for real `path:line`
  citations), not repository state: git context was redundant with the conversation for the plugin's
  purpose (brainstorming, spec / ADR / tech-guideline walkthroughs) and went stale once work was
  committed. The nav kicker now draws on session metadata (date · type · scope) instead of branch/commit.
- Add `/walkthrough:update` — refresh an existing walkthrough HTML in place. Reconstructs the prior
  content from the chosen document (the embedded `DET` detail store is the high-fidelity source),
  folds in explicitly-named spec/source files, and overwrites the same file as one coherent
  document. Always confirms the target before overwriting; user- and intent-invokable; reuses
  `create`'s references unchanged for rendering. No new file, no backup, no update chrome.

## 0.1.0
- Initial release. `/walkthrough:create` renders the current session as a self-contained
  interactive HTML document in a fixed house style (dark + warm-light themes). On-demand;
  user- and intent-invokable. Output to `.claude/walkthrough/`.
