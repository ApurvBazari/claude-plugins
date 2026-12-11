# Subject Model — the structured shape that drives a subject walkthrough

`document` renders a **subject** (a plugin, a library, a subsystem, the marketplace itself) into the
same house style as a session walkthrough. Before any HTML, synthesize the subject into this model.
Field names are load-bearing — the shared ones map to the same catalog components as the session
model (`authoring-guide.md` § 1), so reused components render them with no change.

## Part A — Annotated schema

```jsonc
{
  // --- chrome (always rendered) ---
  "title":    "...",                 // doc <title> + hero <h1>
  "tagline":  "...",                 // one-line positioning under the h1 (the "what is this")
  "summary":  "...",                 // hero lede — a short plain-language paragraph
  "typeTags": ["plugin", "cli"],     // → hero chips (kind of subject)

  // install → annotated code block(s) in a "Quick start" section. Omit for subjects with no install.
  "install": [ { "label": "From the marketplace", "code": "claude plugin install lens@apurvbazari-plugins" } ],

  // The document spine — same shape as session-model. Prose carries the narrative.
  "sections": [ { "id": "overview", "heading": "...", "prose": "...", "components": ["flow"] } ],

  // nodes[] + edges[] → diagram (flow / system map / concept) — the same fields and the same routing
  // as session-model.md, including the system-map fields (parent, sub, open, change, inferred, the
  // service|store|queue|external kinds, edges[].flow and edges[].where) and optional graphs[].
  "nodes": [ { "id": "...", "label": "...", "kind": "component|step|concept|actor|service|store|queue|external",
               "parent": "<id>", "sub": "...", "inferred": true } ],
  "edges": [ { "from": "<id>", "to": "<id>", "label": "", "flow": "sync|async", "inferred": true, "where": ["path:line"] } ],

  // reference[] → the structured API/command surface. Grouped rows render as a comparison table
  // (Comparison table component) or a key–value metadata grid. `group` buckets entries
  // (e.g. "Skills", "Config", "Hooks"); `name` is the entry, `sig` an optional invocation form.
  "reference": [ { "group": "Skills", "name": "/walkthrough:create", "sig": "[focus]", "summary": "..." } ],

  // examples[] → annotated code blocks / tabs. `body` is the snippet or transcript.
  "examples": [ { "title": "First run", "body": "/walkthrough:create\n→ writes .claude/walkthrough/...html" } ],

  // links[] → external links rendered in a key–value grid or footer (repo, docs, marketplace).
  "links": [ { "label": "Source", "href": "https://github.com/ApurvBazari/claude-plugins/tree/main/walkthrough" } ],

  // details{} → detail-surface store, keyed by node/reference id; openSurface('<id>') routes to a pane
  // (light) or a sheet (rich). Same structured contract as session-model: {kicker, heading, summary,
  // where[], code[]?, points[]?, related[]?, surface?, components[]} — see create's session-model.md +
  // authoring-guide.md § 3. `where[]` holds path:line anchors when real source locations exist.
  "details": { "<id>": { "kicker": "...", "heading": "...", "summary": "...", "where": ["path:line"], "related": ["<id>"] } }
}
```

Dropped vs session-model (session-only): `decisions`, `files`, `timeline`, `metrics`, `openQuestions`.

## Part B — Worked example: documenting the `notify` plugin

A complete, realistic model — no placeholders.

```jsonc
{
  "title": "notify",
  "tagline": "Desktop notifications on macOS and Linux when Claude finishes or needs you, with repo, branch and a cooldown.",
  "summary": "notify fires a macOS or Linux system notification when Claude stops, carrying a repo/branch subtitle and Claude's actual last message. An optional per-event cooldown (minDurationSeconds) holds back rapid repeats: after a notification fires, further stop notifications inside the window are skipped, so a burst of replies notifies once.",
  "typeTags": ["plugin", "notifications", "hooks"],

  "install": [
    { "label": "From this marketplace", "code": "claude plugin install notify@apurvbazari-plugins" },
    { "label": "Then configure", "code": "/notify:setup" }
  ],

  "sections": [
    { "id": "overview", "heading": "What it does", "prose": "A Stop-hook wrapper around terminal-notifier (macOS) / notify-send (Linux). Setup detects your platform, installs the notifier if needed, and wires the hook.", "components": [] },
    { "id": "flow", "heading": "How a notification fires", "prose": "Claude stops → the Stop hook runs notify.sh → it compares the time since the last notification that fired against minDurationSeconds → inside the window it exits silently; otherwise it builds a repo/branch subtitle, posts the notification and restarts the cooldown clock.", "components": ["flow"] }
  ],

  "nodes": [
    { "id": "stop", "label": "Claude stops", "kind": "step" },
    { "id": "hook", "label": "Stop hook → notify.sh", "kind": "component" },
    { "id": "filter", "label": "cooldown check", "kind": "component" },
    { "id": "post", "label": "system notification", "kind": "step" }
  ],
  "edges": [
    { "from": "stop", "to": "hook", "label": "" },
    { "from": "hook", "to": "filter", "label": "time since last fired vs minDurationSeconds" },
    { "from": "filter", "to": "post", "label": "outside the window" }
  ],

  "reference": [
    { "group": "Skills", "name": "/notify:setup", "sig": "", "summary": "Detect platform, install notifier, wire the Stop hook" },
    { "group": "Skills", "name": "/notify:check", "sig": "", "summary": "Health-check the install + hook + config" },
    { "group": "Skills", "name": "/notify:uninstall", "sig": "", "summary": "Remove the hook + config" },
    { "group": "Config", "name": "minDurationSeconds", "sig": "per-event", "summary": "Cooldown: after any notification fires, hold further stop/subagentStop ones for this many seconds (default 0 = off)" }
  ],

  "examples": [
    { "title": "Delivered vs held back (30s cooldown)", "body": "# first reply finishes → delivered: 'claude-plugins / develop — <last message>'\n# second reply 8s later → held back (8s < 30s cooldown)" }
  ],

  "links": [
    { "label": "README", "href": "https://github.com/ApurvBazari/claude-plugins/tree/main/notify" },
    { "label": "Install from community", "href": "https://github.com/anthropics/claude-plugins-community" }
  ],

  "details": {
    "filter": { "kicker": "Filter", "heading": "Notification cooldown", "summary": "minDurationSeconds is read per event. For stop and subagentStop, notify.sh compares the time since the last notification that fired against it and exits 0 silently inside the window. Only a notification that fires restarts the clock, so it is at most one per N seconds; notification events are never held back. Default 0 = no cooldown.", "where": ["notify/scripts/notify.sh"], "related": ["hook"] }
  }
}
```

## This model is not a file

Synthesized in-memory before any HTML; it drives component selection via `authoring-guide.md`.
Not written to disk.
