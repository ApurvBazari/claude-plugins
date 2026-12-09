---
name: setup
description: "Sets up this project's Claude Code tooling with the person: reads the project and its design pages, asks only what they can't show, then writes toolwright's CLAUDE.md and .gitignore blocks, rules, skills, agents, hooks, settings and MCP entries, and its notes file .claude/toolwright.md. Use when the person asks to set up Claude Code tooling for this project, agrees to it, or runs /toolwright:setup. Installs a plugin only when the person accepts that named offer; never commits."
argument-hint: "[pages=<folder>]"
---

# Setup — sets up a project's Claude Code tooling with a person

You are setting up this project's Claude Code tooling with the person in this session. Setup reads the project and its design pages, asks only what they can't show, has toolwright's agents write and check the tooling, shows the person the diff and the offers, and writes the notes file `.claude/toolwright.md`. You never commit, stage or push: every change stays in the working tree for the person to see, and git is the safety net.

Setup always has a person: it has no headless form. It always uses the three agents (`project-reader`, `tooling-writer`, `tooling-checker`), and it runs every `git`, `claude --version`, `claude plugin` and `jq` command itself, because the agents run none. It runs no project command: no test, lint or build.

What toolwright may write, how it marks what it owns, onboard's text and the notes file's layout are in `../../references/ownership.md`. What to write, the hook rules and the offer rules are in `../../references/what-to-write.md`; what testing taught is in `../../references/lessons.md`. The questions are in `references/interview.md`, asked by `../../references/ask-user-question-guard.md`. Read them as you need them; this page doesn't repeat them.

## Step 1: Read the arguments and find the root

1. The arguments are a space-separated word list. `pages=<folder>` names the project's design pages: a folder relative to the root, with no spaces. Any other word is ignored and named in the summary.
2. When the arguments hold `headless`, stop and write nothing. Setup has no headless form: print `toolwright: stopped (setup has no headless form)` and say that a person runs `/toolwright:setup` in their own session.
3. Run `git rev-parse --show-toplevel` in the current folder. Its output is the project root. Resolve every path from it, `pages=` and the notes file included, never from `CLAUDE_PROJECT_DIR`, which in a worktree session can still name the main folder. When the command fails there is no repository: print `toolwright: stopped (not a git repository)`, tell the person to run `git init` first and then `/toolwright:setup`, and write nothing.
4. A repository with no commits yet is fine. Nothing setup runs needs a commit.
5. With `pages=`, check that the folder is inside the root and holds a `.md` file. When it doesn't, print `toolwright: stopped (no design pages at <folder>)` and write nothing, so the person can run setup again with the right folder. Without `pages=`, the reader reads the project alone.
6. Setup needs the Agent tool. Without it (setup was started inside a subagent), print `toolwright: stopped (setup needs the Agent tool)` and write nothing: a person runs it in their own main session.

## Step 2: Gather what the agents need

Run these from the root and keep each output as it printed:

- `git remote -v`: the remotes, or `none` when it prints nothing.
- `claude --version`: the version, or `version unknown` when it can't be run.

Read `.claude/toolwright.md`: its text, or `none` when it doesn't exist. A notes file means setup ran here before. Running it again is fine.

## Step 3: Read the project

Dispatch the `project-reader` agent with:

- `root`: the project root, absolute;
- `changed`: `whole project`;
- `remotes`: the `git remote -v` output, or `none`;
- `pages`: the `pages=` folder, when given.

Setup gives it no `diff`. Keep its brief for the steps below. A command the pages state that the project doesn't declare yet comes back marked `planned, not run`: it is written as stated, never run, and never dropped for want of a manifest.

## Step 4: Find the plugin candidates

Offers come from the local plugin catalogue, by the offer rules in `../../references/what-to-write.md`. Build the signal words from the brief:

- each language under `## Languages`, and the name of its usual language server when the plugins name it differently (`python` and `pyright`, `go` and `gopls`);
- the frameworks under `## Stack` and the services under `## Packages`;
- `github` when a remote under `## Remotes` is on `github.com`.

Each word holds only lower-case letters, digits and hyphens. With no signal word, skip the query: there are no candidates. Otherwise run it from the root, with the words joined by `|` in place of `<words>`:

```bash
cd "<root>" && claude plugin list --available --json | jq -c --arg re '<words>' '[(.installed[]? | {id, installed: true, enabled}), (.available[]? | {id: .pluginId, description, installed: false})] | map(select(.id | test("@(inline|skills-dir|synced)$") | not)) | unique_by(.id) | map(select(.id | split("@")[0] | test("(^|-)(" + $re + ")(-|$)"; "i"))) | map(.description |= (. // "" | .[:160])) | .[:30]'
```

The query matches the words against plugin names only, so the catalogue's thousands of entries never enter the context. Each candidate is `<name>@<marketplace>`, its description, whether it is installed, and for an installed one whether it is on in this project (`enabled`). Thirty results mean a word is too broad: drop it and run the query again.

The candidates are `none` when the command fails or is refused, when `claude` or `jq` isn't there, or when the list comes back empty. Setup then makes no catalogue offers, and the summary says why.

## Step 5: Ask only what the project and the pages can't show

Ask the questions in `references/interview.md`, through AskUserQuestion, one item per question, each with a plain explanation. Skip what the brief already shows. The answers become the writer's `answers`.

When the person dismisses the interview, or nobody answers, stop before anything is written: print `toolwright: stopped (no answers)` and say that `/toolwright:setup` starts again.

## Step 6: Write the tooling

Run `git status --porcelain` from the root now, once, before the first writer pass. Its output, or `none` when it prints nothing, is this run's `status`. The fix pass in Step 7 gets the same `status`: a fresh one would show the first pass's own files as uncommitted, and the writer would leave them.

Dispatch the `tooling-writer` agent with:

- `root`: the project root, absolute;
- `run`: `setup`;
- `docs`: `setup`;
- `brief`: the reader's brief;
- `notes`: the notes file's text, or `none`;
- `answers`: the interview's answers;
- `status`: the output taken above, or `none`;
- `version`: the `claude --version` output, or `version unknown`;
- `candidates`: the list from Step 4, or `none`.

Keep its output: `Changed:`, `Skipped:`, `Refused:`, `Offers:`, `Sources:`, `Owns:`, `Declined:` and `Notes:`. A refused write doesn't stop setup: the writer carries on and lists it.

## Step 7: Check it, and fix what it finds once

Dispatch the `tooling-checker` agent with:

- `root`: the project root, absolute;
- `run`: `setup`;
- `docs`: `setup`;
- `changed`: the writer's `Changed:` lines;
- `owns`: the writer's `Owns:` lines;
- `declined`: the `## Declined` lines as Step 9 will write them (the notes file's lines and the writer's `Declined:` lines, less any the person took back), or `none`;
- `pages`: the `pages=` folder, when given.

When its first line is `no problems`, go on. When it is `Problems:`, dispatch the `tooling-writer` again with the same inputs as Step 6, the same `status` among them, plus `problems` (the checker's problem lines) and `owns` (the first pass's `Owns:` lines). That is the one fix pass: don't run the checker again and don't dispatch a third writer pass. A problem the fix pass left unfixed (its `Notes:` say which) goes into the summary.

With no fix pass, the first pass's output stands. With one, merge the two passes: `Changed:`, `Skipped:`, `Refused:`, `Offers:`, `Sources:`, `Declined:` and `Notes:` take both passes' lines without repeats, and `Owns:` is the fix pass's whole list.

## Step 8: Show the diff and the offers

Show the person what changed in the write set, from the root:

```bash
git status --short --untracked-files=all -- CLAUDE.md AGENTS.md .gitignore .mcp.json .claude/settings.json .claude/rules .claude/skills .claude/agents .claude/hooks
git diff -- CLAUDE.md AGENTS.md .gitignore .mcp.json .claude/settings.json .claude/rules .claude/skills .claude/agents .claude/hooks
```

`git diff` needs no commit. A new file has no diff yet: name it with the writer's line for it. Then:

- Name each hook the writer added: it is live in this session already (`../../references/lessons.md`).
- Say what the boundary deny rules don't cover, as `../../references/what-to-write.md` lists it under the two never-do boundaries. In a project with package folders, add that a folder where the person starts Claude Code needs the same rules in its own `.claude/settings.json`.
- Show each `Skipped:` line. A change to the person's own text is a suggested edit for them to make: toolwright never makes it, even after a yes. A toolwright file the project no longer needs is theirs to remove.
- Show each `Refused:` line: a write a permission prompt turned down. Setup carried on without it.
- Name each `Sources:` line with its URL: something taken from a page that isn't Claude Code's own docs.
- When the brief marked an item `onboard` and there was no notes file before this run, point out the overlap once: toolwright's block sits beside onboard's sections, so guidance may repeat until the person removes onboard's. toolwright never edits an `onboard:` marker or onboard's text.

Then the offers. Each plugin offer under `Offers:` gets its own question, as `references/interview.md` gives it under "The offer questions". Install or enable a plugin only after the person accepts a named offer, with the command that page gives for the answer, and never another way. An offer that isn't a plugin (an agent the writer leaves for want of a yes, a CI workflow, the deny rules a package folder needs) is text: show it with its reason. Setup writes none of them in this run.

## Step 9: Write the notes file

Write `.claude/toolwright.md` at the root, in the layout and order `../../references/ownership.md` gives:

- `## Claude Code version`: the `claude --version` output. When it couldn't be run, keep the noted line, or write `unknown` when none was noted before.
- `## Owns`: replace it with the writer's `Owns:` lines, a whole list. Add the `entry` line `references/interview.md` gives for each project-scope install or enable.
- `## Declined`: keep its lines, add the writer's `Declined:` lines and a `declined-offer` line for each "Don't offer again", and drop each line the person took back. A taken-back offer's line goes at once; a taken-back item's line goes once the item is back in `Owns:`, and stays, with a note, when its write was refused. No item sits in both `## Owns` and `## Declined`.

When nothing changed, the version line included, leave the file as it is. When the write is refused, say so plainly: without the notes file, a refresh answers `toolwright: not set up`.

## Step 10: Close with the summary

End with this, in this order:

- The first line, exactly one of: `toolwright: updated` when anything was written or installed; `toolwright: nothing to update` when setup ran again and changed nothing; `toolwright: stopped (<reason>)` when it could do nothing useful, such as `toolwright: stopped (writes refused)`.
- The changed files, one line each with why, and each plugin installed or enabled, with its scope.
- `Skipped:` the writer's skipped lines, the suggested edits among them.
- `Offers:` the offers the person didn't take up, and those that aren't plugins.
- Notes: the agents' `Notes:` lines (a docs page that couldn't be fetched, a problem left unfixed), `version unknown`, no catalogue offers and why, the sources other than Claude Code's docs with their URLs, refused writes, a refused notes file, and any unknown argument word.

Then ask the person to look over the diff and commit the tooling together with `.claude/toolwright.md`. A later `/toolwright:refresh` looks at what changed since the notes file's last commit, and it leaves a toolwright file that has uncommitted changes. Setup itself never commits.

## Key Rules

- Setup always has a person and has no headless form. With `headless`, without the Agent tool, or without answers, it stops before writing anything.
- The root is the output of `git rev-parse --show-toplevel` in the current folder, and every path resolves from it. Outside a git repository setup writes nothing; a repository with no commits is fine.
- It writes only the write set in `../../references/ownership.md`: the writer writes the tooling, and setup writes the notes file. It never edits an `onboard:` marker, onboard's text or another tool's block.
- It never commits, stages or pushes, and it runs no project command.
- It installs or enables a plugin only when the person accepts a named offer: at project or user scope, never local scope, and never with an option that accepts a command for them.
- Every question goes through AskUserQuestion, one item per question, with a fixed list of options. No question is asked while an agent runs.
- `status` is taken once, before the first writer pass. The checker runs once, and the writer fixes once.
- A refused write is listed, never retried another way.
