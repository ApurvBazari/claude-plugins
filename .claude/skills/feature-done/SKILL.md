---
description: Run pre-completion checklist after finishing a plugin feature — validates, checks docs, suggests commit, then settles the docs the change owes
user-invocable: true
---

# /feature-done — Feature Completion Checklist

Run this before considering a plugin feature complete. Validates the plugin, checks documentation, suggests a commit, and once that commit exists, settles the docs it owes.

## Step 1: Run Validation

Invoke the `/validate` skill to run all quality checks. If any check returns FAIL, stop and report the failures — they must be fixed before proceeding.

If only WARNs are present, note them and continue.

## Step 2: Check Documentation

Review the git diff to identify what changed. For each modified plugin:

1. **README.md**: If user-facing behavior changed (new skill, new command, changed arguments), verify README is updated
2. **Plugin CLAUDE.md**: If internal conventions changed (new patterns, new architecture), verify the subdirectory CLAUDE.md is updated
3. **CHANGELOG.md**: Verify there's an entry for this change

Report any missing documentation updates as items to address.

## Step 3: Version Check

If plugin code changed (not just docs):
- Check if `plugin.json` version was bumped
- Check if `marketplace.json` version was updated to match
- If not bumped, suggest a version bump (patch for fixes, minor for features)

## Step 4: Git Status Review

Run `git status` and review:
- Are there untracked files that should be committed?
- Are there files that should NOT be committed (temporary files, local configs)?
- Is the working tree clean enough for a commit?

## Step 5: Suggest Commit

Based on the changes, suggest a conventional commit message:

```
type(scope): description

- type: feat, fix, refactor, docs, chore
- scope: plugin name (toolwright, notify, handoff) or repo-level
- description: concise "why" in imperative mood
```

Present the suggested message and ask if the user wants to commit.

## Step 6: Settle the Docs

Do this last, once the plugin change is committed. The docs gate finds deleted and renamed files by comparing commits (`origin/main..HEAD`), so before the commit it can report 0 while the change still owes docs. `/release-docs` also won't start while tracked files have uncommitted changes. If the user hasn't committed yet, tell them this step is still owed and stop here.

```bash
git fetch -q origin main
bash .claude/skills/release-docs/scripts/docs-detect.sh --gate
```

- **Exit 0**, `0 open obligation(s)`: the docs are settled.
- **Exit 1**, something is open: run `/release-docs`. It works through everything open on the branch, earlier unreleased work included, reports what it can't resolve, commits the docs on this branch, and asks before pushing.
- **Exit 2**: the gate couldn't run. Fix what it names and run it again.

## Key Rules

- Always run /validate first — it's the foundation
- Don't auto-commit — suggest and let the user decide. The one commit made for them is the docs commit `/release-docs` makes in Step 6
- Settle the docs after the plugin change is committed, never before — on an uncommitted change the gate can pass while docs are still owed
- Version bumps are mandatory for code changes, optional for doc-only changes
- One logical change per commit — if multiple plugins changed independently, suggest separate commits
