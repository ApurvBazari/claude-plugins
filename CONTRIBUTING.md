# Contributing to claude-plugins

Thanks for your interest. This repo is a Claude Code plugin marketplace — five plugins
(`toolwright`, `notify`, `handoff`, `walkthrough`, `lens`), all markdown + shell + JSON + HTML, no compiled code.

## Repository layout

```
.claude-plugin/marketplace.json   ← plugin registry (every plugin must have an entry)
<plugin>/
├── .claude-plugin/plugin.json     ← manifest
├── .claude-plugin/icon.png        ← listing icon ("icon": "./.claude-plugin/icon.png")
├── .claude-plugin/icon.svg        ← the icon's SVG source (nothing else goes in .claude-plugin/)
├── README.md                      ← user-facing docs
├── CHANGELOG.md                   ← version history
├── CLAUDE.md                      ← internal conventions
├── skills/<name>/SKILL.md         ← user-facing + internal skills
├── agents/<name>.md               ← subagents (optional)
└── scripts/<name>.sh              ← shell scripts (optional)
```

Components live at the plugin root, never inside `.claude-plugin/`. Only `plugin.json` and the listing icon
(`icon.png`, referenced as `"icon": "./.claude-plugin/icon.png"`, with its `icon.svg` source beside it) go there,
because the plugin directory's Validate asks for the icon at that path.

## Branching & release

Two long-lived branches: `main` (the default branch, released code) and `develop` (integration).

- Feature branches → PR into `develop` (squash merge). Pick `develop` as the base yourself: GitHub
  and `gh pr create` offer `main`.
- A PR that changes a plugin settles its docs in the same PR. Commit the plugin change, then run
  `/release-docs` (a repo skill) on the same branch: it updates the docs and commits them there. For
  an outside contributor's PR, the maintainer finishes this step before merging.
- Ship: PR from `develop` → `main` as a **merge commit, never squash** (squashing permanently
  diverges the branches).
- After shipping: merge `main` back into `develop` (merge commit) to keep them in sync.

Branch names: `type/short-description` (e.g. `feat/notify-setup`, `docs/refresh`).
Commits: Conventional Commits — `type(scope): description`, scope = plugin name when
plugin-specific. One logical change per commit; don't mix plugins.

## Versioning (manual — keep three places in sync)

When you change a plugin, bump the version in **all three**:
1. `<plugin>/.claude-plugin/plugin.json`
2. `.claude-plugin/marketplace.json` (the matching entry)
3. `<plugin>/CHANGELOG.md` (new entry)

`semver`: patch = fix, minor = additive feature, major = breaking. CI's version-sync check
fails if `plugin.json` and `marketplace.json` disagree.

## Validation

Run `/validate` (the repo skill) before opening a PR, or run the gates directly:

```bash
.github/scripts/validate-manifests.sh    # required manifest fields
.github/scripts/check-structure.sh        # plugin directory structure
.github/scripts/check-references.sh        # every referenced file exists
.github/scripts/check-action-pinning.sh    # Actions pinned to a full commit SHA + version comment
.github/scripts/check-version-sync.sh      # plugin.json ↔ marketplace.json versions match
shellcheck scripts/*.sh */scripts/*.sh     # all shell scripts ShellCheck-clean
```

## Tracked `.claude/` paths

`.claude/` is gitignored, but a curated subset is force-tracked because CI and contributors
depend on it:

- `.claude/rules/` — convention docs the PR-review workflow reads
- `.claude/skills/{doc-audit,feature-done,progressive-disclosure,release-docs,test-plugins-locally,validate}/`
  — the repo skills
- `.claude/agents/docs-verifier.md` — the agent `/release-docs` uses to check its edits
- `.claude/drift-queue.json` — issues found but not fixed yet (append-only)
- `.claude/audit-baseline.json` and `.claude/prompts/` — inputs of the tooling-gap audit workflow

New files added under any of these paths do not stage automatically — add them with `git add -f`.
Everything else under `.claude/` (walkthrough output, handoff directives, lens reviews) stays local.

## Adding a new plugin

1. Create `<plugin>/` with `.claude-plugin/plugin.json`, `README.md`, `CHANGELOG.md`,
   `CLAUDE.md`, and at least one `skills/<name>/SKILL.md`.
2. Add a matching entry to `.claude-plugin/marketplace.json` (version must match `plugin.json`).
3. Follow the patterns in an existing plugin — `lens` is the most complete reference.

## The documentation site

The GitHub Pages site under `site/` has a landing page and one page per plugin. The plugin's code and
its CHANGELOG are the source for what a page says.

- **A new page** comes from `/walkthrough:document <plugin> site/<plugin>/index.html`. `/release-docs`
  runs it when a plugin has no page.
- **An existing page** is edited in place by `/release-docs`, which changes only what the plugin change
  made untrue or left out. Don't regenerate the page.
- **The saved examples** under `site/walkthrough/examples/` are records of past sessions and are never
  edited.

## Documentation URLs

Reference Claude Code docs at `https://code.claude.com/docs/en/*` — the canonical
home. (Older Anthropic-hosted doc links 301-redirect; always use the canonical home.)
