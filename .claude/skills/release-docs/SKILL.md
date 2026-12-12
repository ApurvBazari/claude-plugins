---
name: release-docs
description: Settle the docs a plugin change owes, on the branch that makes the change. A detector lists what is out of date over origin/main..HEAD. The skill then edits the docs from their sources (the site pages and social card, the root and plugin READMEs, the root CLAUDE.md, plugin CONVENTIONS.md files and references), records coverage in .github/docs-ledger.json and .github/docs-surfaces.json, verifies the result and commits it on the current branch, or on a new docs/sync-* branch when run from main or develop. It asks before pushing. Use in a feature PR that changes a plugin, after the plugin change is committed, or when CI's Docs settled job is red.
---

# Release Docs — Settle the Docs in the Feature PR

You are settling the docs that the current branch owes. A script decides what must change (the obligations). Your job has three parts: make those changes truthfully from the sources, declare coverage in the ledger, and prove the result with the checks. Read `references/obligations.md` (what each obligation means and how to resolve it) and `references/page-style.md` (rules for every page edit) before editing anything.

The range is always `origin/main..HEAD`: the whole branch, not only this feature's commits. It can hold obligations from earlier unreleased work. Resolve those too.

Two outputs have their own names below:

- **The checks summary** is `.release-docs/run/pr-body.md`. Scripts build it in Step 6, so it holds only what a script can know.
- **Your report** is what you tell the owner in Step 6, in your own words. When a step says to put something in your report, keep it until then.

Paths used below:

- scripts: `.claude/skills/release-docs/scripts/docs-detect.sh`, `.claude/skills/release-docs/scripts/post-checks.sh`, `.claude/skills/release-docs/scripts/render-check.sh` and `.claude/skills/release-docs/scripts/og-regen.sh`
- surfaces: `.github/docs-surfaces.json` (at the repo root, not under this skill)
- ledger: `.github/docs-ledger.json`
- run directory: `.release-docs/run/` (gitignored). It holds `before.snap`, `obligations.before.json`, `verifier.json`, `post-checks.md`, `pr-body.md` and `shots/`.

## Guard

- `.claude-plugin/marketplace.json` must exist in the working directory. If it doesn't, you're not at the claude-plugins root: stop.
- Tracked files must be clean (`git diff --quiet HEAD`). If they aren't, stop and say which files are dirty: the plugin change has to be committed before its docs are settled. Untracked files belong to the owner: never touch them.
- On `main` or `develop`, look for an earlier docs branch that isn't merged yet:

  ```bash
  git fetch -q origin
  git branch -a --no-merged origin/develop --list '*docs/sync-*'
  ```

  If it lists one, that branch has commits `develop` lacks, and a second run would redo its work and end in a conflicting PR. Tell the owner, and start another only when they say so. (A branch whose PR was squash-merged is listed too, so ask rather than assume.)

  Then run `git switch -c docs/sync-<YYYYMMDD>`. If that name is taken, add a suffix (`-2`, `-3`, …): never reuse, reset or delete the existing branch, which may hold work. Never commit on `main` or `develop`.
- On any other branch, stay on it: the docs belong in the same PR as the plugin change.

## Step 0: Snapshot

Start from an empty run directory, so no file from an earlier run is read as this run's:

```bash
rm -rf .release-docs/run && mkdir -p .release-docs/run
git fetch -q origin main
bash .claude/skills/release-docs/scripts/post-checks.sh --snapshot .release-docs/run/before.snap
```

The snapshot is JSON: HEAD, plus every path dirty before the run with a digest of its content. The write fence in Step 5 compares against it. Never write to `before.snap` after this step, and never run this step again once you have edited a file: a snapshot taken then lists your own edits as the owner's, so the fence leaves them alone, and nothing else detects it.

## Step 1: Detect

```bash
bash .claude/skills/release-docs/scripts/docs-detect.sh --out .release-docs/run/obligations.before.json
```

Read that file. If `open` is 0, there is nothing to do. When the Guard created a branch for this run, return to the one you came from (`git switch -`) and remove the new, empty one (`git branch -d <branch>`, never `-D`). Then reply "nothing to sync" and stop.

## Step 2: Mechanical fixes

```bash
bash .claude/skills/release-docs/scripts/docs-detect.sh --fix-mechanical
```

The fixer rewrites the version badges and the landing grid cards from `plugin.json`, which closes those obligations. It never reads the page a card links to, and nothing re-detects what a new card text makes false there. So this step owns it: for each `card-description` obligation in `.release-docs/run/obligations.before.json`, read that plugin's own page, `site/<plugin>/index.html`, and fix any narrative the new card text contradicts. Use Step 3's sources and rules.

## Step 3: Content edits

Resolve every open obligation whose `resolver` is `model`, in this order: plugin pages, then the landing page, then READMEs and the root `CLAUDE.md`, then plugin references (`<plugin>/references/**` and `<plugin>/skills/*/references/**`) that an obligation names.

- **Sources, in order of authority:**
  1. The plugin's CHANGELOG. The entries in the range come first. Each `changelog-entry` obligation carries its `text`, cut at 200 characters, so read the whole bullet in the CHANGELOG. Older entries for the same plugin are valid sources too, for debt from before the range: a `stale-mention` of a `retired[]` token has no entry in the range by construction.
  2. The plugin's README.
  3. SKILL.md frontmatter.
  4. The range diff: `git diff <base>..HEAD -- <plugin>/`, where `base` is `range.base` in `.release-docs/run/obligations.before.json`.

  - **Behaviour: the code wins.** For what a plugin does, its code (`scripts/`, the `SKILL.md` bodies and `agents/`) is authoritative. When the README contradicts it, follow the code and cite `file:line`. If that README is a doc surface, fix it from the code too.
  - **Sources that disagree.** When a lower source contradicts a higher one (say, frontmatter against the README or a CHANGELOG entry), follow the higher one and put the stale lower one in your report. Frontmatter, SKILL.md bodies, scripts and CHANGELOGs are outside the fence: never edit them.
  - Never state a capability, count, path or behaviour that no source states.
- **Plugin references are plugin behaviour.** `<plugin>/references/**` and `<plugin>/skills/*/references/**` are doc surfaces, but they are also the instructions a skill or agent runs on. Touch one only to resolve an obligation that names it, and then change only the stale name or claim: never its instructions.
- **`page-missing` for a site page:** invoke the walkthrough document skill (`Skill` tool, `walkthrough:document`, arguments `<plugin> site/<plugin>/index.html`) from this main session. It can't be dispatched to a subagent. Then follow the `page-missing` row of `references/obligations.md`.
- **`site/og.png`:** when `site/og-card.html` changes, regenerate the card with `bash .claude/skills/release-docs/scripts/og-regen.sh`, never by hand. If it prints `og.png NOT regenerated`, `site/og.png` is untouched and no longer matches the card: put that, with the reason it printed, in your report.
- Follow `references/page-style.md` on every page edit.
- **A `stale-mention` of a live name is a false positive.** The detector reads retirement sentences in the range's CHANGELOG entries, and one that names a live thing ("Removed the `--x` flag of `<name>`") can make that name a candidate. When the token is a range candidate (listed by `--candidates`, not in `retired[]`) and a plugin source still has it as a live name, never rewrite the line: the docs are right. Add the token to `live[]` in `.github/docs-surfaces.json`, and name the plugin source in your report. A plugin source that has it only as a legacy, fallback or migrated-from name does not make it live: treat it as retired. When no plugin source has it and it still looks live, leave the obligation open, and put it in your report.

## Step 4: Ledger

Edit `.github/docs-ledger.json` and `.github/docs-surfaces.json` as text, in the form of the lines around your edit. In the ledger, each item of `entries` is one line, and each item of `intentional` has one line per field. In the surfaces config, each name in `retired` and `live` is one line, and both lists are sorted by byte (capitals before lowercase, as `LC_ALL=C sort` does): put a new name in its place. Never load either file and write it back (`json.dump`, `jq`): that rewrites hundreds of lines for one new entry.

- For each `changelog-entry` obligation, add its `id` to `.github/docs-ledger.json` `entries`:
  - `{"disposition": "covered", "at": ["<file>#<anchor>", …]}`, pointing at the text that documents it;
  - or `{"disposition": "not-user-facing", "reason": "…"}`.
- Never write `waived`: that disposition is the owner's.
- For a `stale-mention` you decide is deliberately historical, add an `intentional` entry: `file`, `token` (the obligation's own `token`), `context` (a phrase on that exact line) and `reason`.
- List the range candidates with `bash .claude/skills/release-docs/scripts/docs-detect.sh --candidates origin/main..HEAD`. Add each one you confirmed as retired to `retired[]` in `.github/docs-surfaces.json`. Add each one that is still a live name to `live[]`, and only when a plugin source still has it: the write fence fails an entry that no plugin source has.
- In `.github/docs-surfaces.json`, change only the `og`, `retired` and `live` keys. The write fence fails the run if `surfaces`, `frozen`, `pages` or `landing` change.

## Step 5: Verify

1. Re-detect with `bash .claude/skills/release-docs/scripts/docs-detect.sh --gate`. If obligations are still open, fix what can be fixed inside the doc surfaces and re-detect, at most 2 more times. Then put every obligation still open, and why, in your report and go on. Some are the owner's by rule, such as a manifest `inventory-row` (`references/obligations.md` note 1) or a `stale-mention` of a name that still looks live when no plugin source has it (Step 3).
2. Dispatch the `docs-verifier` agent. Its prompt is two things:
   - the output of `git diff HEAD` over the changed doc files. A new file (such as a generated page) is untracked, so `git diff HEAD` leaves it out: add `git diff --no-index -- /dev/null <file>` for each one;
   - the source paths: each changed plugin's `CHANGELOG.md`, `README.md`, `skills/`, `agents/` and `scripts/`.

   Write the JSON array it returns to `.release-docs/run/verifier.json` yourself (the agent is read-only).
   - Fix each `refuted` claim everywhere it appears on that page, including lines you didn't change (the verifier also judges claims carried over on a changed line). Fix it as well in the page's own source doc when that is a doc surface (the plugin's README, for its site page). Anywhere else it appears, don't fix it: put each place in your report.
   - Cut each `unsupported` claim, or rewrite it to what a source states.
   - Dispatch the verifier once more on the new diff (at most 2 rounds). Keep the final array in `verifier.json`; the checks summary lists any non-`ok` items left.

   If the verifier can't be dispatched, or returns no JSON array, don't write `verifier.json`, and say so in your report. Step 6 still passes that path, so the checks summary says "verifier output missing" rather than leaving the section out.
3. Run the deterministic checks:

   ```bash
   env PATH="<the locked PATH>" bash .claude/skills/release-docs/scripts/post-checks.sh \
     --before .release-docs/run/before.snap --report .release-docs/run/post-checks.md \
     --shots .release-docs/run/shots
   ```

   It runs the belts (`tests/run-all.sh --skip-slow`), so it needs the locked `PATH` that `tests/README.md` describes under "The locked PATH". An ordinary `PATH` reaches the real `claude`, and its `python3` may lack PyYAML, which fails a belt that has nothing to do with the docs. When a belt, a guard or the render check fails because a tool or a Python package is missing, fix the `PATH`, never the docs, and run it again.

   Running the belts can outlast the Bash tool's default 2-minute timeout. Run it with a 10-minute timeout (600000 ms), or in the background, and wait until it exits and you have its exit code.

   `post-checks.sh` runs the write fence, the no-waiver check, the gate, `render-check.sh` on the changed pages (against HEAD's copy of each), and every belt except the slow ones, then every guard. The three slow belts in `tests/release-docs/` test the docs tooling, which the fence keeps this run from editing, so they are left out; CI runs them when that tooling changes. A failing belt or guard is named in `post-checks.md` with its `FAIL` lines. Its exit code decides what happens next:

   - **0:** everything passed, unless `post-checks.md` has a `- SKIPPED:` line. That line means `RELEASE_DOCS_SKIP` is set and a step never ran: unset it and run again. Never commit while `post-checks.md` has one.
   - **1:** read `post-checks.md`. Fix only what is inside the doc surfaces, and run it again, at most 2 more times. Then put every failure that can't be fixed inside the fence, and why, in your report, and go on to Step 6. Those include:
     - obligations that are the owner's by rule;
     - belts and guards that fail outside the surfaces;
     - a fence failure on a path the owner had dirty before the run.

     An overflow at 500px that HEAD's copy of the page already had, and that didn't grow, is not a failure: `post-checks.md` lists it as a note (`references/page-style.md` rule 11).

     A `note:` under the write fence naming the Bash sandbox's /dev/null mount (`.vscode`, `.claude/commands`, `.bashrc`, …) is not a failure either: the sandbox makes that file for each command and removes it afterwards. Leave it alone.
   - **2:** bad input, or a fence that started and did not complete. Either way the tree is unchecked: stop, show the owner what it printed, and never commit it.
   - **No exit code**, because the run was cut off: the tree is unchecked, whatever `post-checks.md` holds so far. Run it again, and never commit on a run that was cut off.

## Step 6: Report, then commit

1. Build the checks summary, with the post-checks first (their `<` and `>` escaped, so no file name in them can hide what follows). Always pass `--verifier`, even when the verifier didn't run:

   ```bash
   { printf '### Post-checks\n\n'
     sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' .release-docs/run/post-checks.md
     printf '\n'
     bash .claude/skills/release-docs/scripts/docs-detect.sh --pr-body \
       --before .release-docs/run/obligations.before.json \
       --verifier .release-docs/run/verifier.json; } > .release-docs/run/pr-body.md
   ```

2. Tell the owner both of these before you commit anything:
   - **The checks summary**, every section: post-checks, names declared still alive in `live[]` (when there are any), resolved, still open, other edits, ledger and config changes, the coverage table, and verifier disagreements. Point them at `.release-docs/run/shots/`. A file under "Other edits" marked plugin-internal needs a version bump and a CHANGELOG entry if the owner keeps it.
   - **Your report**: everything Steps 3 to 5 and `references/obligations.md` said to put in it. No script knows the four things below and no check asks for them, so name each one, or say there were none:
     - `og.png NOT regenerated`, and the reason it printed. No check compares `site/og.png` with `site/og-card.html`, so only you can say that the card image is stale;
     - each stale lower source that a higher one contradicts;
     - each other place where a refuted claim appears;
     - why each obligation is still open, and why each failure left in `post-checks.md` can't be fixed here.

     The rest of your report (the plugin source behind a `live[]` name, an `og` entry you drafted, a verifier that didn't run) also shows in the checks summary: point it out there.
3. Commit on the current branch when `post-checks.sh` exited 0, or when it exited 1 and the owner, shown what still fails, says to commit anyway. Never commit after exit 2 or a run that was cut off.
   - `git add` each file this run changed, by name: the doc surfaces, `.github/docs-ledger.json`, `.github/docs-surfaces.json`, `site/og-card.html`, `site/og.png` and any new `site/<plugin>/index.html`. Never `git add -A` or `git add .`.
   - `git commit` as `docs(<scope>): sync docs for <base7>..<head7>`, with the repo's `Co-Authored-By` trailer. `<scope>` is the plugin's name when this run settled one plugin's docs, and `repo` otherwise (several plugins, or only the landing page or root files). `<base7>` and `<head7>` are the first 7 characters of `range.base` and `range.head` in `.release-docs/run/obligations.before.json`.
4. Ask before pushing or opening a PR. On a `docs/sync-*` branch, the commit lands as a docs PR to `develop`: `gh pr create --base develop`. On any other branch, it ships in the feature's own PR: never open a separate docs PR for it.

## Key Rules

- **Truth over green.** A badge-only edit, a `covered` pointer at an unrelated anchor, or an `intentional` on a genuinely stale line makes the gate pass without making the docs true. That's the exact failure this skill exists to prevent.
- **Doc surfaces only.** Never edit CHANGELOGs, SKILL.md, agents, scripts, manifests or workflows. `post-checks.sh` restores anything outside the surfaces and fails the run. A plugin reference is a surface, but touch one only for an obligation that names it, and never change its instructions.
- **`.github/docs-surfaces.json`: `og`, `retired` and `live` only.** A change to `surfaces`, `frozen`, `pages` or `landing` fails the write fence.
- **Never `waived`, never `<head>` except `og-copy` (or a new page's head block under `page-missing`), never frozen docs.**
- **Sources, not memory.** Every new claim traces to a source Step 3 lists: a CHANGELOG entry, the README, the code (`scripts/`, `skills/` and `agents/`), frontmatter or the range diff. Those are the paths Step 5.2 gives the verifier, which checks every claim against them.
- **The snapshot is the fence's record.** Never write or re-take `.release-docs/run/before.snap` after Step 0: nothing else detects a re-taken snapshot. Never commit after `post-checks.sh` exits 2 or is cut off: nothing has vouched for the tree.
- **Bounded loops.** The re-detect and post-checks loops each get at most 2 more runs. After that, put what is left in your report instead of retrying.
- **The owner decides what leaves the machine.** Ask before every push and before opening a PR.
