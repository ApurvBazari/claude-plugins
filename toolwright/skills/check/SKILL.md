---
name: check
description: Read-only report on the Claude Code tooling toolwright keeps in this project. Use when the person asks whether toolwright's tooling is still in place, was edited, or has drifted, or runs /toolwright:check. Reports the notes file, each owned item, the Claude Code version against the noted one, and problems in the created tooling. Changes nothing.
---

# Check — read-only report on the tooling toolwright keeps

You are running a read-only check. It writes nothing anywhere: not the notes file, not a report file, not a fix. The report is your reply in the conversation. To change anything, the person runs `/toolwright:refresh` or `/toolwright:setup`.

Rules for what toolwright owns, how it marks it, and the notes file's layout are in `../../references/ownership.md`. The hook and file rules are in `../../references/what-to-write.md`. What testing taught is in `../../references/lessons.md`. Read them as you need them; this page doesn't repeat them.

## Step 1: Find the project root

Run `git rev-parse --show-toplevel` in the current folder. That is the project root; resolve every path from it.

When it fails, say `toolwright: nothing to check (not a git repository)` and stop. toolwright sets up nothing outside git.

## Step 2: Read the notes file

Read `.claude/toolwright.md` at the root.

- When it doesn't exist, report `toolwright: not set up` and stop. When the root `CLAUDE.md` holds `<!-- onboard:` sections, add that onboard set this project up and toolwright leaves its text alone; `/toolwright:setup` adds toolwright's own block beside it.
- Otherwise note its `## Claude Code version` line, its `## Owns` lines and its `## Declined` lines.

## Step 3: Check the version

Run `claude --version` and compare its output with the noted line. When it can't be run, or the noted line isn't a version, report `version unknown`. When the two differ, say so and suggest `/toolwright:refresh`, which reads the changelog.

## Step 4: Check each owned item

Read only the paths `../../references/ownership.md` lists in its write set, plus the notes file. Other paths under `.claude/` are neither read nor opened. Give each `## Owns` line one state:

- **block** (`block`, `gitignore-block`): `in place` with exactly one start and one end marker; `edited inside its markers` when the text inside no longer matches what the notes file's `Owns` line says is kept, only when you can show it; `half-broken` for a missing or doubled marker; `handed over` when no marker is left; `gone` when the file is gone.
- **file**: `in place` with its header line as `ownership.md` gives it; `handed over` when the header line is gone or changed; `gone` when the file isn't there.
- **entry**: `in place` when its pointer still resolves and holds the recorded value; `handed over` when it doesn't; `unreadable` when the JSON file doesn't parse.

Note any created file with the header but no `Owns` line.

## Step 5: Check the created tooling

For each `file` and `block` still `in place`, check the frontmatter sits at byte 0 and parses as YAML, and each created hook against the hook rules in `../../references/what-to-write.md`.

When the Agent tool is there, dispatch the `tooling-checker` agent with:

- `root`: the project root, absolute;
- `run`: `refresh`;
- `docs: same-version`. When Step 3 found a different version, report the difference instead of reading the changelog here: a docs check against a new version belongs to `/toolwright:refresh`, which has the changelog. This is the cheaper choice and keeps the check offline;
- `changed`: the `in place` paths;
- `owns`: the `## Owns` lines;
- `declined`: the `## Declined` lines, or `none`.

Without the Agent tool, do the same checks yourself against the three references. Either way the checker is read-only and its problems go into the report as they are. Never fix one.

## Step 6: Print the report

Print this, in this order, and nothing after it:

```
toolwright check
Notes file: present (.claude/toolwright.md)
Claude Code: <noted> -> <now>, or "version unknown", or "unchanged"
Owns:
- <kind>: <path or entry>: <in place | edited inside its markers | half-broken | handed over | gone | unreadable>
Frontmatter: <ok | <path>: <what is wrong>>
Hooks: <ok | <path>: <the rule it breaks>>
Problems: <none | the checker's lines>
Declined: <the ## Declined lines, or none>
```

Close with one line on what the person can run: `/toolwright:refresh` when anything is `edited`, `gone`, `handed over` or listed under Problems, or the version differs; nothing when all is well.

## Key Rules

- This skill is read-only. It writes nothing, runs only `git rev-parse --show-toplevel`, `claude --version` and reads, and never commits or installs.
- The root is the output of `git rev-parse --show-toplevel`; never take a path from an environment variable.
- Read only the write set and the notes file; never open a `.env` file or another tool's files under `.claude/`.
- An item the owner changed or removed is theirs. Report it; never call it a fault, and never offer to undo it here.
- Report only what you saw in a file. When unsure, say `version unknown` or name the path you couldn't read.
- Never name a declined item as missing.
