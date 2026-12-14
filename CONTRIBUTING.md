# Contributing to claude-plugins

Thanks for your interest. This repo is a Claude Code plugin marketplace — five plugins
(`toolwright`, `notify`, `handoff`, `walkthrough`, `lens`). They hold Markdown and JSON, plus shell scripts in `notify`,
and one browser script and one HTML demo page in `walkthrough`. There is no compiled code.

## Repository layout

```
.claude-plugin/marketplace.json   ← plugin registry (every plugin must have an entry)
<plugin>/
├── .claude-plugin/plugin.json     ← manifest
├── .claude-plugin/icon.png        ← listing icon ("icon": "./.claude-plugin/icon.png")
├── .claude-plugin/icon.svg        ← the icon's SVG source (nothing else goes in .claude-plugin/)
├── README.md                      ← user-facing docs
├── CHANGELOG.md                   ← version history
├── CONVENTIONS.md                 ← internal conventions
├── skills/<name>/SKILL.md         ← user-facing + internal skills
└── agents/<name>.md               ← subagents (optional)
```

Don't add script files or hooks to a plugin. Anthropic's plugin directory takes them only from organizations with
Verified status, and this one doesn't have it. Put shell commands in the skill's own text instead. `notify` and
`walkthrough` still ship script files from before that rule.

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
  diverges the branches). [Releasing](#releasing) says what happens next.

Branch names: `type/short-description` (e.g. `feat/notify-setup`, `docs/refresh`).
Commits: Conventional Commits — `type(scope): description`, scope = plugin name when
plugin-specific. One logical change per commit; don't mix plugins.

## Releasing

The maintainer's merge of the release PR is the approval. After it, `.github/workflows/release.yml`
makes the tags and the GitHub Releases, and opens the PR that merges `main` back into `develop`.

1. **Open the release PR**, `develop` → `main`. The first plugin named in its title becomes the
   repository's Latest release. If the title names no plugin that this release ships, Latest is the
   first one it ships, in marketplace order. The checks page of the PR shows what the merge will
   publish. It uses the title the PR had at its last push; the release uses the title it has when you
   merge.
2. **Merge it** with a merge commit.
3. `CI` runs on `main`, and when it passes, `Release` starts. If `CI` fails, nothing is published until
   it passes: re-run it, or ship a fix.
4. For every plugin version that isn't published yet, `Release` pushes the tag `<plugin>-v<version>`
   and creates the GitHub Release, with the notes from the plugin's CHANGELOG. Then it marks one
   Latest. The summary of the run lists what it published. When no version is new, it publishes
   nothing.
5. `Release` opens the back-merge PR, `main` → `develop`, unless one is open or `develop` has
   everything already. On that PR, click **Approve workflows to run**, wait for `CI gate`, and merge it
   with a **merge commit, never squash**. The PR lists only what the run that opened it published.

### When a release fails

A red `Release` run says what stopped it. Run it again, and it does what is left. It never moves or
deletes a tag or a Release. The first command is a dry run, which shows the plan and publishes nothing.
The second one publishes.

```bash
gh workflow run release.yml
gh workflow run release.yml -f dry_run=false
```

- Do this **before the next release**. A version whose Release failed isn't announced once a newer
  version of that plugin exists.
- Check first that `CI` passed on the tip of `main`. A run you start by hand doesn't check it, and
  neither does a publish from your own machine: the script makes sure only that the commit is that tip,
  and a tag is permanent.
- If only Latest is wrong, set it yourself: `gh release edit <tag> --latest`.
- If the workflow can't do it, publish from your own machine, logged in to `gh`:

  ```bash
  git fetch origin main
  sha="$(git rev-parse origin/main)"
  published="$(mktemp)"
  .github/scripts/publish-release.sh --publish --commit "$sha" > "$published"
  .github/scripts/open-back-merge.sh "$sha" "$published"
  ```

  The checks of a PR you open yourself start on their own. Its text still says to approve them, but you
  can skip that step.

- `gh workflow disable release.yml` switches the workflow off, and `gh workflow enable release.yml`
  switches it on again. While it is off, publish from your own machine.

## Versioning (manual — keep three places in sync)

When you change a plugin, bump the version in **all three**:
1. `<plugin>/.claude-plugin/plugin.json`
2. `.claude-plugin/marketplace.json` (the matching entry)
3. `<plugin>/CHANGELOG.md` (a new `## <version> — <YYYY-MM-DD>` section that says what changed)

`semver`: patch = fix, minor = additive feature, major = breaking. CI fails if `plugin.json` and
`marketplace.json` disagree, or if a plugin's current version has no such section with text in it: the
release notes come from there.

## Validation

Run `/validate` (the repo skill) before opening a PR, or run the gates directly:

```bash
.github/scripts/validate-manifests.sh    # required manifest fields
.github/scripts/check-structure.sh        # plugin directory structure
.github/scripts/check-references.sh        # every referenced file exists
.github/scripts/check-action-pinning.sh    # Actions pinned to a full commit SHA + version comment
.github/scripts/check-version-sync.sh      # plugin.json ↔ marketplace.json versions match
shellcheck scripts/*.sh */scripts/*.sh     # all shell scripts ShellCheck-clean
.github/scripts/publish-release.sh --check
```

The last one fails when a plugin's current version has no changelog section with text in it.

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
   `CONVENTIONS.md`, and at least one `skills/<name>/SKILL.md`.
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
