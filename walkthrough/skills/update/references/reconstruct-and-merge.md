# Reconstruct & Merge — turn an existing walkthrough back into a model, then refresh it

`update` has no persisted session model to start from: the only record of prior work is the rendered
HTML. This reference covers the two stages unique to `update` — **reconstruct** the session model
from that HTML (Part A), then **merge** it with the newly-gathered material into one coherent,
refreshed model (Part B). Once you have the merged model, hand off to the create renderer
(`authoring-guide.md` → the components (via `../../create/references/components/index.md`) → `page-scaffold.md`) unchanged.

The model shape is defined in `session-model.md`. Use its exact field names — they are load-bearing
keys for the renderer's mapping table.

## Part A — Reconstruct the model from rendered HTML

A walkthrough is a lossy *render* of a `session-model`. Most content survives (prose is inline, and
the detail-panel store is embedded verbatim). Reconstruction reads the rendered anchors — defined in
`page-scaffold.md` — back into model fields. Read the chosen `.html`, then map:

| Rendered anchor | Recover into | Notes |
|---|---|---|
| `<title>… — walkthrough</title>` | `title` | strip only the trailing ` — walkthrough` suffix (the title itself may contain an em-dash — do not split on every ` — `) |
| `<h1>…</h1>` in `#top` | `title` display | `<em>…</em>` marks the accent word — preserve which word was emphasized |
| `<div class="eyebrow">…</div>` in `#top` | *(hint only)* | the hero eyebrow is authored free text that loosely echoes the session's type/topic — use it as a hint for `typeTags`, not an authoritative source |
| Hero chip row, if rendered (the `typeTags` render per `session-model.md`) | `typeTags[]` | canonical source, but the chip markup is under-specified in the create renderer, so recovery is best-effort: read the chips if present, else infer the tags from the eyebrow text + section topics. Do NOT use the nav kicker (`{{KICKER}}`) — it is session/project metadata with no model field |
| `<p class="lede">…</p>` in `#top` | `summary` | the one-paragraph recap |
| `.hstats` → `.hstat` (`.v`, `.l`) | `metrics[]` (`value`, `label`) | hero headline numbers |
| `<section id="X">` → `.sec-label` + `<h2>` + body | `sections[]` (`id` = the `id` attr, `heading` = `<h2>`, `prose` = section copy) | one entry per non-hero `<section>`; recover only the narrative copy into `prose` — component markup inside the section (diagrams, tabs, trees) is recovered via the other rows, not flattened into `prose` |
| `<div class="nav-links"><a href="#id">label</a>…` | `sections[].id` order + nav labels | confirms the section spine |
| System map (`.sysmap`) | a graph: `nodes[]` + `edges[]`, or one `graphs[]` entry | **exact** — the HTML is the data; see "System maps" below |
| Old architecture map (`.archmap`) or dependency graph (`.depgraph`), from 1.5.0 or earlier | `nodes[]`, `edges[]`, re-rendered as a system map | best-effort; see "System maps" below |
| `<script id="wt-sysmap">…</script>` | *(nothing — do not recover)* | Scaffold-owned, like the footer. On regeneration the engine block is emitted afresh and the **current** engine is inserted, so an updated page never keeps an old engine. |
| Diagram markup (flow / state `.statemap` / sequence `.seq`) | `nodes[]`, `edges[]` | identify by the component's class names in `../../create/references/components/diagrams.md`; edge direction/labels re-derived from rendered arrows/labels (best-effort). A `.statemap` SVG → `nodes[]` (`kind:"state"`) + `edges[]` with `guard` lifted from `.sm-guard` text; a `.seq` swimlane → `nodes[]` (`kind:"actor"`, one per `.seq-head`) + `edges[]` as timed messages (`.seq-msg` order → `seq`, `--c1`/`--c2` + `.rtl` → `from`/`to` lanes) |
| Tabs + tradeoff bars, or accordion `<details>` | `decisions[]` (`title`, `why`, `alternatives`, `tradeoffs[{axis, score}]`) | bar widths carry the score — read `data-w="N"` back into `score`; the tab / `.ac-body` copy is `why` / `alternatives` |
| File tree / filterable cards | `files[]` (`path`, `change`, `note`) | `change` is encoded by the row's color/badge class |
| Timeline / stepper | `timeline[]` (`t`, `label`, `ref`) | `ref` is the anchor each entry scrolls to |
| `DET={…}` — from the `#wt-data` island (new) OR the trailing `const DET={…}` in the `<script>` (structured) | `details{}` | **highest-fidelity source** — see below |
| `SURF={…}` — from the `#wt-data` island (new) OR the trailing `const SURF={…}` in the `<script>` (structured) | `details{}[id].surface` | maps each id to `'pane'`/`'sheet'`; recovers the surface kind |
| Pre-rendered `<dialog class="sheet" id="sheet-<id>">` blocks | `details{}` (sheet-kind) | the `{{SHEETS}}` slot — structured `sf-*` header + hosted components recover the rich detail; see below |
| `<footer class="wt-credit">…</footer>` | *(nothing — do not recover)* | Scaffold-owned provenance chrome, emitted verbatim by `page-scaffold.md`. It maps to no model field; on regeneration it is re-emitted from the scaffold. Never fold it into `prose` or treat it as section content. |

### Reconstruction notes

- **Section kicker.** Read each `.sec-label` as the section label. A pre-0.4.0 document bakes the
  number into the text (`01 — flow`); strip a leading `NN[ —-]` so the CSS counter does not
  double-number after re-render. Store only the label.

### System maps

**A `.sysmap` is recovered exactly.** The page holds the graph as plain HTML, so nothing is re-derived:

- **The graph.** `data-graph="main"` is the top-level `nodes[]` / `edges[]`; any other value is the
  `id` of a `graphs[]` entry. `data-compare` is that entry's `compareTo`.
- **Nodes.** Each `.sys-node[data-id]` and `.sys-group[data-id]` is one node: `id` = `data-id`, `label`
  = its `.sys-label` text, `kind` = `data-kind` (absent → `component`), `sub` = its `.sys-sub` text,
  `parent` = the `data-id` of the `.sys-group` that encloses it, `open` = `data-open`, `change` =
  `data-change`, `inferred` = it has `data-inferred`.
- **Edges.** Each `.sys-links li` is one edge: `from`, `to`, `label` and `flow` from its `data-`
  attributes, `change` and `inferred` likewise, `where[]` from its `sf-loc` chips.
- **Decode what you read.** Text recovered from the page (a label, a `sub`, a `data-label`) is decoded
  back to plain characters before it enters the model; the recipe escapes it again on the way out.
- **Ignore what the engine wrote:** inline `style`, the `closed`, `on`, `anim` and `peer` classes,
  `aria-expanded`, `data-dir`, and everything inside `.sys-wires`. They are a view, not content.
  `.sys-kind`, `.sys-count`, `.sys-chg`, `.sys-mark` and `.sys-key` are derived too: regenerate them
  from the model.

**An old architecture map or dependency graph is upgraded.** Recover what is visible, then render it
as a system map (both recipes were retired in 1.6.0):

- **`.archmap`** — each `.flow-node` is a node: `id` = its `data-d` (else a slug of its text), `label`
  = its text without the `.node-label`, `sub` = the `.node-label` text. Each `.flow-arrow` between two
  neighbouring `.flow-node`s is an edge from the left one to the right one, with no label.
- **`.depgraph`** — each `.dg-node` is a node: `label` = its `<text>`, `id` = a slug of it. Each `<line>`
  under `.dg-edge` is an edge between the two nodes whose `<rect>` contains its end points (or lies
  within 4 units of them), drawn from the end with the smaller `x` to the other. A line with an end
  that matches no rectangle is **not** turned into an edge: leave it out and name it in the fidelity
  note. Never guess an end.

### Detect the data layout first (three historical shapes)

The detail store's location changed in 1.3.1. Probe in this order and parse accordingly — every
pre-1.3.1 document upgrades into the new layout on re-render (same pattern as the flat→structured
detail upgrade):

1. **New (≥1.3.1)** — a `<script type="application/json" id="wt-data">` block is present. `JSON.parse`
   its content into `{DET, SURF}`; recover `details{}` from `DET` (pane-kind) + the `{{SHEETS}}` dialogs
   (sheet-kind) + `SURF` exactly as below.
2. **Structured (1.1.0–1.3.0)** — no `#wt-data`, but an inline `const SURF={…}` and `const DET={…}` in the
   page `<script>`. Read them in place (the current behavior, unchanged).
3. **Flat (pre-1.1.0)** — no `#wt-data`, no `const SURF`, and `DET` records carry a `b` field. Use the flat
   `DET{k,h,b}` upgrade path in "Back-compat" below.

### The `DET` store + `SURF` map + sheet dialogs are the reliable path for `details{}`

The detail data is embedded verbatim in the page `<script>` and body. Parse it directly rather than
re-deriving from prose. Reverse the `details → DET/SURF/{{SHEETS}}` transform documented in
`page-scaffold.md` + `authoring-guide.md` § 3:

- **`SURF={ "<id>": "pane"|"sheet" }`** (parsed from the `#wt-data` island in the new layout, or read
  from the structured-era inline `const SURF=`) — read first; it tells you which shell each id used, and
  re-creates the model's `surface` field.
- **Pane-kind** (`SURF[id]!=='sheet'`) — read `DET[id]` from the
  `DET={ "<id>": {k,h,summary,where,code,points,related} }` structure (parsed from the island in the new
  layout, or the structured-era inline `const DET=`): `kicker`=`k`, `heading`=`h`, and
  `summary`/`where[]`/`code[]`/`points[]`/`related[]` map back to the same-named fields verbatim (arrays
  stay arrays).
- **Sheet-kind** (`SURF[id]==='sheet'`) — the detail is NOT in `DET`; read its pre-rendered
  `<dialog class="sheet" id="sheet-<id>">`: `sf-kicker`→`kicker`, `sf-h`→`heading`, `sf-summary`→`summary`,
  `sf-where`(`sf-loc` chips)→`where[]`, `sf-code`→`code[]`, `sf-points`→`points[]`, `sf-related`→`related[]`,
  and recover the hosted catalog components into `components[]` (strip the per-surface id-suffix, e.g.
  `xpTabs-rich` → `xpTabs`). Set `surface:'sheet'`.
- **Nesting** — a hosted component's nodes wired `onclick="openSurface('<id>')"` re-create the
  cross-detail references; preserve them so the refreshed model keeps the same nesting (still bounded
  acyclic + depth ≤ 3 per `session-model.md`).

### Back-compat: a pre-feature doc (flat `DET`, no `SURF`)

A walkthrough rendered BEFORE detail surfaces has the OLD flat `const DET={ "<id>": {k,h,b} }`, no
`SURF`, and no sheet dialogs. Detect this shape — `DET` records carry a `b` field and there is no
`const SURF=` — and reconstruct EVERY detail as **pane-kind**: `kicker`=`k`, `heading`=`h`, and lift the
`b` body HTML into `summary` (pull the `<code>path:line</code>` anchor out into `where[]` and trailing
cross-links into `related[]`, as the old transform did). No sheets; every `surface` defaults to pane. So
`update` on a pre-feature walkthrough still works — it transparently upgrades the flat details into the
structured schema on re-render.

### What is re-derived, not recovered (accept it)

Stable ids beyond `sections[].id` / `details{}` keys, the *full* `alternatives` list behind a decision
(only what was rendered survives), and precise `edges[]` semantics are reconstructed heuristically. Do
not fabricate structure that is not visible — if a field cannot be recovered, leave it empty and let
the merge fill it from the new material.

### Degraded input

If the file is hand-edited, minified, or missing the `DET` store, reconstruct what is parseable and
tell the user the fidelity is partial. Never invent decisions, files, or metrics that are not in the
HTML.

### New 1.2.0 components → model

- **New 1.2.0 components → model:** `.dtree`→`branching-logic`, `.erd`→`data-model`, `.htree`→`hierarchy`,
  `.lstack`→`layering`, `.ladder`→`causal-chain`. For each, recover the nodes/rows + their `DET` detail
  entries exactly as for the existing diagrams — keying off the rendered class names, `data-*` attrs,
  `onclick="openSurface(...)"`, and the `#wt-data` `DET`/`SURF` island, the same selectors the rest of
  Part A uses.

## Part B — Merge into one coherent, refreshed model

Goal: ONE up-to-date document, not the old model with new material stapled on. Combine the
reconstructed prior model with the newly-gathered material (the named files + conversation framing),
field by field:

- **Revise** — when new material supersedes prior content (a decision reversed, a file changed, a
  metric updated), rewrite that entry to the current state. Do not keep the stale version beside it.
- **Merge** — when new material overlaps an existing section/decision, fold it in; keep one entry.
- **Add** — genuinely new material becomes new `sections[]` / `decisions[]` / `nodes[]` / `files[]`.
- **Preserve identity** — keep existing `sections[].id` and `details{}` keys stable across the refresh
  so the document does not silently restructure each update (anchors, nav links, and the detail panel
  stay consistent). Only change an id when its meaning genuinely changed.
- **Omit empty, never stub** — unchanged-but-still-relevant content stays as-is; nothing becomes a
  placeholder or an "N/A" row.

The result is a normal `session-model` (same schema), indistinguishable from one `create` would
synthesize fresh — it simply happens to incorporate reconstructed history. Hand it to the renderer
unchanged.
