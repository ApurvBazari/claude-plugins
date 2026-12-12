---
paths:
  - "toolwright/**"
  - "notify/**"
  - "handoff/**"
  - "walkthrough/**"
---

# Plugin Structure

## Required Files

Every plugin directory must contain:
- `.claude-plugin/plugin.json` — manifest (with the listing icon pair below, the only files inside `.claude-plugin/`)
- `README.md` — user-facing documentation
- `LICENSE` — a copy of the root `LICENSE` (installs receive only the plugin folder)
- `.claude-plugin/icon.png` (+ `.claude-plugin/icon.svg` source) — the directory listing icon, beside the manifest because the directory's Validate asks for it there; see `manifests.md` § Directory Listing Fields
- At least one of: `skills/`, `agents/`

All component directories live at the plugin root, never inside `.claude-plugin/`. Never refer to the icon files from skills, hooks or scripts, or write their paths in backticks inside the plugin: the directory holds such a plugin for review.

Skills are the authoring form for all user-facing entrypoints and internal orchestration. `commands/<name>.md` has been superseded per the Claude Code docs — skills create the same `/<plugin>:<name>` slash entry and add frontmatter (`user-invocable`, `disable-model-invocation`), reference directories, and model auto-invocation. Do not create new `commands/` directories.

## Manifest Fields

`plugin.json` must include: `name`, `version`, `description`, `author.name`, `repository`, `license`, `keywords`.

- `name` must match the plugin directory name
- `version` must follow semver and stay in sync with the marketplace.json entry
- `keywords` must be lowercase, hyphen-separated

## Self-Contained Plugins

- No cross-plugin file imports — each plugin must be independently installable
- Shared patterns should be documented in conventions, not shared via file references
- If plugin A integrates with plugin B, check for B's existence at runtime and skip silently if absent — ask `claude plugin list --json`; never probe a sibling `${CLAUDE_PLUGIN_ROOT}/../<plugin>` folder

## Adding Components

When adding a new skill or agent to a plugin:
1. Follow the naming and structure conventions from the corresponding authoring rule
2. Update the plugin's README.md if the new component is user-facing
3. Update CHANGELOG.md with a version bump
