# walkthrough — Internal Conventions

Render an explorable, self-contained interactive HTML document — from one of **two input modes**: a *session* (`create` renders from scratch, `update` refreshes in place) or a *subject* (`document` renders a plugin, the marketplace, or any path). Three user-facing skills, one shared visual layer, one output artifact per run, no hooks. Closest existing plugin in shape is `handoff/` (skills + optional in-repo settings file, no scripts), but the heavy lifting lives in the skills' `references/`, which together form the renderer. Since 1.6.0 the plugin also ships one browser script (the system-map engine) and two read-only agents (for `document`'s code reading); see § The system map and § Code reading.

The visual layer (`create/references/`: `design-system.md`, `interactivity.md`, `page-scaffold.md`, `authoring-guide.md`, `components/`, `self-check.md`, `completeness.md`) is shared across all three user-facing skills. `update` and `document` reuse it unchanged and bring only what differs: `update` adds `reconstruct-and-merge.md`; `document` swaps the model — its own `subject-model.md` + `gather-subject.md` + `adapters/` replace `create`'s session model.

## Locked design dimensions

| Dimension | Choice | Reason |
|---|---|---|
| **Name / slash** | `walkthrough` → `/walkthrough:create [focus]` | One verb; the optional arg scopes synthesis to a focus |
| **Trigger** | User-invocable AND model-invocable (default frontmatter) | On-demand artifact; also auto-fires on "visualize this session" / "session recap" / "walk me through it" intent |
| **Output** | ONE self-contained interactive HTML file | Portable, archivable, openable anywhere with no plugin, server, or build step |
| **Design system** | ONE house style, tokens only | Consistent look across every walkthrough; no per-run theming drift |
| **Themes** | Dark + warm-light, in-document toggle | Two `:root` blocks; viewer picks per-view, no rebuild |
| **Component system** | Open — catalog is a floor, not a ceiling | Bespoke components composed from primitives when content fits no catalog entry |
| **Rendering** | Inline everything (CSS/JS/SVG); system font stacks; no external resource at all | Self-containment is the core promise — no CDN scripts, no `<img>`, no `<script src>` |
| **Storage** | `<base>/<ts>-<slug>.html`; `<base>` = `.claude/walkthrough/` in a git repo (gitignore prompt on first run) or a first-run-chosen `walkthroughs/` ∣ `.claude/walkthrough/` in a non-git folder | Git-repo behavior unchanged; non-git (Cowork) folders pick a visible-or-hidden base, remembered in `<base>/settings.md` |

## The 5-stage pipeline

The `create` skill runs a fixed model-before-markup pipeline. The model is fully synthesized before a
single tag is written. The first two stages (gather, synthesize) are create's own; the terminal stages
(**select → assemble → self-check → write**) are the shared render mechanics, described once in
`skills/render/references/render-contract.md` — create, update, document, and render all PERFORM them by
following that contract rather than restating them here.

```
┌──────────┐   ┌─────────────┐   ┌──────────┐   ┌────────────┐   ┌─────────┐
│  gather  │ → │ synthesize  │ → │  select  │ → │  assemble  │ → │  write  │
│          │   │             │   │          │   │            │   │         │
│ session  │   │ session     │   │ map model│   │ inline     │   │ to      │
│ + cited  │   │ model       │   │ → comps  │   │ scaffold + │   │ .claude/│
│ file     │   │ (sections,  │   │ (catalog │   │ tokens +   │   │ walk-   │
│ reads    │   │ nodes,edges,│   │ floor +  │   │ JS + comps │   │ through/│
│          │   │ decisions,  │   │ bespoke  │   │ + detail   │   │ + git-  │
│          │   │ files, …)   │   │ escape)  │   │ data)      │   │ ignore  │
└──────────┘   └─────────────┘   └──────────┘   └────────────┘   └─────────┘
   Step 2        Steps 3–4         Step 5          Step 6        Steps 7–11
```

1. **gather** — read any source file you intend to cite so `path:line` refs are real. The session transcript is the source of record; there is no repository scan.
2. **synthesize** — build the structured session model per `skills/create/references/session-model.md` (`title`, `summary`, `typeTags`, `sections[]`, `nodes[]`, `edges[]`, `decisions[]`, `files[]`, `timeline[]`, `metrics[]`, `openQuestions[]`, `details{}`) BEFORE any HTML.
3. **select → assemble → self-check → write** — the shared render stages, per
   `skills/render/references/render-contract.md` (the single source): map the model to components (catalog
   floor + bespoke escape), copy `skills/create/references/page-scaffold.md` verbatim and fill its slots (component
   CSS/JS, the `{{INTERACTIVITY_JS}}` bundle, the inert `{{DATA_JSON}}` island, deterministic
   `{{NAV_LINKS}}`), run the structural self-check, then write. `create` wraps them with its own output-base
   resolution, proliferation guard, first-run gitignore prompt, and open offer
   (`.claude/walkthrough/<YYYY-MM-DD-HHMM>-<slug>.html`, collision → `-2`, `-3`, …; never auto-open).

**v1.3.1** — the assembled page emits THREE script blocks: an inert `<script type="application/json" id="wt-data">` holding `{DET,SURF}` (parsed at runtime, never executed), then the interactivity and component `<script>` boilerplate. Author content never sits in executable JS. Sections are visible unless JS proves healthy (`html.js` gate + 2.5s failsafe). `update` probes all three historical layouts.

**v1.6.0** — a page that has a system map carries a FOURTH block, `<script id="wt-sysmap">`, holding the layout engine. It is assembled as one marker line and filled after write (`render-contract.md`, "insert the system-map engine"). It has its own block so that a fault in the engine cannot stop the other two scripts. A page with no system map still has exactly three.

## The update skill — reconstruct, merge, overwrite in place

`update` does not persist or re-read a session model; the existing HTML is the only prior record. It adds two stages in front of create's renderer:

```
┌─────────────┐   ┌────────┐   ┌──────────── reuses create stages ──────────────┐
│ reconstruct │ → │ merge  │ → │  select  →  assemble  →  write (IN PLACE)       │
│ model from  │   │ prior  │   │  (authoring-guide + components + scaffold)      │
│ rendered    │   │ + new  │   │                                                 │
│ HTML (DET)  │   │ named  │   │                                                 │
│             │   │ files  │   │                                                 │
└─────────────┘   └────────┘   └─────────────────────────────────────────────────┘
```

- **Target picker is the overwrite safety gate.** `update` always confirms which `.claude/walkthrough/*.html` to refresh (yes/no when one exists; a 2–4-option list, plus the tool's built-in "Other", otherwise), even when model-invoked. No silent-overwrite path. Picker option lists are fixed-length per `references/ask-user-question-guard.md`.
- **Reconstruct from HTML.** Part A of `skills/update/references/reconstruct-and-merge.md` maps rendered anchors back to the `session-model` schema; the `DET` store is the high-fidelity source for `details{}`, in the `#wt-data` island since 1.3.1, and an inline `const DET={…}` on older pages. That island holds detail data only: there is no model island and no sidecar — `create` is untouched.
- **Named files drive, conversation frames.** The command arguments are the changed spec/source files; no automatic git discovery. No args → `update` asks which files changed. The nav kicker is session metadata (date · type · scope), not git.
- **Merge into one coherent doc.** Part B: revise superseded content, merge overlaps, add new, keep `sections[].id` / `details{}` keys stable, then hand to create's renderer.
- **Overwrite in place, seamless.** Same filename, no new file, no backup, no update chrome. Repeated reconstruct→overwrite cycles can accumulate minor structural drift; the escape hatch is a fresh `create`.
- **Invocation is a deliberate deviation.** `update` keeps default (user + model) frontmatter even though it overwrites in place — diverging from the repo's "destructive → `disable-model-invocation`" convention (root `CLAUDE.md` § Skill Frontmatter Categories; `.claude/rules/skills-authoring.md` names `update` as a typical lock candidate). The always-on target picker (Step 1) is an unbypassable confirm gate that substitutes for the invocation lock, so model-invocation cannot cause a silent overwrite. Decided during brainstorming (2026-06-02).

## Design-system invariant + self-contained rules

These two invariants are non-negotiable — they are what make every walkthrough recognizably the same artifact and portable.

- **Tokens only.** Reproduce the signature patterns from `skills/create/references/design-system.md`. Never emit a raw hex value, raw font name, or raw spacing literal — go through the CSS custom properties. Both the dark and warm-light themes are expressed as `:root` token blocks; the toggle swaps token sets, not stylesheets.
- **Self-contained.** All CSS, JS, and SVG are inlined into the single HTML file. The page loads **no** external resource: no `@import`, no web font, no `<script src>`, no `<link rel=stylesheet>`, no `<img>`, no CDN libraries. Fonts are system stacks (`skills/create/references/design-system.md`). The file must render with no network at all.
- **Section kickers are auto-numbered.** A CSS counter on `.sec-label` increments automatically — authors write only the label text, never a hard-coded number.

## Pre-write gates

Two model-performed gates run before write: `self-check.md` (structure — self-contained, tokens, ASCII CSS, nav↔id, DET keys) runs in all four skills, including `render`'s own self-check stage; `completeness.md` (coverage — the salient-item critic after synthesis + the coverage note at the offer step) runs only in the three user-facing skills — `render` has no coverage gate.

## The open component system

The component catalog, indexed by `skills/create/references/components/index.md`, is a **floor, not a ceiling**.

- For content that maps cleanly to a catalog entry, use the catalog entry verbatim (CSS + HTML).
- For content that fits no catalog entry, **compose a bespoke component** following the recipe in `skills/create/references/authoring-guide.md`. Bespoke components are built from the same design-system primitives (tokens, type scale, spacing, the shared JS toggle/expand helpers) and must pass the authoring-guide "looks-native" checklist — they should be indistinguishable in style from catalog components.
- "Omit empty, never stub": a component is rendered only when the model has real content for it. No placeholder cards, no "N/A" rows.

The escape hatch keeps the catalog small without forcing odd sessions into ill-fitting components.

First-class catalog additions in v0.4.0:
- **`skills/create/references/components/interactive.md`** — two new components: interactive explorer (selector-driven diagram + detail pane) and data-driven step timeline.
- **`.chip` primitive** — five status roles: `ok`, `info`, `warn`, `danger`, `neutral`. Use inline within any component for status badges.

First-class additions in v1.1.0:
- **Detail surfaces** (see § Detail surfaces) — the click-to-open detail is now a structured schema rendered into two shells, a glance **pane** and a centered native `<dialog>` **sheet**, routed by `openSurface` with capped-depth (3) nesting via the browser top layer.

First-class additions in v1.1.0 (lens review layer): `skills/create/references/components/review.md` (annotated-diff, findings-list, adherence-panel) + optional review fields on session-model + files[].risk coloring — all populated only by lens.

First-class additions in v1.2.0 (concept-coverage layer):
- **`concept-coverage.md`** — the concept→renderer map + disambiguation rules; the auditable answer to
  "what can we explain?". The concept-fidelity gate classifies and routes each concept against this map at
  selection time — no persisted ledger.
- **Concept-fidelity gate** (`authoring-guide.md` § 1) — generalizes the diagram-fidelity check to every
  concept-type with an anti-force-fit invariant.
- **Five new renderers** — decision tree + recursive tree + layer stack (`skills/create/references/components/diagrams.md`),
  ERD (`skills/create/references/components/data.md`), causal hypothesis ladder (`skills/create/references/components/reasoning.md`).

**v1.3.0** — the ERD (`skills/create/references/components/data.md`) is rewritten as a dependency-layered, field-anchored, cycle-aware renderer; hover-connector JS lives in `interactivity.md`; layering algorithm in `authoring-guide.md` § 1.

**v1.6.0** — the **system map** (`skills/create/references/components/system-map.md`) replaces the architecture map and the dependency graph; the model gains nesting, kinds, flow, change marks and named graphs; `document` gains a code-reading adapter with two agents. See the next two sections.

## The system map

One renderer for a system: boxes that can nest, joined by labelled, directed wires.

- **The HTML is the data.** A producer writes nested boxes plus a connections list (`skills/create/references/components/system-map.md`). That is complete on its own and is the no-JS view. No producer ever writes a coordinate.
- **The engine lays it out.** `skills/create/references/system-map-engine.js` reads that HTML in the browser, places the boxes and draws the wires. Each open group is laid out alone, then treated as one box in its parent. Left to right when it fits, top to bottom when it does not. A second ordering pass is kept only when it gives fewer wire crossings.
- **Budget.** 16 visible boxes decide which groups start open (an open group counts as its children). `open` on a node overrides it.
- **It fails to the plain view.** The engine checks its own result. Any error, or a layout with overlapping or escaping boxes, removes the upgrade for that map and leaves the boxes and the list.
- **Limits on the engine file,** enforced by `tests/walkthrough/test_sysmap_engine.sh`: 28,672 bytes, no line over 200 characters, ASCII only, no colour, no font name, no `</script`. It is copied into every page that has a map, and where the shell command cannot be used the model types it out, so size is a real cost.
- **Delivery.** One shell command inserts it; where that command cannot be used, or has failed twice, the model types it; if neither works the block is removed. The offer message says which. The single description is `render-contract.md`.
- **Path.** A path variable is only replaced inside a `SKILL.md` body, never in a reference file and never in the shell's environment. So each of the four skills names the engine path in its own text.
- **Prefix.** `sys-`. The state diagram owns `sm-`.
- **What a channel means.** Shape and tint = kind. Green / amber / rose ring plus a text badge = added / modified / deleted, and nothing else uses those three colours. Dotted line plus the word "inferred" = inferred. Dashed wire = async.
- **Old pages.** `update` reads a 1.5.0 `.archmap` or `.depgraph` and renders it as a system map. Their CSS stays as a back-compat block at the end of the system map's CSS.

## Code reading (the system adapter)

`document` can build a system map by reading a codebase (`skills/document/references/adapters/system.md`).

- **Two read-only agents.** `agents/system-analyzer.md` makes claims with evidence; `agents/system-verifier.md` tries to refute each one. Tools: Read, Grep, Glob. No shell, no write.
- **The skill applies the verdicts,** not the agents: confirmed stays, downgrade becomes inferred, refuted is dropped and listed as a gap.
- **One rules file,** `references/system-reading.md`, in the plugin's flat `references/` home because its readers are agents. Never put a reference under `agents/`: every `.md` there is registered as an agent.
- **The rules in one line each:** no evidence, no box; stated versus inferred; bounded reading with gaps listed; names only, and the agents and the skill are told never to open, search or cite `.env`, key and credential files, or anything outside the folder being read (an instruction, not a technical block: the verifier and self-check #27 check it again); containers by default, components on request; a library becomes a package map; manifests beat prose.
- **If agents cannot be dispatched,** the skill does both passes itself and says the claims were not independently verified.

## Detail surfaces

Clicking an interactive node, card, or cross-link chip opens its detail through **one router**, `openSurface(id)`, which routes to one of two shells rendered from a single structured schema:

- **pane** — the lightweight right glance panel (`.panel`, `z-index:200`), for light details.
- **sheet** — a centered native `<dialog class="sheet">` (~900px, token `::backdrop`, internal scroll), for rich details that host full catalog components.

**One structured schema.** A detail is `{kicker, heading, summary, where[], code[], points[], related[], surface?, components[]}` — replacing the old `{k,h,b}` innerHTML blob. The shared `renderSurface(d,host)` builds the pane DOM from those fields on click; a sheet is **pre-rendered** into the `{{SHEETS}}` slot with the same `sf-*` markup. "Omit empty per sub-field."

**Hybrid routing.** At assemble time each detail gets a kind: an explicit `surface` override wins, else it is inferred — `components`, a `code[]` block, or a `summary`+`points` over ~320 chars → `sheet`, otherwise `pane`. A `const SURF={id:'pane'|'sheet'}` map (emitted into the inert `{{DATA_JSON}}` island and parsed at runtime) drives the runtime router.

**Native `<dialog>` nesting, capped.** Sheets open via `showModal()`, so the browser **top layer** gives stacking, focus-trap, top-down Escape, and a stylable `::backdrop` with no library. A pane reached from *inside* a sheet can't use the non-modal `.panel` (it would render behind the modal), so it renders via `renderSurface` into a shared right-edge `<dialog class="sheet pane-dialog" id="paneDialog">`. The shared `_capPush(el)` caps depth at **3** (replace-topmost beyond) and carries an `el.open` no-op guard so a bidirectional `related[]` chip (A↔B) can't double-push the stack. The `openSurface` reference graph must be acyclic.

**Id-uniqueness.** A catalog component hosted in a sheet suffixes its internal ids with the surface id (`xpTabs` → `xpTabs-rich`) so global ids stay unique; the self-check enforces it.

**Back-compat.** `openD`/`openCard` remain as thin aliases of `openSurface`/the pane opener, so hand-authored or pre-feature docs keep working. `update` reconstructs the structured `DET` + `SURF` + sheet dialogs, and detects the old flat `DET{k,h,b}` (no `SURF`) to upgrade a pre-feature doc to the structured schema on re-render.

The whole system lives in the shared `create/references/` visual layer (`session-model.md`, `page-scaffold.md`, `interactivity.md`, `authoring-guide.md` § 3, `design-system.md`, `self-check.md`, `components/`), so `create`, `update`, and `document` all inherit it — `document` gains rich sheets on the live docs site for free.

## Skills

Three user-facing skills (all show in `/walkthrough:` autocomplete; all default frontmatter — user- and model-invocable, no `disable-model-invocation`):

- `skills/create/SKILL.md` — renders the current session from scratch. The renderer is six `references/` files (including `concept-coverage.md`) plus the `references/components/` catalog (`index.md` + per-group recipes loaded on demand), plus `skills/create/references/system-map-engine.js` for a page that has a system map.
- `skills/update/SKILL.md` — refreshes an EXISTING walkthrough in place: reconstructs the prior model from the rendered HTML, merges in explicitly-named files, and overwrites the same file. Reuses `create`'s renderer references unchanged for the render half (six `references/` files + the `components/` catalog); its own `skills/update/references/reconstruct-and-merge.md` covers the reconstruct + merge stages.
- `skills/document/SKILL.md` — renders a *subject* (a plugin, the marketplace, or any path) instead of a session. Reuses `create`'s visual-layer references unchanged; brings its own `skills/document/references/subject-model.md`, `skills/document/references/gather-subject.md`, and `skills/document/references/adapters/` (plugin + marketplace + system). README + manifest are canonical, except in the system adapter, where machine-read files beat prose; after the subject comes an optional request (what to draw), and the output path is the last argument, and only when it ends in `.html` (the docs site passes `site/<plugin>/index.html`). No gitignore prompt — output is a published/derived artifact, not private session content.
- `skills/render/SKILL.md` — **internal** (`user-invocable: false`): renders a model already in context to a
  caller-supplied output path; skips gather+synthesize, reuses create's renderer references. The
  walkthrough plugin's first internal building block (programmatic-API category, like `lens:engine`);
  consumed by the `lens` plugin. "Render the session" for users remains `create`.

One internal building block: `skills/render/SKILL.md` (`user-invocable: false`). `render` is the documented
terminal stage; the user-facing producers (`create`, `update`, `document`) synthesize their own model, then
PERFORM the shared terminal stages by following `skills/render/references/render-contract.md` — they do
**not** invoke the `render` skill. The `render` SKILL is the programmatic entry for external callers (e.g.
`lens`) that supply a pre-synthesized model. No hooks and no shell scripts. Two agents
(`agents/system-analyzer.md`, `agents/system-verifier.md`) serve `document`'s system adapter only.

## AskUserQuestion usage

`create` makes up to four `AskUserQuestion` calls: the thin-session prompt (2 options), the first-run output-location prompt (2 options, non-git folder only), the first-run gitignore prompt (3 options), and — conditionally — a proliferation-guard prompt (3 options) triggered when a same-subject slug already exists in `<base>`. `update` adds the target picker, whose options are built **dynamically** from the `.claude/walkthrough/` listing — kept fixed-length per the guard: a yes/no confirm when a single doc exists, and a 2–4-option list (plus the tool's built-in "Other") otherwise. Because the list is dynamic, the guard's single-option case is handled by the yes/no form. Both skills reference `references/ask-user-question-guard.md` per the convention for any skill that uses the tool.
