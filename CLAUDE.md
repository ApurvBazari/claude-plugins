# claude-plugins

Claude Code plugin marketplace by Apurv Bazari. Five plugins — Markdown and JSON, plus shell scripts in notify, and one browser script (its system-map engine) and one HTML demo page in walkthrough; no compiled code. (toolwright, notify, handoff, walkthrough, lens.)

## Repository

- GitHub: `ApurvBazari/claude-plugins` (public)
- Marketplace: `apurvbazari-plugins` (registered in `.claude-plugin/marketplace.json`)

## Architecture

```
.claude-plugin/marketplace.json          ← plugin registry
         │
         ├──→ toolwright/                ← sets up a project's Claude Code tooling, keeps it current
         │      ├── skills/ (setup, refresh, check, lessons)
         │      ├── agents/ (project-reader, tooling-writer, tooling-checker, lesson-finder)
         │      └── references/ (ownership, what-to-write, lessons, catalogue,
         │                       ask-user-question-guard, untrusted-input, run-lessons)
         │                   (Markdown only: no scripts, no hooks)
         │
         ├──→ notify/                    ← macOS and Linux desktop notifications
         │      ├── skills/ (setup, check, uninstall, wizard)
         │      └── scripts/ (notify, install-notifier)
         │
         ├──→ handoff/                   ← session handoff continuity
         │      └── skills/ (save, pickup, check, discard)
         │                   (Markdown only: no scripts, no hooks)
         │
         ├──→ walkthrough/               ← session or subject → self-contained interactive HTML
         │      ├── skills/ (create, update, document, render)
         │      │           └── create/references/system-map-engine.js  ← in-page layout engine
         │      ├── agents/ (system-analyzer, system-verifier)          ← read-only, for document's code reading
         │      └── references/ (system-reading, ask-user-question-guard) ← shared rules
         │
         └──→ lens/                      ← intent-grounded review companion (brain; renders via walkthrough)
                ├── skills/ (review, engine, render-review, capability)
                ├── agents/ (spec-adherence, plan-adherence, correctness,
                │           risk-classify, test-gaps, security-pass, verifier)
                └── schemas/ (review-findings)
                    (runtime: hands off to walkthrough:render; markdown fallback if absent)
```

## Plugin Structure Convention

Every plugin must have:
- `.claude-plugin/plugin.json` — manifest with name, version, description, author, license, keywords, plus the directory listing fields `homepage`, `documentationUrl`, `supportUrl`, `privacyPolicyUrl`
- `README.md` — user-facing documentation; Anthropic's directory shows it as the listing description (see below)
- `LICENSE` — a copy of the root `LICENSE`, because people who install a plugin receive only its folder
- At least one of: `skills/`, `agents/`

Components live at the plugin root, NOT inside `.claude-plugin/`. Only `plugin.json` and the listing icon (`icon.png` + its `icon.svg` source) go in `.claude-plugin/`.

### Directory submission rules

Each plugin folder is submitted to Anthropic's plugin directory on its own ([pre-submission checklist](https://claude.com/docs/plugins/pre-submission-checklist.md)). Keep these true:

- **Self-contained.** Nothing a plugin loads may point outside its folder. Never cite repo-root files such as `.claude/rules/*.md` from a skill, agent or reference; ship a copy in the plugin's `references/` instead (e.g. `<plugin>/references/ask-user-question-guard.md`).
- **No scripts, no hooks.** The directory takes script files (`.sh`, `.js`, `.mjs`, `.py`, `.html`) and hooks of any type only from organizations with Verified status, which this one doesn't have (from the developer portal, 2026-12-12; the checklist doesn't say it). [Publish to the directory](https://claude.com/docs/directory/publish.md) says under "Prepare for review" how to ask for that status. A plugin meant for the directory ships only Markdown, JSON, its icon and `LICENSE`. Shell blocks inside a skill are fine, so logic goes there: see `handoff/skills/pickup/SKILL.md`, and `tests/handoff/lib.sh` for running the shipped block in a belt. toolwright, handoff and lens comply; keep them so (belts check toolwright and handoff, nothing checks lens). notify (two `.sh` files) and walkthrough (`system-map-engine.js` and `seed.html`) still ship script files, so neither can update there as it is; notify waits for Verified status.
- **No credentials from the environment, no unpinned launchers.** Never write a config that reads a token from the user's environment and sends it to a server, and never emit an unpinned `npx`/`uvx` command, even into generated project files.
- **No machine variables in shipped text.** In a plugin's Markdown or JSON, never write an environment variable the plugin doesn't set itself in shell form (`$PWD`, `$HOME`, `$TMPDIR`, a `$…_TOKEN`). The directory's policy step reads it as a credential the plugin could send and refuses the version: it refused handoff 1.1.0 and notify 2.1.0 for `$PWD`, and names only one file per finding. Write `~/.claude` or `<project>/.claude`, or name it in words. `tests/test_no_machine_env_in_docs.sh` enforces this for Markdown and JSON. It leaves scripts out, since they read their environment for real, but the directory reads them too: it refused notify 2.1.1 for a line in `notify.sh`.
- **README top section**, in this order: one-line tagline, a **Works in** line (Claude Code / Cowork / claude.ai chat, per the [platform-support table](https://claude.com/docs/plugins/platform-support.md)), install (directory and this marketplace), what it does, commands, **What it reads, writes, and sends** (verified against the code), where it works, then detail, then license. Every non-anchor link absolute (`https://github.com/ApurvBazari/claude-plugins/blob/main/...`); never write an image path in backticks.
- **Icon and display name.** `.claude-plugin/icon.png`, square, 512–2048 px, under 2 MB (the directory rejects SVG), referenced as `"icon": "./.claude-plugin/icon.png"` because the directory's Validate asks for the icon at that path, plus a `displayName` in `plugin.json` (relabel with `displayName`, never by changing `name`), unless the live version lacks one (next bullet). The directory captures it once, at the first portal save, so it must exist before a plugin is first submitted. Keep the SVG source beside it, as `.claude-plugin/icon.svg`.
- **Keep the live version's identity.** Once a version is live in the directory, an update must keep the `name`, `displayName` and `author` that version has in `plugin.json`, or the directory refuses it as `AUTO_REFUSED` (a name or listing text it can't accept automatically). It refused handoff 2.0.0 for adding a `displayName` and an author URL to the live 1.0.3's fields. So handoff has no `displayName` and no author URL until a live version has them. Check the live version's `plugin.json` (its commit is on the portal's Versions tab) before changing these fields.
- Run `claude plugin validate ./<plugin> --strict` (CI does, on CLI 2.1.314).

Skills are the authoring form for all user-facing entrypoints and internal orchestration. Legacy `commands/` directories are no longer used — per [Claude Code docs](https://code.claude.com/docs/en/skills.md), commands have been merged into skills. A file at `commands/<name>.md` and a skill at `skills/<name>/SKILL.md` both create the `/<plugin>:<name>` slash entry, but only skills support frontmatter (`user-invocable`, `disable-model-invocation`), reference directories, and model-driven auto-invocation.

## File Type Conventions

| Type | Pattern | Key requirements |
|------|---------|-----------------|
| Skills | `skills/<name>/SKILL.md` | YAML frontmatter (`name`, `description`, optional `user-invocable`/`disable-model-invocation`), H1 title, Guard section (if applicable), numbered steps, Key Rules section |
| Agents | `agents/<name>.md` | H1 name, Tools section, Instructions with numbered steps, Output Format |
| Shell scripts | `scripts/<name>.sh` | `#!/usr/bin/env bash`, `set -euo pipefail`, ShellCheck-clean, POSIX compat. Not in a plugin meant for the directory (see above) |
| Manifests | `.claude-plugin/plugin.json` | Required: name, version, description, author, license, keywords |
| References | `skills/<name>/references/*.md` (skill-owned) or `<plugin>/references/*.md` (plugin-flat) | Supporting docs loaded by skill or agent instructions. Colocate with the skill that loads it; when the consumer is an agent, use the plugin's flat `references/` home. **Never `agents/**/references/`** — Claude Code registers every `.md` under `agents/` as a dispatchable agent, so a reference parked there becomes a phantom agent (`<plugin>:references:<file>`) and fails `claude plugin validate`. `check-references.sh` walks both valid homes and rejects the agents/ one. |

## Skill Frontmatter Categories

Apply the right invocation policy per skill:

| Category | Who invokes | Frontmatter | Examples |
|---|---|---|---|
| Destructive / setup | User only (explicit) | `disable-model-invocation: true` | `notify:setup`, `notify:uninstall` |
| Read-only helpers | User + auto | (default) — write a specific `description` | `toolwright:check`, `notify:check` |
| Writing helpers | User + auto | (default) — the `description` must say what the skill writes; never install anything without an accepted, named offer | `toolwright:setup`, `toolwright:refresh` |
| Programmatic API | Claude only, hidden | `user-invocable: false` | `lens:engine` |
| Internal building blocks | Claude only, hidden | `user-invocable: false` | `toolwright:lessons`, `notify:wizard`, `walkthrough:render` |

Canonical frontmatter spelling is **hyphenated** (`user-invocable`, `disable-model-invocation`) per the Claude Code docs. Underscore spelling is silently ignored.

Frontmatter must parse as YAML. A plain value can't contain `: `, so wrap a description that has one in double quotes. Claude Code and `claude plugin validate --strict` both accept the broken form, but Anthropic's plugin directory holds the version (it held lens 1.5.3). `tests/test_frontmatter_yaml.sh` enforces this for every shipped skill and agent.

## Naming Conventions

- File names: kebab-case (`project-reader.md`, `install-notifier.sh`)
- Plugin directories: lowercase (`toolwright`, `notify`, `handoff`)
- Manifest names: match directory name
- References: always in a `references/` subdirectory owned by their consumer — inside the skill (`skills/<name>/references/`) for skill-loaded docs, or the plugin's flat `<plugin>/references/` for agent-loaded docs. Never under `agents/` — everything there is registered as an agent.
- Skill `name` frontmatter: lowercase letters, numbers, hyphens only (max 64 chars). If omitted, derives from the directory name.

## Quality Checks

- ShellCheck on all `.sh` scripts: `shellcheck scripts/*.sh`
- JSON validation on manifests: verify required fields in plugin.json + marketplace.json
- Reference integrity: every file referenced in skills/agents must exist
- Run `/validate` to check all plugins at once
- CI runs the first three, and more, on every PR: see `CI gate` under "Branching & Release"

## Documentation URL convention

When referencing Claude Code documentation in any plugin file, use the current home `https://code.claude.com/docs/en/*`. The legacy `https://docs.anthropic.com/en/docs/claude-code/*` URLs 301-redirect and waste turns when programmatic WebFetch calls don't follow redirects (release-gate finding A6, 2026-04-16).

## Git Discipline

- Conventional commits: `type(scope): description` — types: `feat`, `fix`, `refactor`, `docs`, `chore`
- Branch naming: `type/short-description` (e.g., `feat/notify-setup`, `fix/notify-subtitle`)
- One logical change per commit — don't mix plugin changes across plugins
- Scope = plugin name when change is plugin-specific (e.g., `feat(toolwright): add check skill`)

## Branching & Release

Two branches: `develop` (integration) and `main` (release). **`main` is the GitHub default branch** — it is what the published marketplace serves, so a fresh `/plugin marketplace add ApurvBazari/claude-plugins` installs released code, not in-flight work.

- Feature branches → PR to `develop` (squash merge). Pass `--base develop` explicitly — `gh pr create` targets `main` by default now.
- **Docs ship in the feature PR.** Once a plugin change is committed, run `/release-docs` on the same branch. It settles every docs obligation open in `origin/main..HEAD` (stale badges and counts, CHANGELOG entries the docs don't cover, retired names), including any left by earlier unreleased work, and commits the docs on that branch. That way `develop` never owes docs, and a release PR opens with them already done.
  - Coverage is declared in `.github/docs-ledger.json`, and `waived` is owner-only.
  - CI's **Docs settled** job fails every PR, a feature PR included, while any obligation is open.
- **`CI gate` is the one required check on both branches.** It is the last job of `.github/workflows/ci.yml` and passes only when the other four all succeed; a failed, cancelled or skipped job fails it:
  - `checks`: ShellCheck, the guard scripts in `.github/scripts/`, and `claude plugin validate --strict` on every plugin
  - `tests`: every belt except the slow ones (`tests/README.md`)
  - `docs-tests`: the slow belts, on a PR that changes the docs tooling
  - `docs-settled`: the docs obligations open in `origin/main..HEAD`

  On a push to `develop` or `main` the same job is called `CI gate (push)`, so only a PR's own run can satisfy the required check.
- When ready to ship: PR from `develop` → `main` (**merge commit, never squash**). The owner's merge is the approval to publish. The first plugin named in the PR title becomes the Latest release.
- **`.github/workflows/release.yml` takes over after that merge.** Once CI passes on `main`, it makes the tag and GitHub Release of every unpublished plugin version, then opens the back-merge PR (`main` → `develop`). The owner approves that PR's run ("Approve workflows to run") and merges it with a merge commit, never squash.
  - If it fails, run it again before the next release: `gh workflow run release.yml -f dry_run=false`. The local fallback is `.github/scripts/publish-release.sh --publish --commit <main sha>`. The whole procedure is in CONTRIBUTING.md, "Releasing".

Version bumps are manual — bump `plugin.json` + `marketplace.json` + `CHANGELOG.md` in the feature PR. No release-please or automated version management.

Squash-merging develop→main causes permanent divergence — the two branches lose their shared history and can never cleanly sync again.

## Adding a New Plugin

1. Create `<plugin>/` directory with `.claude-plugin/plugin.json`, `README.md`, and at least one skill
2. Add entry to `.claude-plugin/marketplace.json` — version must match plugin.json
3. Create `<plugin>/CONVENTIONS.md` documenting internal conventions
4. Follow patterns from existing plugins — use lens as the most complete reference
