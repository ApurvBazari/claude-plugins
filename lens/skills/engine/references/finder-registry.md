# Finder registry — the 3 tiers

The engine's ANALYZE stage draws findings from a **3-tier registry**. Every tier emits the **same
`review-findings` contract**, every tier's output is adversarially verified by the `verifier` in the
VERIFY stage, and **read-only is ENFORCED at the dispatch boundary** for all tiers. The tiers differ only
in where the finder comes from and how read-only is guaranteed.

## Tier 1 — Built-in

Lens's own 5 finder agents (`lens/agents/`). Always on; findings-only by construction (each is authored
with read-only tools and emits findings, never edits).

| Finder | Dimension |
|---|---|
| `spec-adherence` | `requirements` |
| `plan-adherence` | `requirements` |
| `correctness` | `correctness` |
| `risk-classify` | `risk` |
| `test-gaps` | `test` |

`spec-adherence` / `plan-adherence` are the **wedge** (did this build what was asked + follow the plan?)
and both tag `requirements`; their category lives in `label` (`spec-gap`, `scope-creep`, `plan-deviation`,
…). `test-gaps` owns the **missing-test** half of the `test` dimension.

## Tier 2 — Adapter

Five **read-only external adapters** from other plugins, auto-detected at runtime and **skipped SILENTLY when the source
plugin is absent** — the degrade-if-absent pattern (check for the provider at runtime; skip if
missing, never error). Each maps a
foreign producer onto one closed `dimension`, with scoping:

| Adapter (producer) | Dimension | Scoping |
|---|---|---|
| `silent-failure-hunter` | `silent-failure` | full |
| `type-design-analyzer` | `types` | full |
| `comment-analyzer` | `comment` | full |
| `pr-test-analyzer` | `test` | **brittle/overfit + behavioral-delta ONLY** — lens's built-in `test-gaps` owns "missing test" |
| `feature-dev:code-reviewer` | `correctness` | a capability-locked (tool-permission sense — not a `lens:capability` token) read-only **2nd opinion** |
| `security-pass` | `security` | lens's own agent, running Claude Code's built-in `/security-review` on the SCOPE diff |

**`security-pass` is the exception to the silent skip.** It is on by default and needs no other plugin. When it
doesn't run, `summary` says so (`pipeline.md` §3). It takes the built-in's method and lens's scope: on its
own, the built-in compares only committed work with `origin`'s default branch. A project's own
`security-review` would replace the built-in, so the pass doesn't run when there is one (`adapter-dispatch.md`, the
override check). A project that wants its own security checks registers a finder in Tier 3 instead.
The built-in leaves some things out by design, such as denial of service, outdated dependencies and Markdown files.

**Read-only enforcement (per adapter).** Three adapters are inherently locked:

- `security-pass` — locked by its **tool allowlist** (Read, Grep, Glob: no shell, no write tools). The skill is
  preloaded through the agent's `skills:` field. Never give it the Skill tool instead: that loads any skill, the
  project's own included, with the shell commands in it.
- `feature-dev:code-reviewer` — locked by its **tool allowlist** (no write tools).
- `comment-analyzer` — locked by **instruction** (findings-only by design).

The other three (`silent-failure-hunter`, `type-design-analyzer`, `pr-test-analyzer`) **inherit write
tools** from their source plugin and therefore **MUST be constrained to findings-only at the dispatch
boundary** — the dispatch wrapper instructs them to produce findings only: no edits, no commits, no
staging. There is no write path through any adapter.

## Tier 3 — Project

Per-project custom finders — experimental — secondary to `injectedFinders` — registered in
`.claude/lens/settings.md` as YAML entries:

```yaml
finders:
  - agent: my-custom-finder      # an agent under .claude/agents/
    dimension: security          # one of the closed enum
    label: injection-audit       # free-form sub-category
    readonly: true               # must be true; enforced at dispatch
    model: opus                  # optional — this finder's model (engine-api.md)
    effort: high                 # optional — reasoning effort (engine-api.md)
```

The engine reads this registry and dispatches the named `.claude/agents/` finders, **read-only-enforced at
the dispatch boundary** like the adapter tier. (Authoring contract: see `finder-contract.md`.)

**Tier 3 also has a call-time variant — *injected* finders.** A programmatic caller (e.g. an orchestrator) may pass `injectedFinders` (shape declared in `engine-api.md`) directly to the engine instead of registering in `.claude/lens/settings.md`. Injected finders are dispatched and constrained **identically** to file-registered ones; the only difference is the source (the call vs. the settings file). The `agent` resolves through the Agent-tool registry and may be plugin-qualified, so a caller's own plugin agent works without a project-local copy.

## Normalization (all tiers)

Every tier's raw output is normalized into the `review-findings` shape before dedup/verify:

- `dimension` stays the **closed 9-value enum** (`requirements`, `correctness`, `security`, `types`,
  `silent-failure`, `simplify`, `test`, `risk`, `comment`). Never invent a dimension. Note: `simplify`
  is a **contract-only dimension** — it is inherited from the upstream schema, and no built-in finder or adapter
  emits it. `security` comes from `security-pass`, from the `correctness` finder, which keeps its own security check
  for the reviews where the pass doesn't run, and from project-tier finders.
- **Finer categories go in `label`** (a single free-form string) and/or `tags[]` (a free-form list) —
  e.g. an adapter's native category like `brittle-test` becomes `label:"brittle-test"`, `dimension:"test"`.
- `verified` is normalized to `false` on intake (the VERIFY stage owns the flip); `source` records the
  producing finder/adapter for provenance and dedup merging. For a Tier-3 finder it is the record's `agent` value, never its `label`.

Adapter-tier producers, and many injected agents, emit prose, not the finding shape — see `adapter-dispatch.md` for the forcing
wrapper-prompt that both tiers get, and the per-adapter maps that normalize each adapter into the contract above.
