# Finder contract — authoring a project-custom finder

A project can extend lens's review with its own finder agent (the **project tier** of the registry, in
`finder-registry.md`). A custom finder is an ordinary `.claude/agents/<name>.md` agent that plugs into the
engine's ANALYZE stage. To be registry-compatible it MUST satisfy four requirements.

The engine also tells every custom finder to answer in this shape (`adapter-dispatch.md` Part 1). That helps an agent that wasn't
written for lens. It doesn't replace the requirements: a finding that doesn't fit the shape is still dropped.

## 1. Emit the `review-findings` finding shape

Each finding the agent emits must carry the **required** fields of a `review-findings` finding:

| Field | Value |
|---|---|
| `id` | a local id (`F1`, `F2`, … within your output — the engine reassigns within-run-stable ids) |
| `title` | one-line statement of the finding |
| `severity` | one of `critical` \| `high` \| `medium` \| `low` (**no `info`**) |
| `dimension` | one value from the closed enum (see §2) |
| `verified` | **always `false`** — the VERIFY stage owns the flip |

Useful **optional** fields: `file`, `line` (confirm by reading the file — never guess), `claim`, `detail`,
`suggestedFix`, `source` (your agent name), `label`, `tags[]`.

```json
{
  "findings": [
    {
      "id": "F1",
      "title": "Raw SQL string interpolated into the query",
      "severity": "high",
      "dimension": "security",
      "label": "sql-injection",
      "file": "src/db/users.ts",
      "line": 88,
      "claim": "User input is concatenated directly into the SQL text.",
      "verified": false,
      "source": "my-custom-finder"
    }
  ]
}
```

## 2. Pick a `dimension` from the closed enum + a free `label`

The `dimension` is the **closed 9-value enum** and may not be extended:

```
requirements  correctness  security  types  silent-failure  simplify  test  risk  comment
```

Your finer category (your finder's native taxonomy) goes in **`label`** (a free string) and/or `tags[]` —
never in `dimension`. Choose the closest dimension and put specificity in `label`. lens leaves out a finder whose
record has any other `dimension`, and the review says so (`pipeline.md` §3).

## 3. Be read-only (findings-only)

The agent must **never** edit, write, stage, or commit. Grant it read-only tools only
(`Read`, `Grep`, `Glob`). Add `Bash` only when the finder must run an inspection command, and then
say in the agent which commands it may run (the built-in `verifier` is the model). The engine **also** enforces
read-only at the dispatch boundary, but the agent must be authored findings-only — there is no write path
through a finder.

## 4. Register in `.claude/lens/settings.md`

Add an entry to the project finder registry so the engine dispatches it:

```yaml
finders:
  - agent: my-custom-finder     # matches .claude/agents/my-custom-finder.md
    dimension: security         # closed enum
    label: injection-audit      # your sub-category
    readonly: true              # required
    model: opus                 # optional — the model this finder runs on
    effort: high                # optional — the reasoning effort it is asked for
```

`model` and `effort` are optional and per-finder; their accepted values, and what a malformed one
does, are declared in `engine-api.md` § lens:engine — inputs.

## Adversarial verification

A custom finder's output is treated **exactly like a built-in finding**: it is deduped against all other
tiers by `(file, line, title)` and sent to the `verifier` for an adversarial refute pass. Bug/security/
correctness/test claims **default to refuted** when the skeptic can't confirm them — so emit findings you
can back with real source (cite a confirmed `file`/`line` and a concrete `claim`), or they won't survive
VERIFY. A claim of duplicated code is judged by whether the duplication is real, under any `dimension` but
`requirements`: name both places.
