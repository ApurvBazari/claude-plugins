---
paths:
  - "**/.claude-plugin/**"
  - "**/marketplace.json"
---

# Manifest Conventions

## plugin.json — Required Fields

Every plugin manifest must include:

```json
{
  "name": "plugin-name",
  "version": "1.0.0",
  "description": "Brief description under 120 characters",
  "author": { "name": "Author Name" },
  "repository": "https://github.com/owner/repo",
  "license": "MIT",
  "keywords": ["keyword-1", "keyword-2"]
}
```

## Field Rules

- `name`: must match the plugin directory name, kebab-case
- `version`: semver format (`MAJOR.MINOR.PATCH`), bump on every change
- `description`: concise, under 120 characters, describes what the plugin does
- `keywords`: lowercase, hyphen-separated, relevant for discovery
- `author.name`: required; `author.email` and `author.url` optional

## plugin.json — Directory Listing Fields

Anthropic's plugin directory reads these from `plugin.json` (Claude Code ignores them at load time). Every plugin here sets them, except where the live-identity exception under `displayName` says not to:

- `displayName`: the label people see, e.g. `"Toolwright"`. Never change `name` to relabel a plugin; change `displayName`. The exception: once a version is live in the directory, `name`, `displayName` and `author` must stay what that version has, or the directory refuses the update (`AUTO_REFUSED`). So handoff has no `displayName` and no author URL, as its live 1.0.3 has none (root `CLAUDE.md`, "Keep the live version's identity").
- `icon`: `"./.claude-plugin/icon.png"` — a square PNG, 512–2048 px, under 2 MB, beside the manifest because the directory's Validate asks for it there. The directory rejects SVG; keep the SVG source beside it as `.claude-plugin/icon.svg`. The icon is captured once, at the plugin's first portal save.
- `homepage` and `documentationUrl`: the plugin's docs-site page. `supportUrl`: the repo's issues page. `privacyPolicyUrl`: the root `PRIVACY.md`.

Set these only in `plugin.json`: `claude plugin validate` reports them as unknown fields in a marketplace entry.

## marketplace.json — Version Sync

The marketplace manifest at `.claude-plugin/marketplace.json` must list every plugin:

```json
{
  "plugins": [
    {
      "name": "plugin-name",
      "source": "./plugin-dir",
      "version": "1.0.0"
    }
  ]
}
```

- `source` paths are relative to the repo root
- `version` must match the corresponding `plugin.json` version
- Every plugin directory must have an entry — no orphaned plugins
- Plugin entries must have: `name`, `source`, `description`, `version`, `keywords`, `license`

## Version Bumping

When changing plugin code:
1. Bump version in `plugin.json`
2. Update matching version in `marketplace.json`
3. Add CHANGELOG.md entry

Forgetting either location causes version drift — the PostToolUse hook will remind you.
